import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreText
import Foundation
import ImageIO
import os
import UIKit

// TODO(release): Delete this file, remove it from FieldTest.xcodeproj, and strip the
// `debugScreenRecordingEnabled` hooks in OfflineNavigationSession.swift & OfflineNavigationView.swift
// before delivering the final production/submission build.

/// Records the FULL uncropped 4:3 ARKit camera sensor stream (~4 fps H.264 via VideoToolbox)
/// completely off the main thread (`0 ms` @MainActor cost, zero `window.drawHierarchy` GPU stalls!)
/// into `Documents/offline-camera-*.mp4`, paired 1:1 by timestamp with `offline-walk-log.json`.
final class OfflineWalkRecorder: @unchecked Sendable {
    struct Summary: Sendable {
        let url: URL
        let filename: String
        let latestFilename: String
        let frames: Int
        let durationSeconds: Double
    }

    private struct CoreState: Sendable {
        var busy = false
        var finished = false
        var frameCount = 0
        var lastDuration: Double = 0
        var lastPTS: Double = -1
    }

    private final class WriterCore: @unchecked Sendable {
        let queue = DispatchQueue(label: "PathSense.DebugCameraRecorder", qos: .utility)
        let ciContext = CIContext(options: [.cacheIntermediates: false])
        let url: URL
        let filename: String
        let width: Int
        let height: Int
        let writer: AVAssetWriter
        let input: AVAssetWriterInput
        let adaptor: AVAssetWriterInputPixelBufferAdaptor
        let startedUptime: TimeInterval
        let state = OSAllocatedUnfairLock(initialState: CoreState())

        init?(url: URL, filename: String, width: Int, height: Int, startedUptime: TimeInterval) {
            self.url = url
            self.filename = filename
            self.width = width
            self.height = height
            self.startedUptime = startedUptime
            try? FileManager.default.removeItem(at: url)
            guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 1_800_000,
                    AVVideoExpectedSourceFrameRateKey: 4,
                    AVVideoMaxKeyFrameIntervalKey: 8,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264MainAutoLevel
                ]
            ]
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            input.expectsMediaDataInRealTime = true
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ]
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attrs)
            guard writer.canAdd(input) else { return nil }
            writer.add(input)
            guard writer.startWriting() else { return nil }
            writer.startSession(atSourceTime: .zero)
            self.writer = writer
            self.input = input
            self.adaptor = adaptor
        }

        func makePixelBuffer() -> CVPixelBuffer? {
            if let pool = adaptor.pixelBufferPool {
                var buffer: CVPixelBuffer?
                if CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess {
                    return buffer
                }
            }
            var fallback: CVPixelBuffer?
            let attrs: [String: Any] = [
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ]
            let status = CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &fallback)
            return status == kCVReturnSuccess ? fallback : nil
        }
    }

    private let lock = OSAllocatedUnfairLock<WriterCore?>(initialState: nil)
    private(set) var isRecording = false
    private(set) var activeFilename: String?

    @MainActor
    func start() {
        stop(completion: nil)
        // Portrait 3:4 full-sensor resolution (720x960) preserves 100% of ARKit's 4:3 sensor (1920x1440 rotated .right) without any UI cropping!
        let width = 720
        let height = 960
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let filename = "offline-camera-\(formatter.string(from: Date())).mp4"
        let url = URL.documentsDirectory.appending(path: filename)
        guard let core = WriterCore(url: url, filename: filename, width: width, height: height,
                                    startedUptime: ProcessInfo.processInfo.systemUptime) else { return }
        lock.withLock { $0 = core }
        activeFilename = filename
        isRecording = true
    }

    func ingestCameraFrame(buffer: CVPixelBuffer, orientation: CGImagePropertyOrientation, pose: FramePose) {
        guard let core = lock.withLock({ $0 }) else { return }
        let canAccept = core.state.withLock { st -> Bool in
            guard !st.busy, !st.finished else { return false }
            st.busy = true
            return true
        }
        guard canAccept else { return }

        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = max(0, now - core.startedUptime)
        core.queue.async {
            defer { core.state.withLock { $0.busy = false } }
            let ptsSeconds: Double? = core.state.withLock { st in
                guard !st.finished else { return nil }
                return st.lastPTS < 0 ? 0.0 : max(elapsed, st.lastPTS + 0.02)
            }
            guard let ptsSeconds, core.writer.status == .writing, core.input.isReadyForMoreMediaData,
                  let outBuffer = core.makePixelBuffer() else { return }

            let oriented = CIImage(cvPixelBuffer: buffer).oriented(orientation)
            let srcExtent = oriented.extent
            guard srcExtent.width > 16, srcExtent.height > 16 else { return }

            // Aspect-fit ENTIRE sensor frame into 720x960 so ZERO ceiling signs or side plaques are ever clipped!
            let dstW = CGFloat(core.width), dstH = CGFloat(core.height)
            let scale = min(dstW / srcExtent.width, dstH / srcExtent.height)
            let drawW = srcExtent.width * scale
            let drawH = srcExtent.height * scale
            let offsetX = (dstW - drawW) * 0.5
            let offsetY = (dstH - drawH) * 0.5
            let transformed = oriented
                .transformed(by: CGAffineTransform(translationX: -srcExtent.minX, y: -srcExtent.minY))
                .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                .transformed(by: CGAffineTransform(translationX: offsetX, y: offsetY))

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            core.ciContext.render(transformed, to: outBuffer, bounds: CGRect(x: 0, y: 0, width: dstW, height: dstH), colorSpace: colorSpace)

            // Stamp lightweight sync banner (`CAM t=12.4s (431200.1) yaw=126 pitch=14`) via CoreGraphics/CoreText.
            CVPixelBufferLockBaseAddress(outBuffer, [])
            if let base = CVPixelBufferGetBaseAddress(outBuffer) {
                let bytesPerRow = CVPixelBufferGetBytesPerRow(outBuffer)
                let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
                if let ctx = CGContext(data: base, width: core.width, height: core.height,
                                       bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                       space: colorSpace, bitmapInfo: bitmapInfo) {
                    let bannerRect = CGRect(x: 8, y: 8, width: 410, height: 24)
                    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.72))
                    ctx.fill(bannerRect)
                    let stamp = String(format: " CAM t=%.1fs (%.1f) yaw=%d pitch=%d ", elapsed, pose.time, Int(pose.heading.rounded()), Int(pose.pitchDown.rounded()))
                    let font = CTFontCreateWithName("Menlo-Bold" as CFString, 12, nil)
                    let attrStr = CFAttributedStringCreate(nil, stamp as CFString, [
                        kCTFontAttributeName: font,
                        kCTForegroundColorAttributeName: CGColor(red: 1, green: 0.95, blue: 0.3, alpha: 1)
                    ] as CFDictionary)!
                    let line = CTLineCreateWithAttributedString(attrStr)
                    ctx.textPosition = CGPoint(x: 12, y: 15)
                    CTLineDraw(line, ctx)
                }
            }
            CVPixelBufferUnlockBaseAddress(outBuffer, [])

            let pts = CMTime(seconds: ptsSeconds, preferredTimescale: 600)
            if core.adaptor.append(outBuffer, withPresentationTime: pts) {
                core.state.withLock { st in
                    st.frameCount += 1
                    st.lastDuration = ptsSeconds
                    st.lastPTS = ptsSeconds
                }
            }
        }
    }

    @MainActor
    func stop(completion: ((Summary?) -> Void)?) {
        isRecording = false
        activeFilename = nil
        guard let core = lock.withLock({ old -> WriterCore? in
            defer { old = nil }
            return old
        }) else {
            completion?(nil)
            return
        }

        let bgTask = UIApplication.shared.beginBackgroundTask(withName: "FinishOfflineCameraRecording")
        core.queue.async {
            let snapshot: (alreadyFinished: Bool, frames: Int, duration: Double) = core.state.withLock { st in
                if st.finished { return (true, st.frameCount, st.lastDuration) }
                st.finished = true
                return (false, st.frameCount, st.lastDuration)
            }
            guard !snapshot.alreadyFinished else {
                Task { @MainActor in
                    completion?(nil)
                    if bgTask != .invalid { UIApplication.shared.endBackgroundTask(bgTask) }
                }
                return
            }

            guard snapshot.frames > 0, core.writer.status == .writing else {
                core.writer.cancelWriting()
                try? FileManager.default.removeItem(at: core.url)
                Task { @MainActor in
                    completion?(nil)
                    if bgTask != .invalid { UIApplication.shared.endBackgroundTask(bgTask) }
                }
                return
            }

            core.input.markAsFinished()
            core.writer.finishWriting {
                let succeeded = core.writer.status == .completed
                let latestName = "offline-camera-latest.mp4"
                let latestURL = URL.documentsDirectory.appending(path: latestName)
                if succeeded {
                    try? FileManager.default.removeItem(at: latestURL)
                    try? FileManager.default.copyItem(at: core.url, to: latestURL)
                    Self.pruneOldRecordings(keepingLatest: 4)
                } else {
                    try? FileManager.default.removeItem(at: core.url)
                }
                let summary = succeeded ? Summary(url: core.url, filename: core.filename, latestFilename: latestName,
                                                  frames: snapshot.frames, durationSeconds: snapshot.duration) : nil
                Task { @MainActor in
                    completion?(summary)
                    if bgTask != .invalid { UIApplication.shared.endBackgroundTask(bgTask) }
                }
            }
        }
    }

    private static func pruneOldRecordings(keepingLatest limit: Int) {
        let fm = FileManager.default
        let dir = URL.documentsDirectory
        guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey],
                                                     options: [.skipsHiddenFiles]) else { return }
        let recordings = urls.filter { url in
            let name = url.lastPathComponent
            return (name.hasPrefix("offline-camera-20") || name.hasPrefix("offline-walk-20")) && name.hasSuffix(".mp4")
        }.sorted { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return da > db
        }
        for stale in recordings.dropFirst(limit) {
            try? fm.removeItem(at: stale)
        }
    }
}
