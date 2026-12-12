import Foundation
import FoundationModels
import Network
import SwiftUI
import UIKit

struct OfflineSpeechLogEntry: Encodable {
    let elapsedSec: Double
    let uptime: Double
    let kind: String
    let displayText: String
    let spokenText: String
    let interrupt: Bool
    let haptic: String?
}

struct OfflinePoseLogEntry: Encodable {
    let x: Double
    let y: Double
    let z: Double
    let headingDeg: Int
    let pitchDownDeg: Int
    let yawRateDegPerSec: Int
    let steady: Bool
}

struct OfflineOCRLineEntry: Encodable {
    let text: String
    let confidence: Double
    let box: [Double]
}

struct OfflineParsedSignsEntry: Encodable {
    let target: String?
    let nearbyRoom: String?
    let ranges: [String]
    let floor: String?
    let signboard: Bool
    let isFloorMap: Bool
    let transfer: String?
    let transferArrow: String?
    let oppositeFacility: String?
}

struct OfflineVLMLogEntry: Encodable {
    let mode: String
    let crop: String?
    let latencySec: Double
    let signIcon: String
    let signArrow: String?
    let matchStatus: String?
    let corridorLayout: String?
    let passableAisle: String?
    let door: String?
    let summaryZh: String
}

struct OfflineUISnapshotEntry: Encodable {
    let stageTitle: String
    let guidance: String
    let turnProgressText: String
    let sceneSummary: String
    let ocrExcerpt: String
    let floorSummary: String
    let rangeSummary: String
    let trailSummary: String
    let crossFloorSummary: String
}

struct OfflineFrameAnalysisLogEntry: Encodable {
    let elapsedSec: Double
    let uptime: Double
    let pose: OfflinePoseLogEntry
    let ocr: [OfflineOCRLineEntry]
    let parsedSigns: OfflineParsedSignsEntry?
    let vlm: OfflineVLMLogEntry?
    let reasoning: OfflineReasoningSnapshot
    let ui: OfflineUISnapshotEntry
}

struct OfflineWalkLog: Encodable {
    let started: Date
    let systemVersion: String
    let modelAvailability: String
    let destination: String
    var inferredBuildingPrefix: String?
    var effectiveTargetRoom: String?
    var confirmedFloor: String?
    let networkAtStart: String
    var networkAtFinish: String?
    var finishedAt: Date?
    var arrived: Bool = false
    var visionFramesParsed: Int = 0
    var visionFramesPerSecond: Double?
    var sceneChecks: Int = 0
    var sceneErrors: Int = 0
    var medianSceneSeconds: Double?
    // TODO(release): Remove debug camera recording fields before final submission.
    var recordingFile: String?
    var recordingLatestFile: String?
    var recordingFiles: [String]?
    var recordingFrames: Int?
    var recordingDurationSeconds: Double?
    var speeches: [OfflineSpeechLogEntry] = []
    var frames: [OfflineFrameAnalysisLogEntry] = []
    var events: [OfflineWalkEvent] = []
}

enum DictationPhase: Equatable {
    case idle, preparing, listening, finishing
}

@MainActor final class AutopilotTelemetry {
    enum Mode: Equatable {
        case standby
        case walkingCorridor
        case cautiousApproach
        case turning(OfflineRouteCoordinator.TurnDirection, reached: Bool)
        case sweeping(progress: Double)
        case hazardStop
        case arrived
    }

    var pose: FramePose?
    var mode: Mode = .standby
    var targetHeading: Double = 0
    var leftWallMeters: Double?
    var rightWallMeters: Double?
    var smoothedFloorY: Double?
    var plan: OfflineRouteCoordinator.ReasonedRoutePlan?

    func reset() {
        pose = nil
        mode = .standby
        targetHeading = 0
        leftWallMeters = nil
        rightWallMeters = nil
        smoothedFloorY = nil
        plan = nil
    }
}

@MainActor final class OfflineNavigationSession: ObservableObject {
    // TODO(release): Delete OfflineWalkRecorder and remove debug screen recording before final submission.
    static let debugScreenRecordingEnabled = true

    let camera: SignCamera
    let feedback = Feedback()
    let autopilot = AutopilotTelemetry()
    private let microphone = DestinationMicrophone()
    private let networkMonitor = NWPathMonitor()
    private let screenRecorder = OfflineWalkRecorder()

    @Published var entry = ""
    @Published var sound: Bool {
        didSet {
            UserDefaults.standard.set(sound, forKey: "offlineVoice")
            if !sound { feedback.stop() }
        }
    }
    // TEMPORARY COMPETITION DEMO MODE — delete before final SSC submission.
    @Published var demoPresetMode: DemoPresetMode = .none
    @Published private(set) var demoArrived = false
    @Published private(set) var history: [String]
    @Published private(set) var dictationPhase: DictationPhase = .idle
    var listening: Bool { dictationPhase != .idle }

    @Published private(set) var active = false
    @Published private(set) var paused = false
    @Published private(set) var capture: CaptureState = .starting
    @Published private(set) var validation = ""
    @Published private(set) var guidance = ""
    @Published private(set) var guidanceKind: OfflineCue.Kind = .status
    @Published private(set) var sceneSummary = ""
    @Published private(set) var ocrExcerpt = ""
    @Published private(set) var floorSummary = ""
    @Published private(set) var crossFloorSummary = ""
    @Published private(set) var rangeSummary = ""
    @Published private(set) var trailSummary = ""
    @Published private(set) var stageTitle = "准备出发"
    @Published private(set) var networkStatus = "检查中…"
    @Published private(set) var modelStatus = "检查中…"
    @Published private(set) var lastVisionSeconds: Double?
    @Published private(set) var frameAnalysisHz: Double = 0
    @Published private(set) var walkLogURL: URL?
    @Published private(set) var walkVideoURL: URL?
    @Published private(set) var isRecordingScreen = false

    @Published private(set) var journey: WayfindingJourney?
    @Published private(set) var honestStopped = false
    @Published private(set) var canConfirmAction: WayfindingJourney.Action?
    @Published private(set) var pendingTurnDirection: OfflineRouteCoordinator.TurnDirection?
    @Published private(set) var turnProgressText = ""
    @Published private(set) var isSweeping = false
    @Published private(set) var doorApproachStage: OfflineRouteCoordinator.DoorApproachStage?
    @Published private(set) var reasoningTag = ""

    var targetText: String { demoController?.destinationText ?? coordinator?.destinationText ?? entry }
    var isArrived: Bool { demoArrived || journey?.stage == .arrived }
    var canGuide: Bool { active && !paused && capture == .ready && !isArrived }

    private var coordinator: OfflineRouteCoordinator?
    private var demoController: DemoPresetController?
    private var pedCheckTask: Task<Void, Never>?
    private var lastPedCheckAt: TimeInterval = -.infinity
    private var landmarkBook = LandmarkBook()
    private var signGate = RouteEvidenceGate(now: 0)
    private var sessionToken = UUID()
    private var sceneTask: Task<Void, Never>?
    private var stairsCheckTask: Task<Void, Never>?
    private var lastStairsCheckAt: TimeInterval = -.infinity
    private var stairsVisionStreak = 0
    private var lastStairsVisionHitAt: TimeInterval = -.infinity
    private var recentTargetPlateHit: (pose: FramePose, time: Double)?
    private var lastTargetPriorityBox: (box: CGRect, pose: FramePose, time: Double)?
    private var watchdogTask: Task<Void, Never>?
    private var nextSceneAt: TimeInterval = -.infinity
    private var lastPoseAt: TimeInterval = -.infinity
    private var lastSceneCompletedAt: TimeInterval = -.infinity
    private var lastFastSceneCompletedAt: TimeInterval = -.infinity
    private var lastPlaqueProbeAt: TimeInterval = -.infinity
    private var lastHapticAt: TimeInterval = -.infinity
    private var lastArrivalHapticAt: TimeInterval = -.infinity
    private var lastEmergencyHapticAt: TimeInterval = -.infinity
    private var speechArbiter = OfflineSpeechArbiter()
    private var inFlightCapturePose: FramePose?
    private var lastCapturedPose: FramePose?
    private var lastTargetSignPose: (pose: FramePose, time: Double, isBlurry: Bool)?
    private var forceTargetSignNextFrame = false
    private var wasTurningInPose = false
    private var lastTurnProgressShown: Int = -1
    private var sceneLatencies: [Double] = []
    private var visionFrameTimestamps: [Double] = []
    private var totalVisionFramesParsed = 0
    private var sceneErrors = 0
    private var startedDate: Date?
    private var startedUptime: TimeInterval = 0
    private var lastOcrHitAt: TimeInterval = -.infinity
    private var lastFastPedestrianCheckAt: TimeInterval = -.infinity
    private var lastAutoFlushAt: TimeInterval = -.infinity
    private var facilitySceneStreak = 0
    private var speechLogs: [OfflineSpeechLogEntry] = []
    private var frameLogs: [OfflineFrameAnalysisLogEntry] = []
    private var startNetwork = "Unknown"
    private var returningFromSettings = false
    private var sessionRecordingFiles: [String] = []
    private var sessionRecordingFrames = 0
    private var sessionRecordingDuration: Double = 0
    private var walkLogGeneration = 0
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    init() {
        self.camera = SignCamera(
            reader: SignVision(
                rangeArrow: FieldNavigation.rangeArrow,
                boardArrowAugmenter: FieldNavigation.attachCircularBadgeArrows,
                offlineMode: true
            ),
            offlineMode: true
        )
        self.feedback.speechRate = 0.55
        let defaults = UserDefaults.standard
        defaults.register(defaults: ["offlineVoice": true])
        self.sound = defaults.bool(forKey: "offlineVoice")
        self.history = Array((defaults.stringArray(forKey: "offlineRecentTargets") ?? []).prefix(2))
        self.feedback.onAudioLifecycle = { [weak self] category, detail in
            guard let self, self.active else { return }
            self.coordinator?.recordExternalEvent(category, detail, at: self.now)
        }
        let existingLog = URL.documentsDirectory.appending(path: "offline-walk-log.json")
        if FileManager.default.fileExists(atPath: existingLog.path) {
            self.walkLogURL = existingLog
        }
        let existingVideo = URL.documentsDirectory.appending(path: "offline-camera-latest.mp4")
        let legacyVideo = URL.documentsDirectory.appending(path: "offline-walk-latest.mp4")
        if FileManager.default.fileExists(atPath: existingVideo.path) {
            self.walkVideoURL = existingVideo
        } else if FileManager.default.fileExists(atPath: legacyVideo.path) {
            self.walkVideoURL = legacyVideo
        }
        refreshModelStatus()
        networkMonitor.pathUpdateHandler = { [weak self] path in
            let text: String
            switch path.status {
            case .unsatisfied: text = "已断网 · 纯离线运行"
            case .satisfied: text = "网络开启（本机导航不联网）"
            default: text = "离线待命"
            }
            Task { @MainActor in self?.networkStatus = text }
        }
        networkMonitor.start(queue: DispatchQueue(label: "PathSense.OfflineNetwork"))
    }

    deinit { networkMonitor.cancel() }

    func refreshModelStatus() {
        let model = SystemLanguageModel.default
        modelStatus = model.isAvailable ? "Apple Intelligence 端侧就绪" : "端侧模型不可用：\(model.availability)"
    }

    // MARK: - Voice & Text Destination Entry

    func dictate() {
        switch dictationPhase {
        case .preparing, .finishing: return
        case .listening:
            dictationPhase = .finishing
            microphone.finish()
            return
        case .idle: break
        }
        if active { end() }
        feedback.keepAudioSessionActive = false
        feedback.stop()
        dictationPhase = .preparing
        validation = ""
        entry = ""
        microphone.start(language: .chinese, ready: { [weak self] in
            guard let self, self.dictationPhase == .preparing else { return }
            self.dictationPhase = .listening
        }, partial: { [weak self] text in
            self?.entry = text
        }, finish: { [weak self] text, error in
            guard let self else { return }
            self.dictationPhase = .idle
            if let text {
                self.entry = text
                self.begin()
            } else {
                self.validation = error ?? "请重新说出目标房间号。"
                self.feedback.deliver(self.validation, sound: self.sound, interrupt: true)
            }
        })
    }

    func cancelDictation() {
        microphone.cancel()
        dictationPhase = .idle
    }

    // MARK: - Navigation Lifecycle

    func begin() {
        cancelDictation()
        refreshModelStatus()
        // Always run real production wayfinding on normal entry.
        demoPresetMode = .none
        guard let destination = Destination(wayfinding: entry) else {
            validation = "请输入或说出房号（例如 BSG33、402）或常见设施。"
            feedback.deliver(validation, sound: sound, interrupt: true)
            return
        }
        stopPipeline(saveLog: false)
        walkLogGeneration += 1
        sessionRecordingFiles.removeAll()
        sessionRecordingFrames = 0
        sessionRecordingDuration = 0
        walkVideoURL = nil
        validation = ""
        entry = destination.text
        switch destination {
        case .room, .facility:
            history = Array(([entry] + history.filter { $0 != entry }).prefix(2))
            UserDefaults.standard.set(history, forKey: "offlineRecentTargets")
        case .named: break
        }

        coordinator = OfflineRouteCoordinator(target: destination, proactiveClueHunting: false, initialDepartureClueScan: true)
        demoArrived = false
        if demoPresetMode.isImplemented {
            demoController = DemoPresetController(mode: demoPresetMode, destinationText: destination.text)
        } else {
            demoController = nil
        }
        autopilot.reset()
        landmarkBook = LandmarkBook()
        signGate = RouteEvidenceGate(now: now)
        lastHapticAt = -.infinity
        lastArrivalHapticAt = -.infinity
        lastEmergencyHapticAt = -.infinity
        stairsVisionStreak = 0
        lastStairsVisionHitAt = -.infinity
        recentTargetPlateHit = nil
        speechArbiter.reset(at: now)
        sceneLatencies.removeAll()
        visionFrameTimestamps.removeAll()
        totalVisionFramesParsed = 0
        frameAnalysisHz = 0
        crossFloorSummary = ""
        sceneErrors = 0
        startedDate = Date()
        startedUptime = now
        lastOcrHitAt = -.infinity
        lastFastPedestrianCheckAt = -.infinity
        lastAutoFlushAt = now
        facilitySceneStreak = 0
        speechLogs.removeAll()
        frameLogs.removeAll()
        sessionRecordingFiles.removeAll()
        sessionRecordingFrames = 0
        sessionRecordingDuration = 0
        walkLogGeneration += 1
        startNetwork = networkStatus
        active = true
        paused = false
        sceneSummary = ""
        ocrExcerpt = ""
        floorSummary = ""
        rangeSummary = ""
        trailSummary = ""
        doorApproachStage = nil
        reasoningTag = ""
        lastVisionSeconds = nil
        if demoController != nil {
            syncDemoPublishedState()
            let opening = "去找「\(destination.text)」，平举手机。"
            guidance = opening
            guidanceKind = .status
            feedback.keepAudioSessionActive = true
            startCameraPipeline()
            return
        }
        syncPublishedState()

        let intro = "去找「\(destination.text)」，平举手机。"
        guidance = intro
        guidanceKind = .status
        let introSpoken = SignReading.spoken(intro)
        speechArbiter.noteExternalSpeech(text: intro, kind: .status, tier: 1, at: now)
        feedback.keepAudioSessionActive = true
        recordSpeech(kind: "status", displayText: intro, spokenText: introSpoken, interrupt: false, haptic: "start")
        feedback.deliver(introSpoken, sound: sound, haptic: .start, interrupt: false)
        startCameraPipeline()
    }

    func end() {
        stopPipeline(saveLog: active)
        autopilot.reset()
        coordinator = nil
        demoController = nil
        demoArrived = false
        journey = nil
        canConfirmAction = nil
        honestStopped = false
        active = false
        paused = false
        guidance = ""
        sceneSummary = ""
        ocrExcerpt = ""
        floorSummary = ""
        rangeSummary = ""
        trailSummary = ""
        doorApproachStage = nil
        reasoningTag = ""
        stageTitle = "准备出发"
    }

    func pauseOrResume() {
        guard active, coordinator != nil, !isArrived else { return }
        if paused {
            paused = false
            feedback.keepAudioSessionActive = true
            if demoController != nil {
                syncDemoPublishedState()
            } else {
                if let cue = coordinator?.resume(at: now) {
                    present(cue)
                }
                syncPublishedState()
            }
            startCameraPipeline()
        } else {
            coordinator?.pause(at: now)
            feedback.keepAudioSessionActive = false
            stopPipeline(saveLog: true)
            paused = true
            guidance = "已暂停，仍记得目的地「\(targetText)」。点继续后我会重新识别前方方向。"
            guidanceKind = .status
            feedback.deliver(SignReading.spoken(guidance), sound: sound, interrupt: true)
            if demoController != nil {
                syncDemoPublishedState()
            } else {
                syncPublishedState()
            }
        }
    }

    func background() {
        cancelDictation()
        guard active, !isArrived, !paused else {
            feedback.keepAudioSessionActive = false
            feedback.stop()
            return
        }
        returningFromSettings = capture == .denied || capture == .restricted
        coordinator?.pause(at: now)
        stopPipeline(saveLog: true)
        paused = true
        guidance = "应用已切到后台，已暂停前进提示，仍记得目的地「\(targetText)」。返回后点继续即可恢复识别。"
        guidanceKind = .status
        if demoController != nil {
            syncDemoPublishedState()
        } else {
            syncPublishedState()
        }
    }

    func foreground() {
        if returningFromSettings && active {
            returningFromSettings = false
            paused = false
            feedback.keepAudioSessionActive = true
            startCameraPipeline()
        } else if active && paused {
            feedback.deliver(SignReading.spoken("已返回 Waytell，目的地仍是「\(targetText)」，点继续即可恢复导航。"), sound: sound, interrupt: true)
        }
    }

    func repeatLast() {
        guard active else { return }
        if var demo = demoController {
            let cue = demo.repeatCue(at: camera.latestPose())
            demoController = demo
            presentDemoCue(cue)
            return
        }
        guard let coord = coordinator else { return }
        let cue = coord.repeatCue(at: camera.latestPose())
        guidance = cue.text
        guidanceKind = cue.kind
        feedback.deliver(cue.speech, sound: true, interrupt: cue.interrupt)
    }

    func rescan() {
        guard canGuide else { return }
        if var demo = demoController {
            let cue = demo.rescanCue(at: camera.latestPose())
            demoController = demo
            presentDemoCue(cue)
            syncDemoPublishedState()
            return
        }
        guard var coord = coordinator else { return }
        let cue = coord.requestRescan(at: camera.latestPose())
        coordinator = coord
        forceTargetSignNextFrame = false
        lastTargetSignPose = nil
        recentTargetPlateHit = nil
        lastTargetPriorityBox = nil
        stairsVisionStreak = 0
        lastStairsVisionHitAt = -.infinity
        lastCapturedPose = nil
        nextSceneAt = -.infinity
        lastFastSceneCompletedAt = -.infinity
        lastPlaqueProbeAt = -.infinity
        camera.requestKey()
        present(cue)
        syncPublishedState()
    }

    func markInsideRoom() {
        guard canGuide, var coord = coordinator else { return }
        let cue = coord.markInsideRoom(at: camera.latestPose())
        coordinator = coord
        nextSceneAt = -.infinity
        camera.requestKey()
        present(cue)
        syncPublishedState()
    }

    func markEnteredCorridor() {
        guard canGuide, var coord = coordinator else { return }
        let cue = coord.markEnteredPublicArea(at: camera.latestPose())
        coordinator = coord
        nextSceneAt = -.infinity
        camera.requestKey()
        present(cue)
        syncPublishedState()
    }

    func confirmAction(_ action: WayfindingJourney.Action) {
        guard canGuide, var coord = coordinator else { return }
        if let cue = coord.confirmAction(action, at: now) {
            coordinator = coord
            present(cue)
            if coord.journey.stage == .arrived {
                stopPipeline(saveLog: true)
            }
            syncPublishedState()
        }
    }

    func retryCamera() {
        guard active, !paused, !isArrived else { return }
        stopPipeline(saveLog: false)
        startCameraPipeline()
    }

    // MARK: - Camera & On-Device Pipeline

    private func startCameraPipeline() {
        guard let target = coordinator?.journey.searchTarget else { return }
        sessionToken = UUID()
        let token = sessionToken
        capture = .starting
        lastPoseAt = now
        nextSceneAt = -.infinity
        lastSceneCompletedAt = -.infinity
        lastFastSceneCompletedAt = -.infinity
        lastPlaqueProbeAt = -.infinity
        inFlightCapturePose = nil
        lastCapturedPose = nil
        lastTargetSignPose = nil
        forceTargetSignNextFrame = false
        wasTurningInPose = false
        lastTurnProgressShown = -1
        turnProgressText = ""
        visionFrameTimestamps.removeAll()
        frameAnalysisHz = 0
        feedback.keepAudioSessionActive = true
        camera.setSeekDoorClues(coordinator?.journey.requiresExit == true || coordinator?.journey.searchTarget.isClassroomDoor == true)
        camera.updateOrientation(UIDevice.current.orientation)
        camera.start(id: token, target: target, cloud: true) { [weak self] event in
            DispatchQueue.main.async {
                guard let self, self.sessionToken == token, self.active, !self.paused else { return }
                self.handle(event)
            }
        }
        if Self.debugScreenRecordingEnabled {
            screenRecorder.start()
            isRecordingScreen = screenRecorder.isRecording
            let recorder = screenRecorder
            camera.setRawFrameTap { buffer, orientation, pose in
                recorder.ingestCameraFrame(buffer: buffer, orientation: orientation, pose: pose)
            }
        } else {
            camera.setRawFrameTap(nil)
        }
        watchdogTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
                guard let self, self.sessionToken == token, self.canGuide else { return }
                if self.demoController != nil { continue }
                if self.now - self.lastPoseAt > 0.9, self.camera.latestPose() != nil {
                    self.lastPoseAt = self.now
                    if var coord = self.coordinator,
                       let stop = coord.invalidateActiveStep(at: self.now, reason: .trackingLost) {
                        self.coordinator = coord
                        self.present(stop)
                    }
                }
            }
        }
    }

    private func stopPipeline(saveLog: Bool) {
        sessionToken = UUID()
        sceneTask?.cancel(); sceneTask = nil
        stairsCheckTask?.cancel(); stairsCheckTask = nil
        pedCheckTask?.cancel(); pedCheckTask = nil
        lastPedCheckAt = -.infinity
        lastStairsCheckAt = -.infinity
        stairsVisionStreak = 0
        lastStairsVisionHitAt = -.infinity
        recentTargetPlateHit = nil
        lastTargetPriorityBox = nil
        inFlightCapturePose = nil
        watchdogTask?.cancel(); watchdogTask = nil
        camera.setRawFrameTap(nil)
        camera.stop()
        feedback.keepAudioSessionActive = false
        feedback.stop()
        capture = .starting
        isRecordingScreen = false

        let generation = walkLogGeneration
        let snapshot = saveLog ? makeWalkLogSnapshot() : nil
        if let snapshot {
            writeWalkLog(snapshot)
        }
        screenRecorder.stop { [weak self] summary in
            guard let self, let summary, self.walkLogGeneration == generation else { return }
            if !self.sessionRecordingFiles.contains(summary.filename) {
                self.sessionRecordingFiles.append(summary.filename)
            }
            self.sessionRecordingFrames += summary.frames
            self.sessionRecordingDuration += summary.durationSeconds
            self.walkVideoURL = summary.url
            if var updated = snapshot {
                updated.recordingFile = summary.filename
                updated.recordingLatestFile = summary.latestFilename
                updated.recordingFiles = self.sessionRecordingFiles
                updated.recordingFrames = self.sessionRecordingFrames
                updated.recordingDurationSeconds = (self.sessionRecordingDuration * 10).rounded() / 10
                self.writeWalkLog(updated)
            }
        }
    }

    private func handle(_ event: CameraEvent) {
        switch event {
        case .state(let state):
            guard capture != state else { return }
            capture = state
            if state != .ready && state != .starting {
                coordinator?.pause(at: now)
                guidance = state.description
                guidanceKind = .status
                feedback.deliver(state.description, sound: sound, haptic: .warning, interrupt: true)
            }
            if demoController != nil {
                syncDemoPublishedState()
            } else {
                syncPublishedState()
            }

        case .pose(let pose):
            if demoController != nil {
                handleDemoPose(pose)
                return
            }
            guard canGuide, var coord = coordinator else { return }
            lastPoseAt = now
            landmarkBook.expire(at: pose.time)

            // Cancel obsolete in-flight VLM ONLY when walking far away, changing worlds, or whipping rapidly —
            // NEVER cancel at 34° while the user is smoothly panning (`<= 72°/s`), which caused 40-second VLM blackouts!
            if let cap = inFlightCapturePose {
                let worldChanged = !cap.id.sameWorld(pose.id)
                let corridorStraight = coord.isWalkingStraightForVision || coord.isAcceptableForCorridorVision
                let seekingDoor = coord.journey.requiresExit || coord.journey.searchTarget.isClassroomDoor
                let lockingTurn = coord.pendingTurn.map { !$0.reachedNotified && $0.locksOnOpenCorridor } ?? false
                let maxDist: Double = corridorStraight ? 6.0 : (seekingDoor ? 0.90 : 3.2)
                let movedTooFar = cap.position.groundDistance(pose.position) > maxDist
                let yawSpan = abs(turnAngle(cap.heading - pose.heading))
                let turnedTooFar: Bool
                if coord.isSweeping {
                    turnedTooFar = false
                } else if lockingTurn {
                    turnedTooFar = yawSpan > 58
                } else if corridorStraight {
                    turnedTooFar = yawSpan > 48
                } else {
                    turnedTooFar = (coord.yawRateDegPerSec > 72 && yawSpan > 42) || yawSpan > 105
                }
                if worldChanged || movedTooFar || turnedTooFar {
                    sceneTask?.cancel()
                    sceneTask = nil
                    inFlightCapturePose = nil
                }
            }

            let hadStep = coord.activeStepPermit != nil
            let hadTurn = coord.pendingTurn
            let hadSweep = coord.isSweeping
            let cue = coord.ingestPose(pose)
            let lostStep = hadStep && coord.activeStepPermit == nil
            let turnChanged = hadTurn != coord.pendingTurn
            let sweepChanged = hadSweep != coord.isSweeping
            let wantsScene = coord.consumeFreshSceneRequest()
            let wantsTargetSign = coord.consumeTargetSignRequest()
            _ = coord.consumeTurnTickHaptic()
            let liveProgress = coord.liveTurnProgress(at: pose)
            let isTurningNow = coord.isTurning
            let finishedFreeTurn: Bool = {
                guard !isTurningNow, coord.pendingTurn == nil, !coord.isSweeping, pose.normal else { return false }
                if let prev = lastCapturedPose, prev.id.sameWorld(pose.id),
                   abs(turnAngle(prev.heading - pose.heading)) >= 25 {
                    return wasTurningInPose || (now - lastSceneCompletedAt >= 1.2)
                }
                return false
            }()
            wasTurningInPose = isTurningNow
            coordinator = coord
            updateAutopilotTelemetry(with: coord, pose: pose)

            // Zero mystery silent haptics! Every vibration MUST pair synchronously with unmistakable spoken words.
            if let lp = liveProgress {
                let bucket = lp.reached ? lp.target : (lp.progress / 4) * 4
                if bucket != lastTurnProgressShown || turnChanged {
                    lastTurnProgressShown = bucket
                    let dirWord = lp.direction == .around ? "掉头" : (lp.direction == .left ? "向左转" : "向右转")
                    turnProgressText = lp.reached
                        ? "已转向到位（约 \(lp.progress)°）· 请停住站稳"
                        : "正在\(dirWord) · 已转约 \(lp.progress)° / 目标约 \(lp.target)°"
                }
            } else if !turnProgressText.isEmpty {
                turnProgressText = ""
                lastTurnProgressShown = -1
            }

            if wantsTargetSign {
                forceTargetSignNextFrame = true
                lastTargetSignPose = nil
            }
            if lostStep || wantsScene || wantsTargetSign || finishedFreeTurn {
                lastCapturedPose = nil
                nextSceneAt = -.infinity
                camera.requestKey()
            }
            if let cue { present(cue) }
            if lostStep || turnChanged || sweepChanged || cue != nil { syncPublishedState() }

        case .near(let field):
            if demoController != nil {
                handleDemoNear(field)
                return
            }
            guard canGuide, var coord = coordinator else { return }
            let hadStep = coord.activeStepPermit != nil
            let cue = coord.ingestNear(field)
            let lostStep = hadStep && coord.activeStepPermit == nil
            let wantsScene = coord.consumeFreshSceneRequest()
            coordinator = coord
            updateAutopilotTelemetry(with: coord, pose: field.pose)
            if lostStep || wantsScene {
                lastCapturedPose = nil
                nextSceneAt = -.infinity
                camera.requestKey()
            }
            if let cue { present(cue) }
            if lostStep || cue != nil { syncPublishedState() }

        case .key(let key):
            if demoController != nil {
                handleDemoKey(key)
                return
            }
            guard canGuide, var coord = coordinator else { return }
            guard let current = camera.latestPose(), current.id.sameWorld(key.pose.id) else { return }

            // Track real-time Layer-1 Vision + OCR + Geometry frame rate (>= 2 FPS target).
            let tFrame = now
            totalVisionFramesParsed += 1
            visionFrameTimestamps.append(tFrame)
            visionFrameTimestamps.removeAll { tFrame - $0 > 5.0 }
            if visionFrameTimestamps.count >= 2, let first = visionFrameTimestamps.first, tFrame - first >= 0.8 {
                frameAnalysisHz = Double(visionFrameTimestamps.count - 1) / (tFrame - first)
            } else {
                frameAnalysisHz = max(frameAnalysisHz, 1.0)
            }

            // Register sign landmarks for triangulation and proximity checks.
            for feature in key.features where feature.kind == .sign {
                _ = landmarkBook.observe(feature, at: key.pose)
            }

            // Process Apple Vision OCR + geometric chevrons (accept 0.50 quantized Vision tier; filter poster noise & pictogram gibberish).
            let lines = key.signs?.lines ?? []

            // Ultra-sensitive Layer-1 Step/Stair Early Warning (runs at keyframe rate ~1.5 Hz, NEVER blocked by slow VLM!):
            // 1) Instant 0ms OCR floor warning strip (`小心台阶 | WATCH THE STEP`) catches downward drops 5–10s early!
            if FieldNavigation.detectFloorStepWarning(in: lines) {
                if let stepCue = coord.ingestStepWarning(source: "ocrFloorStrip", at: current) {
                    coordinator = coord
                    present(stepCue)
                    syncPublishedState()
                } else {
                    coordinator = coord
                }
            }
            // 1B) Instant 0ms OCR close-up glass door / glass partition safety decal detector (e.g. `推/拉`, wide university glass bands):
            if let glassRegion = FieldNavigation.detectCloseGlassDoorDecal(in: lines),
               coord.targetDoorApproach?.stage != .turningIntoDoorway,
               coord.targetDoorApproach?.stage != .atDoorThreshold {
                let openSide = FieldNavigation.detectGlassDecalOpenSide(in: lines)
                if let glassCue = coord.ingestGlassDoorWarning(region: glassRegion, openSide: openSide, at: current) {
                    coordinator = coord
                    present(glassCue)
                    syncPublishedState()
                } else {
                    coordinator = coord
                }
            }
            // 2) Fast 18ms Apple Vision neural stairs check (calibrated center-floor + window-railing rejection) independent of VLM queue!
            if let jpeg = key.jpeg, stairsCheckTask == nil, now - lastStairsCheckAt >= 0.55 {
                lastStairsCheckAt = now
                let token = sessionToken
                stairsCheckTask = Task { [weak self] in
                    let score = await Task.detached(priority: .userInitiated) {
                        FieldNavigation.fastStairsScore(jpeg)
                    }.value
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        self.stairsCheckTask = nil
                        guard !Task.isCancelled, self.sessionToken == token, self.canGuide else { return }
                        if score >= 0.38 {
                            if self.now - self.lastStairsVisionHitAt <= 2.0 {
                                self.stairsVisionStreak += 1
                            } else {
                                self.stairsVisionStreak = 1
                            }
                            self.lastStairsVisionHitAt = self.now
                        } else {
                            self.stairsVisionStreak = 0
                            return
                        }
                        // `fastStairsScore` always verifies the center walkway floor crop (excluding side window railings);
                        // require >= 0.72 single-frame OR 2 consecutive center-floor hits >= 0.38 within 2.0s.
                        guard score >= 0.72 || self.stairsVisionStreak >= 2,
                              let latestPose = self.camera.latestPose(),
                              var latestCoord = self.coordinator else { return }
                        if let stepCue = latestCoord.ingestStepWarning(source: String(format: "visionStairs(%.2f)", score), at: latestPose) {
                            self.coordinator = latestCoord
                            self.present(stepCue)
                            self.syncPublishedState()
                        } else {
                            self.coordinator = latestCoord
                        }
                    }
                }
            }
            let cleanDisplayLines = lines.filter { line in
                let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard line.confidence >= 0.48, !trimmed.isEmpty, !SignParser.isNoiseOrPosterLine(trimmed) else { return false }
                // Hide obvious OCR pictogram gibberish (e.g. "田國→" with no real ASCII/wayfinding text) from UI excerpt.
                let hasArrow = trimmed.contains("→") || trimmed.contains("←")
                let hasASCII = trimmed.unicodeScalars.contains { ($0.value >= 48 && $0.value <= 57) || ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }
                if hasArrow && !hasASCII && line.confidence < 0.85 && trimmed.count <= 4 { return false }
                return true
            }
            if !cleanDisplayLines.isEmpty {
                ocrExcerpt = Array(cleanDisplayLines.prefix(3).map(\.text)).joined(separator: " · ")
                lastOcrHitAt = tFrame
            } else if tFrame - lastOcrHitAt >= 3.2 && !ocrExcerpt.isEmpty {
                ocrExcerpt = ""
            }

            var loggedParsedSigns: WayfindingSigns?
            if let frameResult = key.signs {
                let signs = WayfindingParser.read(frameResult, for: coord.journey.searchTarget, landmark: coord.journey.site.landmark, offlineRelaxed: true)
                loggedParsedSigns = signs
                let proximity: EntranceProximity? = (signs.target == .plate && !signs.restricted)
                    ? landmarkBook.entrance(for: coord.journey.searchTarget, captured: key.pose, at: current)
                    : nil
                let voted = signGate.accept(signs, at: key.pose.time, landmarkID: nil)
                let isSameFreshPlate = signs.target == .plate && !signs.restricted
                    && signGate.stillConfirmed(signs, landmarkID: nil)
                // Survive intermittent blurry/empty OCR frames while walking (e.g. `Male -> IM -> Mate -> Male`):
                // corroborate two `.plate` sightings within 6.5s / 3.5m, AND act on the very first high-confidence
                // (`.confidence >= 0.70`) `.plate` sighting as a `.mention` + immediate VLM check so we NEVER walk past it!
                var corroboratedPlate = false
                var firstConfidentPlateAsMention = false
                if signs.target == .plate && !signs.restricted {
                    if let matchedLine = lines.first(where: {
                        !$0.bounds.isEmpty && $0.confidence >= 0.40 && !SignParser.isNoiseOrPosterLine($0.text)
                            && SignParser.analyze([SignLine(SignParser.repairOfflineOCRText($0.text, for: coord.journey.searchTarget))], for: coord.journey.searchTarget).isMatch
                    }) {
                        lastTargetPriorityBox = (matchedLine.bounds, key.pose, key.pose.time)
                    } else if let tb = signs.targetBox {
                        lastTargetPriorityBox = (CGRect(x: tb.left, y: 1.0 - tb.bottom, width: tb.right - tb.left, height: tb.bottom - tb.top), key.pose, key.pose.time)
                    }
                    if let prev = recentTargetPlateHit,
                       prev.pose.id.sameWorld(key.pose.id),
                       (0.15...6.5).contains(key.pose.time - prev.time),
                       prev.pose.position.groundDistance(key.pose.position) <= 3.5 {
                        corroboratedPlate = true
                    } else if signs.targetBox != nil || lines.contains(where: {
                        guard $0.confidence >= 0.48 && !SignParser.isNoiseOrPosterLine($0.text) else { return false }
                        let fixed = SignParser.normalize(SignParser.repairOfflineOCRText($0.text, for: coord.journey.searchTarget, inferredPrefix: coord.inferredBuildingPrefix))
                        if WayfindingParser.isPlate(fixed, for: coord.journey.searchTarget, flexiblePrefix: true) { return true }
                        let k = SignParser.analyze([SignLine(fixed, confidence: max(0.70, $0.confidence))], for: coord.journey.searchTarget).kind
                        return k == .target || k == .facility
                    }) {
                        firstConfidentPlateAsMention = true
                    }
                    recentTargetPlateHit = (key.pose, key.pose.time)
                    // Only force high-res TargetSign check BEFORE locking onto the doorway; once locked,
                    // let FastSceneScan run freely so live door status (open/closed/glass) & walking permits never starve!
                    if coord.targetDoorApproach == nil {
                        forceTargetSignNextFrame = true
                    }
                }
                // Directional listings, restrictions, nearby room plaques, opposite-gender restroom clues, wall block letters, and 0.50-tier mentions act immediately;
                // final plaque confirmation (`.plate`) uses 2-frame voting (resilient across blurry walk frames!).
                let immediateDirectionalOrRestriction: Bool = {
                    if signs.restricted { return true }
                    if signs.target == .mention { return true }
                    if signs.oppositeFacility != nil { return true }
                    if case .listed(let site) = signs.target, site.arrow != nil { return true }
                    if !signs.roomRanges.isEmpty { return true }
                    if signs.blockHintArrow != nil || signs.wallBlockLetter != nil { return true }
                    if coord.isSeekingFloorTransfer && signs.transferArrow != nil { return true }
                    if signs.signboard || signs.isFloorMap || signs.nearbyRoom != nil { return true }
                    return false
                }()

                if voted || isSameFreshPlate || corroboratedPlate || immediateDirectionalOrRestriction {
                    let cue = coord.ingestSigns(signs, ocrLines: lines, at: key.pose, currentPose: current, entrance: proximity)
                    if coord.consumeTargetSignRequest() {
                        forceTargetSignNextFrame = true
                        lastTargetSignPose = nil
                        lastCapturedPose = nil
                        nextSceneAt = -.infinity
                    }
                    coordinator = coord
                    if let cue {
                        present(cue)
                        syncPublishedState()
                    }
                } else if firstConfidentPlateAsMention {
                    var mentionSigns = signs
                    mentionSigns.target = .mention
                    if let cue = coord.ingestSigns(mentionSigns, ocrLines: lines, at: key.pose, currentPose: current, entrance: proximity) {
                        coordinator = coord
                        present(cue)
                        syncPublishedState()
                    } else {
                        coordinator = coord
                    }
                } else if signs == WayfindingSigns(), !lines.isEmpty {
                    // Forward weak OCR fragments so unreadable signs can trigger aim guidance.
                    if let cue = coord.ingestSigns(signs, ocrLines: lines, at: key.pose, currentPose: current, entrance: nil) {
                        coordinator = coord
                        present(cue)
                        syncPublishedState()
                    } else {
                        coordinator = coord
                    }
                }
            }
            if !lines.isEmpty || loggedParsedSigns != nil {
                recordFrameAnalysis(pose: key.pose, ocrLines: lines, parsedSigns: loggedParsedSigns, vlm: nil)
            }

            // Fast Apple Vision door detector (~0.55s): catches doors IMMEDIATELY during "环绕四周"
            // sweeping without forcing the user to freeze-hold at the door for 4 seconds!
            if var latestCoord = coordinator,
               (latestCoord.journey.requiresExit || latestCoord.journey.searchTarget.isClassroomDoor) {
                let doorSightings = key.features.filter { $0.kind == .door }
                let bestDoor: (region: SceneRegion, confidence: Double)? = {
                    if let top = doorSightings.max(by: { $0.confidence < $1.confidence }) {
                        let midX = top.box.center.0
                        let region: SceneRegion = midX < 0.38 ? .left : (midX > 0.62 ? .right : .center)
                        return (region, top.confidence)
                    }
                    if let label = key.signs?.scene.door {
                        let region: SceneRegion = label == "左侧" ? .left : (label == "右侧" ? .right : .center)
                        return (region, key.signs?.scene.geometricDoor == true ? 0.71 : 0.80)
                    }
                    return nil
                }()
                if let bestDoor,
                   let doorCue = latestCoord.ingestFastDoorSighting(region: bestDoor.region, confidence: bestDoor.confidence, at: key.pose, currentPose: current) {
                    let wantsScene = latestCoord.consumeFreshSceneRequest()
                    coordinator = latestCoord
                    if wantsScene {
                        lastCapturedPose = nil
                        nextSceneAt = -.infinity
                        camera.requestKey()
                    }
                    present(doorCue)
                    syncPublishedState()
                } else {
                    coordinator = latestCoord
                }
            }

            // Fast ~12ms Neural-Engine pedestrian side-yield / close-stop avoidance while walking straight in corridors.
            if let jpeg = key.jpeg,
               let latestCoord = coordinator,
               latestCoord.activeStepPermit != nil,
               latestCoord.pendingTurn == nil,
               !latestCoord.isSweeping,
               now - lastFastPedestrianCheckAt >= 0.45 {
                lastFastPedestrianCheckAt = now
                let token = sessionToken
                let pedPose = current
                Task { [weak self] in
                    let hit = await Task.detached(priority: .userInitiated) {
                        FieldNavigation.fastPedestrianSighting(jpeg)
                    }.value
                    await MainActor.run { [weak self] in
                        guard let self, self.sessionToken == token, self.canGuide,
                              var coord = self.coordinator, let hit else { return }
                        if let pedCue = coord.ingestFastPedestrianSighting(midX: hit.midX, height: hit.height, at: pedPose) {
                            self.coordinator = coord
                            self.present(pedCue)
                            self.syncPublishedState()
                        } else {
                            self.coordinator = coord
                        }
                    }
                }
            }

            // Trigger latest-frame on-device Apple Intelligence multimodal scene analysis.
            scheduleSceneAnalysis(key)

        case .error(let reason):
            guard canGuide else { return }
            guidance = reason
            guidanceKind = .status

        case .frame: break
        #if DEBUG && targetEnvironment(simulator)
        case .preview: break
        #endif
        }
    }

    private func scheduleSceneAnalysis(_ key: KeyObservation) {
        guard canGuide, sceneTask == nil, now >= nextSceneAt,
              let jpeg = key.jpeg, key.pose.normal,
              let coord = coordinator else { return }

        let target = coord.journey.searchTarget
        let seekingTransfer = coord.isSeekingFloorTransfer
        let forcedSignCheck = forceTargetSignNextFrame
        if forcedSignCheck {
            guard coord.yawRateDegPerSec <= 55.0 else { return }
        } else if coord.isSweeping {
            // During active "环绕四周" sweeping, run back-to-back ~1 FPS snapshots while panning (<= 48°/s).
            guard coord.isAcceptableForSweepVision else { return }
            if let prev = lastCapturedPose,
               prev.id.sameWorld(key.pose.id),
               abs(turnAngle(prev.heading - key.pose.heading)) < 14,
               now - lastSceneCompletedAt < 0.75 {
                return
            }
        } else if coord.isWalkingStraightForVision || coord.isAcceptableForCorridorVision {
            // Continuous rolling VLM at >= ~1 FPS during straight corridor walking (no 2s–5s dead zones!).
            guard coord.yawRateDegPerSec <= 55.0 else { return }
            if let prev = lastCapturedPose,
               prev.id.sameWorld(key.pose.id),
               abs(turnAngle(prev.heading - key.pose.heading)) < 10,
               prev.position.groundDistance(key.pose.position) < 0.40,
               now - lastSceneCompletedAt < 0.75 {
                return
            }
        } else if let turn = coord.pendingTurn, !turn.reachedNotified {
            if turn.locksOnOpenCorridor {
                // Visual Corridor Lock-On: keep 368px FastSceneScan running continuously during corridor turns
                // so we call "到位了，正前方就是走廊！" the instant the open corridor aligns ahead!
                guard coord.yawRateDegPerSec <= 55.0 else { return }
                if let prev = lastCapturedPose,
                   prev.id.sameWorld(key.pose.id),
                   abs(turnAngle(prev.heading - key.pose.heading)) < 12,
                   now - lastSceneCompletedAt < 0.65 {
                    return
                }
            } else if key.pose.time - turn.startedAt < 6.0 {
                return
            }
        } else {
            // NEVER freeze VLM just because the user starts navigating while walking or moving gently!
            // Only skip frames during fast spinning (> 55°/s) where motion blur ruins recognition.
            guard coord.yawRateDegPerSec <= 55.0 else { return }
            if let prev = lastCapturedPose,
               prev.id.sameWorld(key.pose.id),
               abs(turnAngle(prev.heading - key.pose.heading)) < 10,
               prev.position.groundDistance(key.pose.position) < 0.20,
               now - lastSceneCompletedAt < 0.85 {
                return
            }
        }

        let token = sessionToken
        nextSceneAt = now + 0.06
        inFlightCapturePose = key.pose

        let ocrLines = key.signs?.lines ?? []
        let seekingDoor = coord.journey.requiresExit || coord.journey.searchTarget.isClassroomDoor
        let activeCorridorTurn = coord.pendingTurn.map { !$0.reachedNotified && $0.locksOnOpenCorridor } ?? false
        let isPosterFrame = SignParser.isPredominantlyPosterFrame(ocrLines, for: target)
        let visionSawSignBox = !isPosterFrame && key.features.contains { $0.kind == .sign && $0.confidence >= 0.68 }
        let ocrHasSignEvidence = !isPosterFrame && Self.hasWayfindingSignEvidence(in: ocrLines, for: target)
        let isRoomTarget: Bool = {
            if case .room = target { return true }
            return false
        }()

        // SINGLE-VLM-PER-FRAME ROUTER:
        // Never chain 2 or 3 sequential VLM calls on one aging JPEG (which caused 5.6s stale lag!).
        // First run 20ms Vision classifier, then run EITHER 768px TargetSignReadout (~1.1s) OR 368px FastSceneScan (~1.0s)
        // on this fresh frame, escalating to the next fresh frame immediately whenever a sign appears!
        sceneTask = Task { [weak self] in
            guard let self else { return }
            defer {
                Task { @MainActor [weak self] in
                    self?.sceneTask = nil
                    self?.inFlightCapturePose = nil
                }
            }
            do {
                let isFacilityTarget = !isRoomTarget || seekingTransfer
                let (bonus, compactPlaqueSpotted) = await Task.detached(priority: .userInitiated) {
                    let b = FieldNavigation.fastVisionWayfindingSignals(jpeg)
                    let p = isFacilityTarget && !isPosterFrame
                        ? FieldNavigation.hasCompactIconPlaque(jpeg, ocrLines: ocrLines, target: target)
                        : false
                    return (b, p)
                }.value
                guard !Task.isCancelled, self.sessionToken == token, self.canGuide else { return }

                let visionSpottedMap = bonus.map >= 0.45 && !isPosterFrame
                let glassDecalVisible = FieldNavigation.detectCloseGlassDoorDecal(in: ocrLines) != nil
                let visionSpottedSign = bonus.sign >= 0.72 && (!glassDecalVisible || isFacilityTarget) && !isPosterFrame
                let urgentStairsSafety = bonus.stairs >= 0.72 && !seekingTransfer && target != .facility(.stairs)
                let coordSnapshot = self.coordinator
                let isSweepingNow = coordSnapshot?.isSweeping == true
                let walkingContinuous = coordSnapshot?.activeStepPermit?.pace == .continuousCorridor
                // NEVER starve FastSceneScan whether walking, sweeping, OR standing idle (fixes 8.5s `[clipped]` starvation!).
                let fastSceneStarved = (self.now - self.lastFastSceneCompletedAt >= 2.5)
                let sweepNeedsFastScene = isSweepingNow && (self.now - self.lastFastSceneCompletedAt >= 2.0)
                let lockedWalkingToDoor = coordSnapshot?.targetDoorApproach != nil
                    && coordSnapshot?.targetDoorApproach?.stage != .aligningToDoor
                let alreadyCheckedHere = coordSnapshot?.alreadyCheckedIrrelevantSign(at: key.pose, ocrLines: ocrLines) ?? false
                // NEVER let a glass lobby door stripe block facility icon detection (`200446_172/195` restroom icons sit beside glass!).
                let canRunSignReadout = !seekingDoor && !activeCorridorTurn && !urgentStairsSafety && !lockedWalkingToDoor
                    && (!glassDecalVisible || isFacilityTarget)
                    && (forcedSignCheck || !alreadyCheckedHere)
                    && (forcedSignCheck || !self.recentlyCheckedTargetSign(at: key.pose))
                // Strict FastSceneScan anti-starvation + unified speculative pacing:
                // 1) During the first 2.5s of session launch, ALWAYS let `FastSceneScan` assess the hallway FIRST!
                // 2) Never starve FastSceneScan (`>= 2.5s`) with routine OCR or speculative non-OCR scans!
                // 3) Apply a unified cooldown (`16.0s` while walking straight, `8.0s` when stationary) across ALL speculative
                //    non-OCR triggers so iPhone Air stays cool at ~1.3s latency instead of throttling to 2.6–3.9s!
                // 4) Real OCR wayfinding signs (`ocrHasSignEvidence`) & VLM-escalated reads (`forcedSignCheck`) run at 0s priority
                //    as long as FastSceneScan is NOT starved!
                let pastStartupWindow = (self.now - self.startedUptime >= 2.5)
                let inPostTurnQuietWindow = coordSnapshot?.isInPostTurnOrSignQuietWindow(at: key.pose) ?? false
                let minSpeculativeGap: Double = walkingContinuous ? 16.0 : 8.0
                let speculativeCooldownOK = pastStartupWindow && !inPostTurnQuietWindow
                    && (self.now - self.lastPlaqueProbeAt >= minSpeculativeGap)
                let plaqueTrigger = compactPlaqueSpotted && self.facilitySceneStreak >= 2
                let speculativeVisualTrigger = speculativeCooldownOK
                    && !fastSceneStarved && !sweepNeedsFastScene
                    && (visionSawSignBox || visionSpottedMap || visionSpottedSign || plaqueTrigger)
                let ocrSignTrigger = ocrHasSignEvidence && !fastSceneStarved && !sweepNeedsFastScene
                let runSignReadoutOnly = canRunSignReadout && (forcedSignCheck || ocrSignTrigger || speculativeVisualTrigger)

                if runSignReadoutOnly {
                    let allowWideBandFallback = forcedSignCheck || ocrHasSignEvidence
                    let activeHintBox: CGRect? = {
                        guard forcedSignCheck, let h = self.lastTargetPriorityBox,
                              h.pose.id.sameWorld(key.pose.id),
                              self.now - h.time <= 3.0,
                              abs(turnAngle(h.pose.heading - key.pose.heading)) <= 16.0 else { return nil }
                        return h.box
                    }()
                    if !ocrHasSignEvidence && !forcedSignCheck {
                        self.lastPlaqueProbeAt = self.now
                    }
                    self.forceTargetSignNextFrame = false
                    self.facilitySceneStreak = 0
                    let inferredPrefix = coordSnapshot?.inferredBuildingPrefix
                    if let (readout, _, signSeconds, cropLabel) = try await FieldNavigation.readTargetSign(
                        jpeg, target: target, ocrLines: ocrLines, seekingFloorTransfer: seekingTransfer, inferredPrefix: inferredPrefix, allowWideBandFallback: allowWideBandFallback, hintBox: activeHintBox, allowHighBladeSigns: forcedSignCheck
                    ) {
                        guard !Task.isCancelled, self.sessionToken == token, self.canGuide else { return }
                        if !cropLabel.hasSuffix("[clipped]") {
                            self.sceneLatencies.append(signSeconds)
                            self.lastVisionSeconds = signSeconds
                        }
                        self.lastSceneCompletedAt = self.now
                        self.lastCapturedPose = key.pose
                        // ALWAYS record `lastTargetSignPose` (shorter 2.2s cooldown on `.tooBlurry`/`[clipped]`, 5.0s otherwise)
                        // so a side-clipped wall board can NEVER spin in a 0.00s infinite starvation loop!
                        self.lastTargetSignPose = (key.pose, self.now, readout.status == .tooBlurry)
                        if readout.signIcon != .none {
                            self.sceneSummary = "\(readout.region.labelZh)\(readout.signIcon.labelZh)"
                        }
                        if let current = self.camera.latestPose(), var coord = self.coordinator {
                            let signCue = coord.ingestTargetSign(readout, ocrLines: ocrLines, at: key.pose, currentPose: current)
                            let wantsScene = coord.consumeFreshSceneRequest()
                            let didResolveSign = signCue != nil
                                || readout.status == .directionalClue
                                || readout.status == .entranceHere
                                || readout.status == .wrongGenderRestroom
                                || readout.status == .sharedRestroomHere
                            self.coordinator = coord
                            if let signCue {
                                self.present(signCue)
                            }
                            self.syncPublishedState()
                            let arrowStr = readout.targetArrow?.rawValue ?? (readout.arrowBothSides ? "LR" : nil)
                            self.recordFrameAnalysis(
                                pose: key.pose,
                                ocrLines: ocrLines,
                                parsedSigns: nil,
                                vlm: OfflineVLMLogEntry(
                                    mode: "targetSign",
                                    crop: cropLabel,
                                    latencySec: (signSeconds * 100).rounded() / 100,
                                    signIcon: readout.signIcon.rawValue,
                                    signArrow: arrowStr,
                                    matchStatus: readout.status.rawValue,
                                    corridorLayout: nil,
                                    passableAisle: nil,
                                    door: nil,
                                    summaryZh: "\(readout.region.labelZh)\(readout.signIcon.labelZh)"
                                )
                            )
                            // Pull a fresh frame for FastSceneScan after `.notOnSign`, NEVER looping instantaneously on `[clipped]`!
                            if wantsScene || (!didResolveSign && !cropLabel.hasSuffix("[clipped]")) {
                                self.lastCapturedPose = nil
                                self.nextSceneAt = -.infinity
                                self.camera.requestKey()
                            }
                        }
                        return
                    }
                }

                // Scene-Priority Path: Ultra-Fast 512px FastSceneScan (~1.0s) + fused 20ms Vision signals!
                var (fact, _, seconds) = try await FieldNavigation.analyzeFastScene(jpeg)
                // Suppress false `directionalBoard` / `directoryOrMap` hallucinations caused by corridor research posters & cork boards!
                if isPosterFrame && (fact.signIcon == .directionalBoard || fact.signIcon == .directoryOrMap || fact.signIcon == .unreadable) {
                    fact.signIcon = .none
                    fact.signKind = .none
                }
                // Never mislabel a wall directory (`4F DIRECTORY`) as a single room plaque!
                if fact.signIcon == .roomPlaque {
                    let usableOCR = ocrLines.filter { $0.confidence >= 0.35 && !SignParser.isNoiseOrPosterLine($0.text) }
                    let joinedOCR = usableOCR.map(\.text).joined(separator: " ").uppercased()
                    if joinedOCR.contains("DIRECTORY") || joinedOCR.contains("目录") || joinedOCR.contains("FLOOR PLAN")
                        || Set(SignParser.plausibleWayfindingRoomCodes(in: usableOCR.map(\.text)).compactMap { SignParser.roomParts($0)?.number }).count >= 2 {
                        fact.signIcon = .directoryOrMap
                        fact.signKind = .directoryOrMap
                    }
                }
                if glassDecalVisible && fact.signIcon == .directionalBoard {
                    // Never mislabel a glass door's branding decal stripe as a corridor directional signboard!
                    fact.signIcon = .none
                    fact.signKind = .none
                    if fact.doorStatus == .none {
                        fact.doorStatus = .glassDoor
                        fact.doorRegion = FieldNavigation.detectCloseGlassDoorDecal(in: ocrLines) ?? .center
                    }
                }
                if bonus.stairs >= 0.58 && !fact.stepsVisible {
                    fact.stepsVisible = true
                    if fact.summaryZh.isEmpty { fact.summaryZh = "可见台阶" }
                }
                if bonus.elevator >= 0.45 && fact.signIcon == .none && (seekingTransfer || target == .facility(.lift)) {
                    fact.signIcon = .elevator
                    fact.signKind = .doorPlaque
                    fact.signRegion = .center
                    fact.signReadable = .readable
                    fact.summaryZh = "正前方电梯门"
                }
                if !seekingDoor && fact.signIcon == .none {
                    if visionSpottedMap {
                        fact.signIcon = .directoryOrMap
                        fact.signKind = .directoryOrMap
                        fact.signRegion = .center
                        fact.signReadable = .tooFarOrAngled
                        if fact.summaryZh.isEmpty { fact.summaryZh = "正前方楼层概览或目录牌" }
                    } else if visionSpottedSign && ocrHasSignEvidence {
                        // NEVER fabricate a fake `directionalBoard` from generic Vision `sign` hits (green EXIT lights,
                        // fire alarm buttons, fire cabinets) when VLM saw `sign=none` and OCR has NO wayfinding text!
                        fact.signIcon = .directionalBoard
                        fact.signKind = .directionalSign
                        fact.signRegion = .center
                        fact.signReadable = .tooFarOrAngled
                        if fact.summaryZh.isEmpty { fact.summaryZh = "正前方方向路牌" }
                    }
                }
                guard !Task.isCancelled, self.sessionToken == token, self.canGuide else { return }
                self.sceneLatencies.append(seconds)
                self.lastVisionSeconds = seconds
                self.lastSceneCompletedAt = self.now
                self.lastFastSceneCompletedAt = self.now
                self.lastCapturedPose = key.pose
                if !fact.summaryZh.isEmpty { self.sceneSummary = fact.summaryZh }

                let fastSpottedMatchingFacilityIcon: Bool = {
                    if seekingTransfer {
                        return fact.signIcon == .elevator || fact.signIcon == .stairs
                    }
                    switch target {
                    case .facility(let kind):
                        switch (kind, fact.signIcon) {
                        case (.restroom, .restroomMen), (.restroom, .restroomWomen), (.restroom, .restroomBoth), (.restroom, .restroomAccessible),
                             (.mensRestroom, .restroomMen), (.mensRestroom, .restroomWomen), (.mensRestroom, .restroomBoth), (.mensRestroom, .restroomAccessible),
                             (.womensRestroom, .restroomWomen), (.womensRestroom, .restroomMen), (.womensRestroom, .restroomBoth), (.womensRestroom, .restroomAccessible),
                             (.accessibleRestroom, .restroomAccessible), (.accessibleRestroom, .restroomBoth),
                             (.lift, .elevator),
                             (.stairs, .stairs),
                             (.exit, .exitSign):
                            return true
                        default:
                            return false
                        }
                    case .room, .named:
                        return false
                    }
                }()
                let spottedBoardOrDirectory = !isPosterFrame && (fact.signIcon == .directionalBoard || fact.signIcon == .directoryOrMap)
                let spottedRoomPlaque = isRoomTarget && !isPosterFrame && fact.signIcon == .roomPlaque
                if !isRoomTarget || seekingTransfer {
                    self.facilitySceneStreak += 1
                } else {
                    self.facilitySceneStreak = 0
                }
                // Escalate ONLY when FastSceneScan itself actually spotted a matching facility icon, directional board,
                // directory, or room plaque — NEVER bypass `minSpeculativeGap` with unthrottled `compactPlaqueSpotted`
                // (`201456` t=34..62s burned 8x empty-doorway bladePlaque calls and thermally throttled VLM 1.35s -> 2.85s!).
                let escalateNextFreshFrame = !seekingDoor && !activeCorridorTurn && !fact.stepsVisible
                    && (fastSpottedMatchingFacilityIcon || spottedBoardOrDirectory || spottedRoomPlaque)

                if let current = self.camera.latestPose(), var coord = self.coordinator {
                    let canEscalateHere = escalateNextFreshFrame
                        && (fastSpottedMatchingFacilityIcon || spottedRoomPlaque || (!coord.alreadyCheckedIrrelevantSign(at: key.pose, ocrLines: ocrLines) && !self.recentlyCheckedTargetSign(at: key.pose)))
                    if canEscalateHere {
                        self.forceTargetSignNextFrame = true
                        self.lastCapturedPose = nil
                        self.nextSceneAt = -.infinity
                        self.camera.requestKey()
                        // Only pause walking when VLM itself spotted a matching facility icon, room plaque, OR a board corroborated by OCR
                        // (NEVER freeze walking on a weak Vision `bonus.sign` fire-hydrant or poster guess!).
                        let worthPausingWalk = fastSpottedMatchingFacilityIcon
                            || (spottedRoomPlaque && ocrHasSignEvidence)
                            || (spottedBoardOrDirectory && (ocrHasSignEvidence || visionSpottedMap))
                        if worthPausingWalk {
                            if let pauseCue = coord.pauseWalkForSignCheck(label: fact.signIcon.labelZh, region: fact.signRegion, at: current) {
                                self.coordinator = coord
                                self.present(pauseCue)
                                self.syncPublishedState()
                                self.recordFrameAnalysis(
                                    pose: key.pose,
                                    ocrLines: ocrLines,
                                    parsedSigns: nil,
                                    vlm: OfflineVLMLogEntry(
                                        mode: "fastScene+pause",
                                        crop: "full(384)",
                                        latencySec: (seconds * 100).rounded() / 100,
                                        signIcon: fact.signIcon.rawValue,
                                        signArrow: fact.signArrow?.rawValue,
                                        matchStatus: nil,
                                        corridorLayout: fact.corridorLayout.rawValue,
                                        passableAisle: fact.passableAisle.rawValue,
                                        door: "\(fact.doorStatus.rawValue)@\(fact.doorRegion.rawValue)",
                                        summaryZh: fact.summaryZh
                                    )
                                )
                                return
                            }
                            // If already stationary facing the sign, let the immediate fresh 768px frame read it in ~1.0s without premature "靠近一小步"!
                            if coord.activeStepPermit == nil {
                                self.coordinator = coord
                                self.syncPublishedState()
                                return
                            }
                        }
                    }

                    let cue = coord.ingestScene(fact, at: key.pose, currentPose: current)
                    let wantsScene = coord.consumeFreshSceneRequest()
                    let wantsSign = coord.consumeTargetSignRequest()
                    self.coordinator = coord
                    if wantsSign {
                        self.forceTargetSignNextFrame = true
                        self.lastTargetSignPose = nil
                    }
                    if wantsScene || wantsSign {
                        self.lastCapturedPose = nil
                        self.nextSceneAt = -.infinity
                        self.camera.requestKey()
                    }
                    if let cue { self.present(cue) }
                    self.syncPublishedState()
                    self.recordFrameAnalysis(
                        pose: key.pose,
                        ocrLines: ocrLines,
                        parsedSigns: nil,
                        vlm: OfflineVLMLogEntry(
                            mode: "fastScene",
                            crop: "full(384)",
                            latencySec: (seconds * 100).rounded() / 100,
                            signIcon: fact.signIcon.rawValue,
                            signArrow: fact.signArrow?.rawValue,
                            matchStatus: nil,
                            corridorLayout: fact.corridorLayout.rawValue,
                            passableAisle: fact.passableAisle.rawValue,
                            door: "\(fact.doorStatus.rawValue)@\(fact.doorRegion.rawValue)",
                            summaryZh: fact.summaryZh
                        )
                    )
                }
            } catch {
                guard !Task.isCancelled, self.sessionToken == token else { return }
                self.sceneErrors += 1
                self.refreshModelStatus()
            }
        }
    }

    private func recentlyCheckedTargetSign(at pose: FramePose) -> Bool {
        guard let last = lastTargetSignPose,
              last.pose.id.sameWorld(pose.id) else {
            return false
        }
        let maxAge: Double = last.isBlurry ? 2.4 : 5.0
        guard now - last.time <= maxAge,
              abs(turnAngle(last.pose.heading - pose.heading)) <= 16.0,
              last.pose.position.groundDistance(pose.position) <= 0.45 else {
            return false
        }
        return true
    }

    private static func hasWayfindingSignEvidence(in lines: [SignLine], for target: Destination) -> Bool {
        if SignParser.isPredominantlyPosterFrame(lines, for: target) { return false }
        let usable = lines.filter { $0.confidence >= 0.28 && !SignParser.isNoiseOrPosterLine($0.text) }
        guard !usable.isEmpty else { return false }
        let explicitRoom: String? = {
            if case .room(let c) = target { return c }
            return nil
        }()
        let joined = usable.map { SignParser.stripBrandingHeader($0.text) }.joined(separator: " ").uppercased()
        if joined.contains("←") || joined.contains("→") || joined.contains("↑") || joined.contains("↓")
            || joined.contains("⬅") || joined.contains("➡") || joined.contains("⬆") || joined.contains("⬇") {
            return true
        }
        if joined.range(of: #"\b(?:LEVEL|FLOOR|BLOCK|WING|ZONE|DIRECTORY|ORECTORY|INDEX|EXIT|LIFT|ELEVATOR|STAIR|STAIRCASE|TOILET|RESTROOM|WASHROOM|WC|MEN|WOMEN|MALE|FEMALE|GENTS|LADIES|ACCESSIBLE|DISABLED|DISABLE|WHEELCHAIR|HANDICAP|STAFF\s+OFFICES|LIBRARY|LOBBY|RECEPTION|GROUND|BASEMENT|GF|LG|B[1-3]|[1-9]F)\b|洗手间|卫生间|洗手間|衛生間|男厕|女厕|厕所|廁所|无障碍|残障|电梯|電梯|楼梯|樓梯|扶梯|出口|安全出口|楼层|樓層|目录|目錄|概览|概覽|导览|導覽|平面图|疏散图|大厅|大堂|图书馆|区[东西南北]"#,
                        options: .regularExpression) != nil {
            return true
        }
        // Multi-room wall directories (`SA238-SA248`, `SA254 / SA236 / SA231`) ALWAYS trigger TargetSignReadout
        // even when searching for a facility, because their icon+arrow bar (`[🚹🚺][🛗][🪜] →`) sits above the room rows!
        if usable.contains(where: { !SignParser.extractRoomRanges(in: $0.text, arrow: nil, for: .room("000"), flexiblePrefix: true).isEmpty })
            || Set(SignParser.plausibleWayfindingRoomCodes(in: usable.map(\.text)).compactMap { SignParser.roomParts($0)?.number }).count >= 2 {
            return true
        }
        // Single classroom plaques like `SA236 Lecture Theatre` or `SC321` do NOT trigger targetSign VLM calls when seeking a facility!
        guard explicitRoom != nil else { return false }
        if joined.range(of: #"\b(?:LECTURE|THEATRE|THEATER|ROOM|CLASSROOM|OFFICE|OFFICES|MEETING|LABORATORY|DEPARTMENT)\b|阶梯教室|教室|办公室|会议室|实验室|报告厅"#,
                        options: .regularExpression) != nil {
            return true
        }
        if !SignParser.plausibleWayfindingRoomCodes(in: usable.map(\.text), keeping: explicitRoom).isEmpty {
            return true
        }
        // Catch partial/slightly garbled room numbers (e.g. "S0102", "BSC54", "58323") so blurry plaques immediately escalate!
        return joined.range(of: #"\b(?:[A-Z]{1,3}[0-9]{2,4}[A-Z]?|(?:58|50)[0-9]{3}|[1-9][0-9]{2}[A-Z]?)\b"#, options: .regularExpression) != nil
    }

    private func present(_ cue: OfflineCue) {
        let t = now
        let decision = speechArbiter.decide(for: cue, at: t, isBusy: feedback.isBusy)
        guard case .speak(let effectiveInterrupt, _) = decision else {
            return
        }

        guidance = cue.text
        guidanceKind = cue.kind
        // Only emit unmistakable, semantically distinct haptics synchronized with speech:
        // - `.emergency` (double pulse) = immediate danger stop ("停！...")
        // - `.warning` = stairs / glass door / wrong-way / drift-return
        // - `.arrival` = turn reached ("到位，停！"), centered ("正了，直走！"), or arrived at door!
        // - `.start` = session start
        // Routine `.alignment` and `.guidance` cues stay vibration-free so the user NEVER wonders why the phone buzzed!
        let rawHaptic: NavigationHaptic? = switch cue.haptic {
        case "emergency": .emergency
        case "warning": .warning
        case "arrival": .arrival
        case "guidance": .guidance
        case "start": .start
        default: nil
        }

        // Hardware-level haptic pacing: physically prevent rapid vibration storms,
        // while NEVER allowing low-priority `.alignment` turn ticks to silence critical `.arrival` ("到位了，请停住！") haptics!
        let haptic: NavigationHaptic?
        if rawHaptic == .emergency {
            if t - lastEmergencyHapticAt >= 1.5 {
                lastEmergencyHapticAt = t
                lastHapticAt = t
                haptic = .emergency
            } else {
                haptic = nil
            }
        } else if rawHaptic == .arrival {
            if t - lastArrivalHapticAt >= 0.35 {
                lastArrivalHapticAt = t
                lastHapticAt = t
                haptic = .arrival
            } else {
                haptic = nil
            }
        } else if let rawHaptic {
            if t - lastHapticAt >= 0.9 {
                lastHapticAt = t
                haptic = rawHaptic
            } else {
                haptic = nil
            }
        } else {
            haptic = nil
        }

        if cue.kind == .emergencyStop {
            recordSpeech(kind: cue.kind.rawValue, displayText: cue.text, spokenText: cue.speech, interrupt: effectiveInterrupt, haptic: haptic.map { "\($0)" })
            feedback.deliver(cue.speech, sound: sound, haptic: haptic, interrupt: effectiveInterrupt)
            return
        }

        if cue.kind == .advanceStep, let permitID = cue.permitID {
            recordSpeech(kind: cue.kind.rawValue, displayText: cue.text, spokenText: cue.speech, interrupt: effectiveInterrupt, haptic: haptic.map { "\($0)" })
            feedback.deliver(cue.speech, sound: sound, haptic: haptic, interrupt: effectiveInterrupt, valid: { [weak self] in
                guard let self, self.canGuide else { return false }
                return self.coordinator?.activeStepPermit?.id == permitID
            })
            return
        }

        recordSpeech(kind: cue.kind.rawValue, displayText: cue.text, spokenText: cue.speech, interrupt: effectiveInterrupt, haptic: haptic.map { "\($0)" })
        feedback.deliver(cue.speech, sound: sound, haptic: haptic, interrupt: effectiveInterrupt)
    }

    private func updateAutopilotTelemetry(with coord: OfflineRouteCoordinator, pose: FramePose?) {
        let p = pose ?? camera.latestPose()
        autopilot.pose = p
        autopilot.leftWallMeters = coord.latestLeftWallMeters
        autopilot.rightWallMeters = coord.latestRightWallMeters
        if let p {
            autopilot.targetHeading = coord.autopilotGuidanceHeading(at: p)
            let plan = coord.reasonedRoutePlan(at: p)
            if let prevY = autopilot.smoothedFloorY, abs(plan.floorY - prevY) < 0.65 {
                autopilot.smoothedFloorY = prevY * 0.88 + plan.floorY * 0.12
            } else {
                autopilot.smoothedFloorY = plan.floorY
            }
            autopilot.plan = plan
        } else {
            autopilot.plan = nil
        }
        if coord.journey.stage == .arrived
            || coord.targetDoorApproach?.stage == .enteredDoorway {
            autopilot.mode = .arrived
        } else if let p, coord.hasActiveFrontHazard(at: p) {
            autopilot.mode = .hazardStop
        } else if let turn = coord.pendingTurn {
            let visuallyReached = turn.reachedNotified && (!turn.fineAdjusting || turn.fineAdjustAlignedAt != nil)
            autopilot.mode = .turning(turn.direction, reached: visuallyReached)
        } else if coord.isSweeping {
            autopilot.mode = .sweeping(progress: coord.sweepFraction)
        } else if let permit = coord.activeStepPermit {
            autopilot.mode = permit.pace == .continuousCorridor ? .walkingCorridor : .cautiousApproach
        } else if coord.activeGoal != nil || coord.targetDoorApproach != nil {
            autopilot.mode = .cautiousApproach
        } else {
            autopilot.mode = .standby
        }
    }

    private func syncPublishedState() {
        guard let coord = coordinator else { return }
        updateAutopilotTelemetry(with: coord, pose: camera.latestPose())
        camera.setSeekDoorClues(coord.journey.requiresExit || coord.journey.searchTarget.isClassroomDoor)
        if journey != coord.journey { journey = coord.journey }
        if honestStopped != coord.honestStopped { honestStopped = coord.honestStopped }
        if canConfirmAction != coord.pendingConfirmAction { canConfirmAction = coord.pendingConfirmAction }
        if pendingTurnDirection != coord.pendingTurn?.direction { pendingTurnDirection = coord.pendingTurn?.direction }
        if isSweeping != coord.isSweeping { isSweeping = coord.isSweeping }
        if doorApproachStage != coord.targetDoorApproach?.stage { doorApproachStage = coord.targetDoorApproach?.stage }
        let nextReasonTag = autopilot.plan?.reasoningTag ?? ""
        if reasoningTag != nextReasonTag { reasoningTag = nextReasonTag }
        // Keep the live HUD clean without distracting "经过门牌" room-code pills (roomTrail stays active internally).
        if !trailSummary.isEmpty { trailSummary = "" }

        let nextFloor: String
        if let f = coord.confirmedFloor {
            nextFloor = coord.confirmedTargetOnCurrentFloor ? "当前楼层：\(f) · 目录已确认目标在本层" : "当前楼层：\(f)"
        } else {
            nextFloor = ""
        }
        if floorSummary != nextFloor { floorSummary = nextFloor }
        if crossFloorSummary != coord.crossFloorSummary { crossFloorSummary = coord.crossFloorSummary }

        let nextRange = coord.seenRangeSummaries.isEmpty ? "" : "已读区间：" + coord.seenRangeSummaries.suffix(3).joined(separator: " · ")
        if rangeSummary != nextRange { rangeSummary = nextRange }

        let nextTitle: String
        if coord.journey.stage == .arrived { nextTitle = "已确认到达" }
        else if paused { nextTitle = "已暂停" }
        else if coord.targetDoorApproach?.stage == .enteredDoorway { nextTitle = "已顺利进门 · 到达目的地" }
        else if coord.targetDoorApproach?.stage == .turningIntoDoorway { nextTitle = "已到门口旁 · 转身正对门口" }
        else if coord.targetDoorApproach?.stage == .atDoorThreshold { nextTitle = "正对门口 · 请探框进门" }
        else if coord.honestStopped { nextTitle = "线索不足 · 已停下" }
        else if case .atTransfer(let toFloor, _, let via) = coord.crossFloorPhase {
            nextTitle = "请乘\(via)前往\(SignParser.floorDisplayZh(toFloor))"
        }
        else if coord.journey.action?.confirmsDestination == true { nextTitle = "已到目标入口旁 · 请确认" }
        else if let turn = coord.pendingTurn {
            if turn.fineAdjusting {
                if turn.fineAdjustAlignedAt != nil {
                    nextTitle = "方向正了 · 准备出发"
                } else {
                    let adjWord = turn.direction == .left ? "向左微调" : "向右微调"
                    nextTitle = "方向略偏 · 请\(adjWord)"
                }
            } else if turn.reachedNotified {
                nextTitle = "到位了 · 请站稳"
            } else {
                let dirWord = turn.direction == .around ? "掉头" : (turn.direction == .left ? "向左转" : "向右转")
                nextTitle = "请原地\(dirWord) · 到位叫停"
            }
        }
        else if let p = camera.latestPose(), coord.isInCautiousStepsZone(at: p) { nextTitle = "前方台阶 · 配合白杖慢行" }
        else if coord.targetDoorApproach?.stage == .walkingToDoor { nextTitle = "已正对门口 · 走向进门处" }
        else if coord.targetDoorApproach?.stage == .aligningToDoor { nextTitle = "识别到门牌 · 转向门口" }
        else if coord.isSweeping { nextTitle = "慢慢环绕四周扫描中" }
        else if let permit = coord.activeStepPermit {
            nextTitle = permit.pace == .continuousCorridor ? "走廊畅通 · 请继续向前" : "请向前迈一小步"
        }
        else if case .seekingTransfer(_, let toFloor, let goingUp) = coord.crossFloorPhase {
            nextTitle = "跨楼层 · 找电梯/楼梯\(goingUp ? "上" : "下")\(SignParser.floorDisplayZh(toFloor))"
        }
        else if coord.journey.searchTarget.isClassroomDoor { nextTitle = "寻找门口" }
        else if coord.journey.requiresExit { nextTitle = "房间内 · 寻找出口" }
        else { nextTitle = "走廊找「\(coord.destinationText)」" }
        if stageTitle != nextTitle { stageTitle = nextTitle }
    }

    private func recordSpeech(kind: String, displayText: String, spokenText: String, interrupt: Bool, haptic: String?) {
        let t = now
        let elapsed = max(0, ((t - startedUptime) * 100).rounded() / 100)
        speechLogs.append(OfflineSpeechLogEntry(
            elapsedSec: elapsed,
            uptime: (t * 100).rounded() / 100,
            kind: kind,
            displayText: displayText,
            spokenText: spokenText,
            interrupt: interrupt,
            haptic: haptic
        ))
        if speechLogs.count > 500 { speechLogs.removeFirst() }
    }

    private func recordFrameAnalysis(pose: FramePose, ocrLines: [SignLine], parsedSigns: WayfindingSigns?, vlm: OfflineVLMLogEntry?) {
        guard let coord = coordinator else { return }
        let elapsed = max(0, ((pose.time - startedUptime) * 100).rounded() / 100)
        let ocrEntries: [OfflineOCRLineEntry] = ocrLines
            .filter { $0.confidence >= 0.28 && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .prefix(28)
            .map { line in
                let b = line.bounds
                return OfflineOCRLineEntry(
                    text: line.text,
                    confidence: (Double(line.confidence) * 100).rounded() / 100,
                    box: [
                        (Double(b.minX) * 100).rounded() / 100,
                        (Double(b.minY) * 100).rounded() / 100,
                        (Double(b.width) * 100).rounded() / 100,
                        (Double(b.height) * 100).rounded() / 100
                    ]
                )
            }
        let parsedEntry: OfflineParsedSignsEntry? = parsedSigns.map { s in
            let targetDesc: String? = switch s.target {
            case .plate: "plate"
            case .mention: "mention"
            case .ambiguous: "ambiguous"
            case .listed(let site): "listed(arrow=\(site.arrow?.rawValue ?? "none"),floor=\(site.level ?? "-"))"
            case nil: nil
            }
            return OfflineParsedSignsEntry(
                target: targetDesc,
                nearbyRoom: s.nearbyRoom,
                ranges: s.roomRanges.map { "\($0.text)\($0.arrow.map { " \($0.rawValue)" } ?? "")\($0.containsTarget ? "*" : "")" },
                floor: s.currentLevel ?? s.overviewLevel,
                signboard: s.signboard,
                isFloorMap: s.isFloorMap,
                transfer: s.transfer,
                transferArrow: s.transferArrow?.rawValue,
                oppositeFacility: s.oppositeFacility?.rawValue
            )
        }
        let poseEntry = OfflinePoseLogEntry(
            x: (pose.position.x * 100).rounded() / 100,
            y: (pose.position.y * 100).rounded() / 100,
            z: (pose.position.z * 100).rounded() / 100,
            headingDeg: Int(pose.heading.rounded()),
            pitchDownDeg: Int(pose.pitchDown.rounded()),
            yawRateDegPerSec: Int(coord.yawRateDegPerSec.rounded()),
            steady: coord.isSteadyForVision
        )
        let uiEntry = OfflineUISnapshotEntry(
            stageTitle: stageTitle,
            guidance: guidance,
            turnProgressText: turnProgressText,
            sceneSummary: sceneSummary,
            ocrExcerpt: ocrExcerpt,
            floorSummary: floorSummary,
            rangeSummary: rangeSummary,
            trailSummary: trailSummary,
            crossFloorSummary: crossFloorSummary
        )
        frameLogs.append(OfflineFrameAnalysisLogEntry(
            elapsedSec: elapsed,
            uptime: (pose.time * 100).rounded() / 100,
            pose: poseEntry,
            ocr: ocrEntries,
            parsedSigns: parsedEntry,
            vlm: vlm,
            reasoning: coord.reasoningSnapshot(),
            ui: uiEntry
        ))
        if frameLogs.count > 600 { frameLogs.removeFirst() }
        if now - lastAutoFlushAt >= 10.0 {
            lastAutoFlushAt = now
            persistWalkLog()
        }
    }

    func persistWalkLog() {
        guard let log = makeWalkLogSnapshot() else { return }
        writeWalkLog(log)
    }

    // MARK: - Temporary Competition Demo Mode (delete before final SSC submission)

    private func handleDemoPose(_ pose: FramePose) {
        guard active, !paused, capture == .ready, var demo = demoController else { return }
        lastPoseAt = now
        if demo.isArrived {
            updateDemoAutopilot(with: demo, pose: pose)
            return
        }
        let prevStage = demo.stage
        let cue = demo.ingestPose(pose)
        demoController = demo
        updateDemoAutopilot(with: demo, pose: pose)

        if let lp = demo.liveTurnProgress(at: pose) {
            let bucket = lp.reached ? lp.target : (lp.progress / 4) * 4
            if bucket != lastTurnProgressShown || prevStage != demo.stage {
                lastTurnProgressShown = bucket
                let dirWord = lp.direction == .around ? "掉头" : (lp.direction == .left ? "向左转" : "向右转")
                turnProgressText = lp.reached
                    ? "已转向到位（约 \(lp.progress)°）· 请停住站稳"
                    : "正在\(dirWord) · 已转约 \(lp.progress)° / 目标约 \(lp.target)°"
            }
        } else if !turnProgressText.isEmpty {
            turnProgressText = ""
            lastTurnProgressShown = -1
        }

        if let cue {
            presentDemoCue(cue)
        }
        if demo.isArrived && !demoArrived {
            demoArrived = true
            persistWalkLog()
        }
        if prevStage != demo.stage || cue != nil || demo.isArrived {
            syncDemoPublishedState()
        }
    }

    private func handleDemoNear(_ field: NearField) {
        guard canGuide, var demo = demoController else { return }
        let prevStage = demo.stage
        let cue = demo.ingestNear(field)
        demoController = demo
        updateDemoAutopilot(with: demo, pose: field.pose)
        if let cue {
            presentDemoCue(cue)
        }
        if demo.isArrived && !demoArrived {
            demoArrived = true
            persistWalkLog()
        }
        if prevStage != demo.stage || cue != nil {
            syncDemoPublishedState()
        }
    }

    private func handleDemoKey(_ key: KeyObservation) {
        guard canGuide, var demo = demoController else { return }
        guard let current = camera.latestPose(), current.id.sameWorld(key.pose.id) else { return }

        let tFrame = now
        totalVisionFramesParsed += 1
        visionFrameTimestamps.append(tFrame)
        visionFrameTimestamps.removeAll { tFrame - $0 > 5.0 }
        if visionFrameTimestamps.count >= 2, let first = visionFrameTimestamps.first, tFrame - first >= 0.8 {
            frameAnalysisHz = Double(visionFrameTimestamps.count - 1) / (tFrame - first)
        } else {
            frameAnalysisHz = max(frameAnalysisHz, 1.0)
        }

        let lines = key.signs?.lines ?? []
        let displayTokens = lines
            .filter { $0.confidence >= 0.35 && !SignParser.isNoiseOrPosterLine($0.text) }
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !displayTokens.isEmpty {
            ocrExcerpt = displayTokens.prefix(4).joined(separator: " · ")
        }

        let prevStage = demo.stage
        let cue = demo.ingestOCR(lines, pose: current)
        demoController = demo
        if let cue {
            presentDemoCue(cue)
        }
        if prevStage != demo.stage || cue != nil {
            syncDemoPublishedState()
        }
        recordFrameAnalysis(pose: current, ocrLines: lines, parsedSigns: nil, vlm: nil)

        // Lightweight ~12ms Neural-Engine pedestrian avoidance while walking corridors
        if let jpeg = key.jpeg, pedCheckTask == nil, now - lastPedCheckAt >= 0.45, demo.isWalkingStage() {
            lastPedCheckAt = now
            let token = sessionToken
            pedCheckTask = Task { [weak self] in
                let hit = await Task.detached(priority: .userInitiated) {
                    FieldNavigation.fastPedestrianSighting(jpeg)
                }.value
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.pedCheckTask = nil
                    guard !Task.isCancelled, self.sessionToken == token, self.canGuide,
                          let hit, let latestPose = self.camera.latestPose(),
                          var latestDemo = self.demoController else { return }
                    if let pedCue = latestDemo.ingestHumanSighting(midX: hit.midX, height: hit.height, pose: latestPose) {
                        self.demoController = latestDemo
                        self.updateDemoAutopilot(with: latestDemo, pose: latestPose)
                        self.presentDemoCue(pedCue)
                        self.syncDemoPublishedState()
                    } else {
                        self.demoController = latestDemo
                        self.updateDemoAutopilot(with: latestDemo, pose: latestPose)
                    }
                }
            }
        }
    }

    private func presentDemoCue(_ cue: OfflineCue) {
        guidance = cue.text
        guidanceKind = cue.kind
        let haptic: NavigationHaptic? = switch cue.haptic {
        case "emergency": .emergency
        case "warning": .warning
        case "arrival": .arrival
        case "start": .start
        case "guidance": .guidance
        default: nil
        }
        recordSpeech(kind: cue.kind.rawValue, displayText: cue.text, spokenText: cue.speech, interrupt: cue.interrupt, haptic: haptic.map { "\($0)" })
        feedback.deliver(cue.speech, sound: sound, haptic: haptic, interrupt: cue.interrupt)
    }

    private func updateDemoAutopilot(with demo: DemoPresetController, pose: FramePose?) {
        let p = pose ?? camera.latestPose()
        autopilot.pose = p
        autopilot.leftWallMeters = demo.latestLeftWallMeters
        autopilot.rightWallMeters = demo.latestRightWallMeters
        if let p {
            autopilot.targetHeading = demo.guidanceHeading(at: p)
            let plan = demo.reasonedRoutePlan(at: p)
            if let prevY = autopilot.smoothedFloorY, abs(plan.floorY - prevY) < 0.65 {
                autopilot.smoothedFloorY = prevY * 0.88 + plan.floorY * 0.12
            } else {
                autopilot.smoothedFloorY = plan.floorY
            }
            autopilot.plan = plan
            if demo.isArrived {
                autopilot.mode = .arrived
            } else if demo.hasActivePedestrianStop(at: p) {
                autopilot.mode = .hazardStop
            } else if let dir = demo.pendingTurnDirection {
                autopilot.mode = .turning(dir, reached: demo.isTurnReached)
            } else if demo.isSweeping {
                autopilot.mode = .sweeping(progress: demo.sweepFraction)
            } else if demo.isWalkingStage() {
                autopilot.mode = .walkingCorridor
            } else {
                autopilot.mode = .standby
            }
        } else {
            autopilot.plan = nil
            autopilot.mode = .standby
        }
    }

    private func syncDemoPublishedState() {
        guard let demo = demoController else { return }
        updateDemoAutopilot(with: demo, pose: camera.latestPose())
        if honestStopped { honestStopped = false }
        if canConfirmAction != nil { canConfirmAction = nil }
        if pendingTurnDirection != demo.pendingTurnDirection { pendingTurnDirection = demo.pendingTurnDirection }
        if isSweeping != demo.isSweeping { isSweeping = demo.isSweeping }
        if doorApproachStage != demo.doorApproachStage { doorApproachStage = demo.doorApproachStage }
        if floorSummary != demo.floorSummary { floorSummary = demo.floorSummary }
        if crossFloorSummary != demo.crossFloorSummary { crossFloorSummary = demo.crossFloorSummary }
        if trailSummary != demo.trailSummary { trailSummary = demo.trailSummary }
        if sceneSummary != demo.sceneSummary { sceneSummary = demo.sceneSummary }
        let nextReasonTag = autopilot.plan?.reasoningTag ?? ""
        if reasoningTag != nextReasonTag { reasoningTag = nextReasonTag }
        let nextTitle = paused ? "已暂停" : demo.stageTitle
        if stageTitle != nextTitle { stageTitle = nextTitle }
    }

    private func makeWalkLogSnapshot() -> OfflineWalkLog? {
        guard let coord = coordinator else { return nil }
        let sorted = sceneLatencies.sorted()
        let median = sorted.isEmpty ? nil : sorted[sorted.count / 2]
        let activeFile = sessionRecordingFiles.last ?? screenRecorder.activeFilename
        let elapsed = startedDate.map { max(1.0, Date().timeIntervalSince($0)) } ?? 1.0
        let avgVisionFPS = totalVisionFramesParsed > 0 ? ((Double(totalVisionFramesParsed) / elapsed) * 10).rounded() / 10 : nil
        return OfflineWalkLog(
            started: startedDate ?? Date(),
            systemVersion: UIDevice.current.systemVersion,
            modelAvailability: String(describing: SystemLanguageModel.default.availability),
            destination: coord.destinationText,
            inferredBuildingPrefix: coord.inferredBuildingPrefix,
            effectiveTargetRoom: coord.effectiveTargetRoomCode,
            confirmedFloor: coord.confirmedFloor,
            networkAtStart: startNetwork,
            networkAtFinish: networkStatus,
            finishedAt: Date(),
            arrived: isArrived,
            visionFramesParsed: totalVisionFramesParsed,
            visionFramesPerSecond: avgVisionFPS,
            sceneChecks: sceneLatencies.count,
            sceneErrors: sceneErrors,
            medianSceneSeconds: median,
            recordingFile: activeFile,
            recordingLatestFile: sessionRecordingFiles.isEmpty && activeFile == nil ? nil : "offline-camera-latest.mp4",
            recordingFiles: sessionRecordingFiles.isEmpty ? nil : sessionRecordingFiles,
            recordingFrames: sessionRecordingFrames > 0 ? sessionRecordingFrames : nil,
            recordingDurationSeconds: sessionRecordingDuration > 0 ? (sessionRecordingDuration * 10).rounded() / 10 : nil,
            speeches: speechLogs,
            frames: frameLogs,
            events: coord.events
        )
    }

    private func writeWalkLog(_ log: OfflineWalkLog) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let latestURL = URL.documentsDirectory.appending(path: "offline-walk-log.json")
        if let data = try? encoder.encode(log) {
            try? data.write(to: latestURL, options: .atomic)
            walkLogURL = latestURL
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let archiveURL = URL.documentsDirectory.appending(path: "offline-walk-log-\(formatter.string(from: log.started)).json")
            try? data.write(to: archiveURL, options: .atomic)
            Self.pruneOldWalkLogs(keepingLatest: 5)
        }
    }

    private static func pruneOldWalkLogs(keepingLatest limit: Int) {
        let fm = FileManager.default
        let dir = URL.documentsDirectory
        guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return }
        let archived = urls.filter { url in
            let name = url.lastPathComponent
            return name.hasPrefix("offline-walk-log-20") && name.hasSuffix(".json")
        }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        for stale in archived.dropFirst(limit) {
            try? fm.removeItem(at: stale)
        }
    }
}
