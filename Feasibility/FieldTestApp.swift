import CoreImage
import FoundationModels
import Network
import SwiftUI
import UIKit
import Vision

@main
struct FieldTestApp: App {
    @StateObject private var session = OfflineNavigationSession()
    @StateObject private var benchmark = FieldRun()
    @Environment(\.scenePhase) private var phase
    @State private var showBenchmark = ProcessInfo.processInfo.arguments.contains("--field-check")
    @State private var automaticStarted = false

    var body: some Scene {
        WindowGroup {
            OfflineNavigationView(session: session)
                .onChange(of: phase) { _, state in
                    if state == .background { session.background() }
                    if state == .active { session.foreground() }
                }
                .sheet(isPresented: $showBenchmark) {
                    FieldBenchmarkView(run: benchmark, dismiss: { showBenchmark = false })
                }
                .task {
                    guard !automaticStarted, ProcessInfo.processInfo.arguments.contains("--field-check") else { return }
                    automaticStarted = true
                    showBenchmark = true
                    await benchmark.stored()
                }
        }
    }
}

private struct FieldInput: Decodable {
    let file: String
    let kind: String
    let targetRoom: String?
}

private struct SignAuditResult: Encodable {
    let target: String?
    let nearbyRoom: String?
    let currentLevel: String?
    let overviewLevel: String?
    let isFloorMap: Bool
    let restricted: Bool
    let signboard: Bool
    let rangeEvidence: String?
    let roomRanges: [String]
    let lines: [String]
}

private struct FieldObservation: Encodable {
    let file: String
    let operation: String
    let seconds: Double
    var scene: SceneObservation?
    var wayfinding: WayfindingSceneAnalysis?
    var fastScene: FastSceneScan?
    var targetSign: TargetSignReadout?
    var fact: OfflineSceneFact?
    var targetSignFact: OfflineTargetSignFact?
    var signAudit: SignAuditResult?
    var caption: String?
    var rows: [RowRecord]?
    var error: String?
}

private struct RunReport: Encodable {
    let started: Date
    let system: String
    let modelAvailability: String
    let networkAtStart: String
    var networkAtFinish: String?
    var finished = false
    var observations: [FieldObservation] = []
    var error: String?
}

@MainActor
final class FieldRun: ObservableObject {
    @Published var status = "就绪"
    @Published var lines: [String] = []
    @Published var running = false
    @Published var network = "Unknown"
    private let monitor = NWPathMonitor()
    private var documents: URL { URL.documentsDirectory }

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let description = path.status == .satisfied ? "Network path available" :
                (path.status == .unsatisfied ? "No network path" : "Connection may be established")
            Task { @MainActor in self?.network = description }
        }
        monitor.start(queue: DispatchQueue(label: "FieldTest.NetworkStatus"))
    }

    deinit { monitor.cancel() }

    func stored() async {
        await run { report in
            let directory = documents.appending(path: "FieldInputs", directoryHint: .isDirectory)
            let manifest = directory.appending(path: "cases.json")
            let inputs = try JSONDecoder().decode([FieldInput].self, from: Data(contentsOf: manifest))
            for item in inputs {
                guard !item.file.isEmpty, item.file == (item.file as NSString).lastPathComponent,
                      ["scene", "rows", "wayfinding", "wayfinding_and_signs", "fast_and_target_sign"].contains(item.kind) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                let file = directory.appending(path: item.file)
                let wayfindingImage = try OfflineSceneProbe.thumbnail(file, maxPixelSize: item.kind == "fast_and_target_sign" ? 368 : 896)
                let ocrImage = (item.kind == "rows" || item.kind == "wayfinding_and_signs" || item.kind == "fast_and_target_sign")
                    ? try OfflineSceneProbe.thumbnail(file, maxPixelSize: 1280)
                    : wayfindingImage
                let signVLMImage = item.kind == "fast_and_target_sign"
                    ? try OfflineSceneProbe.thumbnail(file, maxPixelSize: 768)
                    : ocrImage
                await measure(item.file, kind: item.kind, targetRoom: item.targetRoom ?? "BSG33",
                              wayfindingImage: wayfindingImage, ocrImage: ocrImage, signVLMImage: signVLMImage, report: &report)
                try save(report)
            }
        }
    }

    func captured(_ photo: UIImage) async {
        let extent = photo.size
        guard extent.width > 0, extent.height > 0 else { status = "相机未返回有效图片。"; return }
        let ratio = min(1, 1024 / max(extent.width, extent.height))
        let size = CGSize(width: extent.width * ratio, height: extent.height * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let upright = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            photo.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let image = upright.cgImage else { status = "照片解码失败。"; return }
        await run { report in
            await measure("camera", kind: "wayfinding_and_signs", targetRoom: "BSG33",
                          wayfindingImage: image, ocrImage: image, report: &report)
            try save(report)
        }
    }

    func hasStoredInputs() -> Bool {
        FileManager.default.fileExists(atPath: documents.appending(path: "FieldInputs/cases.json").path)
    }

    private func run(_ body: (inout RunReport) async throws -> Void) async {
        guard !running else { return }
        running = true
        let previousIdleSetting = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        defer {
            running = false
            UIApplication.shared.isIdleTimerDisabled = previousIdleSetting
        }
        let model = SystemLanguageModel.default
        var report = RunReport(started: Date(), system: UIDevice.current.systemVersion,
                               modelAvailability: String(describing: model.availability), networkAtStart: network)
        lines = ["On-device model: \(report.modelAvailability)"]
        do {
            try save(report)
            try await body(&report)
        } catch {
            report.error = error.localizedDescription
        }
        report.finished = true
        report.networkAtFinish = network
        do {
            try save(report)
            let failed = report.observations.filter { $0.error != nil }.count
            status = report.error ?? "Finished · \(report.observations.count) checks · \(failed) unavailable or failed"
        } catch { status = "Could not save measurements: \(error.localizedDescription)" }
    }

    private func measure(_ file: String, kind: String, targetRoom: String, wayfindingImage: CGImage, ocrImage: CGImage, signVLMImage: CGImage? = nil, report: inout RunReport) async {
        let model = SystemLanguageModel.default
        let operations: [String]
        switch kind {
        case "rows": operations = ["geometry", "row transcription"]
        case "wayfinding": operations = ["wayfinding"]
        case "wayfinding_and_signs": operations = ["wayfinding", "signs"]
        case "fast_and_target_sign": operations = ["signs", "fastScene", "targetSign"]
        default: operations = ["scene", "caption"]
        }
        var cachedOCR: [SignLine] = []
        for operation in operations {
            status = "\(file) · \(operation)"
            let start = ProcessInfo.processInfo.systemUptime
            var scene: SceneObservation?, wayfinding: WayfindingSceneAnalysis?, fastScene: FastSceneScan?, targetSign: TargetSignReadout?
            var fact: OfflineSceneFact?, targetSignFact: OfflineTargetSignFact?
            var signAudit: SignAuditResult?, caption: String?, rows: [RowRecord]?, failure: String?
            do {
                if operation == "geometry" {
                    rows = try await OfflineSignRowProbe.inspect(ocrImage, model: nil)
                } else if operation == "signs" {
                    let target = Destination(wayfinding: targetRoom) ?? .room("BSG33")
                    let vision = SignVision(rangeArrow: FieldNavigation.rangeArrow, boardArrowAugmenter: FieldNavigation.attachCircularBadgeArrows, offlineMode: true)
                    let ci = CIImage(cgImage: ocrImage)
                    let frame = try vision.wayfinding(VNImageRequestHandler(cgImage: ocrImage), target: target, image: ci)
                    cachedOCR = frame.lines
                    let parsed = WayfindingParser.read(frame, for: target)
                    signAudit = SignAuditResult(
                        target: parsed.target.map { String(describing: $0) },
                        nearbyRoom: parsed.nearbyRoom,
                        currentLevel: parsed.currentLevel,
                        overviewLevel: parsed.overviewLevel,
                        isFloorMap: parsed.isFloorMap,
                        restricted: parsed.restricted,
                        signboard: parsed.signboard,
                        rangeEvidence: parsed.rangeEvidence,
                        roomRanges: parsed.roomRanges.map { $0.text + ($0.arrow.map { " \($0.rawValue)" } ?? "") + ($0.containsTarget ? "*" : "") },
                        lines: frame.lines.map { "\($0.text)[\(String(format: "%.2f", $0.confidence))]" }
                    )
                } else if !model.isAvailable {
                    failure = String(describing: model.availability)
                } else if operation == "fastScene" {
                    let scan = try await OfflineSceneProbe.analyzeFastScene(wayfindingImage, model: model)
                    fastScene = scan
                    fact = FieldNavigation.toFastFact(scan)
                } else if operation == "targetSign" {
                    let target = Destination(wayfinding: targetRoom) ?? .room("BSG33")
                    let ocrText = cachedOCR
                        .filter { $0.confidence >= 0.30 && !SignParser.isNoiseOrPosterLine($0.text) }
                        .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { $0.count >= 2 }
                        .prefix(8)
                        .joined(separator: " | ")
                    let readout = try await OfflineSceneProbe.readTargetSign(signVLMImage ?? ocrImage, targetPrompt: FieldNavigation.describeTargetForVLM(target), ocrContext: ocrText, model: model)
                    targetSign = readout
                    targetSignFact = FieldNavigation.toTargetSignFact(readout, for: target)
                } else if operation == "wayfinding" {
                    let analysis = try await OfflineSceneProbe.analyzeWayfinding(wayfindingImage, model: model)
                    wayfinding = analysis
                    fact = FieldNavigation.toFact(analysis)
                } else if operation == "scene" {
                    scene = try await OfflineSceneProbe.inspect(wayfindingImage, model: model)
                } else if operation == "caption" {
                    caption = try await OfflineSceneProbe.describe(wayfindingImage, model: model)
                } else {
                    rows = try await OfflineSignRowProbe.inspect(ocrImage, model: model)
                }
            } catch { failure = String(describing: error) }
            let seconds = ProcessInfo.processInfo.systemUptime - start
            let record = FieldObservation(file: file, operation: operation, seconds: seconds,
                                          scene: scene, wayfinding: wayfinding, fastScene: fastScene, targetSign: targetSign,
                                          fact: fact, targetSignFact: targetSignFact, signAudit: signAudit,
                                          caption: caption, rows: rows, error: failure)
            report.observations.append(record)
            let detail: String
            if let failure { detail = failure }
            else if let fs = fastScene {
                detail = "path=\(fs.path.rawValue) door=\(fs.door.rawValue) hazard=\(fs.hazard.rawValue) sign=\(fs.sign.rawValue)"
            } else if let ts = targetSign {
                let st = targetSignFact?.status.rawValue ?? ts.found.rawValue
                detail = "target=\(targetRoom) sign=\(ts.signType.rawValue) found=\(ts.found.rawValue) status=\(st) arrow=\(ts.targetArrow.rawValue) pos=\(ts.position.rawValue)"
            } else if let wf = wayfinding {
                let items = wf.details.map { "\($0.location):\($0.subject)" }.joined(separator: "; ")
                detail = "env=\(wf.environment.rawValue) door=\(wf.doorState.rawValue)@\(wf.doorRegion.rawValue) aisle=\(wf.passableAisle.rawValue) layout=\(wf.corridorLayout.rawValue) obs=\(wf.obstacle.rawValue) steps=\(wf.steps.rawValue) icon=\(wf.signIcon.rawValue)(\(wf.signArrow.rawValue)) · \(items)"
            } else if let sa = signAudit {
                detail = "target=\(sa.target ?? "-") nearby=\(sa.nearbyRoom ?? "-") floor=\(sa.currentLevel ?? "-") restr=\(sa.restricted) board=\(sa.signboard)"
            } else if let caption { detail = caption.isEmpty ? "No visible detail" : caption }
            else if let scene {
                detail = scene.details.map { "\($0.location) · \($0.subject)" }.joined(separator: "\n")
            } else {
                let facts = (rows ?? []).map { row in
                    [row.visionText, row.geometricArrow?.rawValue, row.corroboratedRange, row.transcription?.restriction]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                }
                detail = facts.isEmpty ? "No candidate rows" : facts.joined(separator: "\n")
            }
            lines.append("\(file) · \(operation) · \(String(format: "%.2f", seconds)) s\n\(detail)")
        }
    }

    private func save(_ report: RunReport) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(report).write(to: documents.appending(path: "field-results.json"), options: .atomic)
    }
}

private struct FieldBenchmarkView: View {
    @ObservedObject var run: FieldRun
    let dismiss: () -> Void
    @State private var camera = false

    var body: some View {
        NavigationStack {
            List {
                Section("实拍核验工具") {
                    Button("拍照测试离线识图与读牌") { camera = true }
                        .disabled(run.running || !UIImagePickerController.isSourceTypeAvailable(.camera))
                    if run.hasStoredInputs() {
                        Button("运行预置实拍批次核验") { Task { await run.stored() } }.disabled(run.running)
                    }
                }
                Section("状态与输出") {
                    Text(run.status)
                    Text(run.network)
                    ForEach(Array(run.lines.enumerated()), id: \.offset) { Text($0.element).font(.footnote) }
                }
            }
            .navigationTitle("离线实拍核验")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", action: dismiss)
                }
            }
            .sheet(isPresented: $camera) {
                CameraCapture { photo in
                    camera = false
                    if let photo { Task { await run.captured(photo) } }
                }
            }
        }
    }
}

private struct CameraCapture: UIViewControllerRepresentable {
    let complete: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(complete: complete) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let complete: (UIImage?) -> Void
        init(complete: @escaping (UIImage?) -> Void) { self.complete = complete }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { complete(nil) }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            complete(info[.originalImage] as? UIImage)
        }
    }
}
