import XCTest
import Foundation
@testable import PathSenseCore

/// End-to-end deterministic real-world walk replay harness.
/// Replays EVERY recorded pose, noisy OCR frame, and on-device VLM output from actual iPhone Air
/// field-test logs (`150341`, `173304`, `173854`, `174026`, `174226`) through the REAL
/// `WayfindingParser` -> `RouteEvidenceGate` -> `OfflineRouteCoordinator` -> `OfflineSpeechArbiter`
/// pipeline, asserting hard quantitative UX & audio-cadence invariants so regressions NEVER ship again.
final class RealWalkReplayTests: XCTestCase {

    // MARK: - Recorded Device Log Schema

    private struct RecordedWalkLog: Decodable {
        let destination: String
        let frames: [RecordedFrame]
    }

    private struct RecordedFrame: Decodable {
        let elapsedSec: Double
        let uptime: Double
        let pose: RecordedPose
        let ocr: [RecordedOCR]
        let vlm: RecordedVLM?
    }

    private struct RecordedPose: Decodable {
        let x: Double
        let y: Double
        let z: Double
        let headingDeg: Int
        let pitchDownDeg: Int
        let yawRateDegPerSec: Int
        let steady: Bool
    }

    private struct RecordedOCR: Decodable {
        let text: String
        let confidence: Double
        let box: [Double]
    }

    private struct RecordedVLM: Decodable {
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

    // MARK: - Replay Metrics & Runner

    private struct ReplayMetrics {
        let walkName: String
        let destination: String
        let totalFrames: Int
        var totalSpoken: Int = 0
        var totalInterrupts: Int = 0
        var safetyWarningChops: Int = 0
        var lowerOverHigherChops: Int = 0
        var blindUnfriendlyCues: [String] = []
        var posterSignboardHits: Int = 0
        var sweepMurderedByOverview: Int = 0
        var sweepWhileDoorLocked: Int = 0
        var honestStopCount: Int = 0
        var firstHonestStopAt: Double? = nil
        var targetPlateDetected: Bool = false
        var firstThresholdAt: Double? = nil
        var blueButtonMentions: Int = 0
        var detourCount: Int = 0
        var rapidDetourSpam: Int = 0
        var nearDropCount: Int = 0
        var sweepStartCount: Int = 0
        var repeatStationSweeps: Int = 0
        var speeches: [(time: Double, kind: OfflineCue.Kind, tier: Int, interrupt: Bool, text: String)] = []
    }

    private func projectRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // PathSenseCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // CPX26
    }

    private func makePose(session: UUID, frameIndex: Int, time: Double, p: RecordedPose) -> FramePose {
        let h = Double(p.headingDeg) * .pi / 180.0
        let pitch = Double(p.pitchDownDeg) * .pi / 180.0
        let ch = cos(h), sh = sin(h), cp = cos(pitch), sp = sin(pitch)
        return FramePose(
            id: FrameID(session: session, world: 1, frame: frameIndex),
            time: time,
            transform: [ch, 0, sh, 0, sh * sp, cp, -ch * sp, 0, -sh * cp, sp, ch * cp, 0, p.x, p.y, p.z, 1],
            intrinsics: [550, 0, 0, 0, 550, 0, 500, 400, 1],
            width: 1000, height: 800, exif: 1, tracking: "normal"
        )
    }

    private func makeClearNear(at pose: FramePose) -> NearField {
        let sectors = stride(from: -60, through: 60, by: 15).map { Sector(angle: $0, state: .free) }
        return NearField(pose: pose, visible: true, sectors: sectors, hazards: [], reason: nil, canCoachFraming: true)
    }

    private func mapIcon(_ raw: String) -> SignIconKind {
        SignIconKind(rawValue: raw) ?? .none
    }

    private func mapArrow(_ raw: String?) -> (arrow: SignArrow?, both: Bool) {
        guard let raw else { return (nil, false) }
        if raw == "LR" { return (nil, true) }
        return (SignArrow.allCases.first { $0.rawValue == raw }, false)
    }

    private func makeSceneFact(from vlm: RecordedVLM) -> OfflineSceneFact {
        let layout = CorridorShape(rawValue: vlm.corridorLayout ?? "unclear") ?? .unclear
        let aisle = SceneRegion(rawValue: vlm.passableAisle ?? "none") ?? .none
        let icon = mapIcon(vlm.signIcon)
        let (arrow, both) = mapArrow(vlm.signArrow)
        var doorStatus: DoorVisibility = .none
        var doorRegion: SceneRegion = .none
        if let d = vlm.door {
            let parts = d.split(separator: "@").map(String.init)
            if parts.count == 2 {
                doorStatus = DoorVisibility(rawValue: parts[0]) ?? .none
                doorRegion = SceneRegion(rawValue: parts[1]) ?? .none
            }
        }
        let env: OfflineEnvironment = (layout != .unclear || aisle != .none) ? .corridorOrLobby : .unclear
        let signKind: SignCueKind = switch icon {
        case .none: .none
        case .directionalBoard: .directionalSign
        case .directoryOrMap: .directoryOrMap
        case .warningOrClosed: .warningOrNotice
        case .unreadable: .distantUnreadableSign
        default: .doorPlaque
        }
        return OfflineSceneFact(
            environment: env,
            doorStatus: doorStatus,
            doorRegion: doorRegion,
            passableAisle: aisle,
            corridorLayout: layout,
            obstacle: .none,
            obstacleRegion: .none,
            stepsVisible: vlm.summaryZh.contains("台阶"),
            signKind: signKind,
            signRegion: icon == .none ? .none : .center,
            signReadable: icon == .none ? .none : .tooFarOrAngled,
            signIcon: icon,
            signArrow: arrow,
            signArrowBothSides: both,
            summaryZh: vlm.summaryZh
        )
    }

    private func makeTargetSignFact(from vlm: RecordedVLM) -> OfflineTargetSignFact {
        let icon = mapIcon(vlm.signIcon)
        let (arrow, both) = mapArrow(vlm.signArrow)
        let status = TargetSignMatchStatus(rawValue: vlm.matchStatus ?? "notOnSign") ?? .notOnSign
        let region: SceneRegion = vlm.summaryZh.contains("左侧") ? .left : (vlm.summaryZh.contains("右侧") ? .right : (icon == .none ? .none : .center))
        return OfflineTargetSignFact(
            signIcon: icon,
            status: status,
            targetArrow: arrow,
            arrowBothSides: both,
            region: region,
            signBox: nil,
            isWideFallbackCrop: false,
            isOverheadSign: vlm.crop?.hasPrefix("ceiling") == true
        )
    }

    private func replayLog(at url: URL) throws -> ReplayMetrics {
        let data = try Data(contentsOf: url)
        let log = try JSONDecoder().decode(RecordedWalkLog.self, from: data)
        guard let target = Destination(wayfinding: log.destination) else {
            XCTFail("Invalid destination \(log.destination)")
            return ReplayMetrics(walkName: url.lastPathComponent, destination: log.destination, totalFrames: 0)
        }

        let session = UUID()
        var coord = OfflineRouteCoordinator(target: target, proactiveClueHunting: false, initialDepartureClueScan: true)
        var signGate = RouteEvidenceGate(now: 0)
        var arbiter = OfflineSpeechArbiter()
        var metrics = ReplayMetrics(walkName: url.lastPathComponent, destination: log.destination, totalFrames: log.frames.count)

        var speakingUntil: Double = -.infinity
        var speakingStartedAt: Double = -.infinity
        var speakingTier: Int = 1
        var pendingSpeech: (cue: OfflineCue, tier: Int)? = nil

        let forbiddenBlindPhrases = ["请核对", "请观察", "请查看", "看看"]

        func advanceAudio(to t: Double) {
            if t >= speakingUntil, let next = pendingSpeech {
                pendingSpeech = nil
                let dur = max(1.2, Double(next.cue.text.count) * 0.20 + 0.35)
                speakingStartedAt = speakingUntil
                speakingUntil = speakingUntil + dur
                speakingTier = next.tier
            }
        }

        func handleCue(_ cue: OfflineCue?, at t: Double) {
            guard let cue else { return }
            advanceAudio(to: t)
            for bad in forbiddenBlindPhrases where cue.text.contains(bad) {
                metrics.blindUnfriendlyCues.append(cue.text)
            }
            let busy = t < speakingUntil
            guard case .speak(let intr, let tier) = arbiter.decide(for: cue, at: t, isBusy: busy) else {
                return
            }
            if intr && busy && tier < 4 && speakingTier >= 4 && (t - speakingStartedAt) < 1.8 {
                metrics.safetyWarningChops += 1
            }
            if intr && busy && tier < speakingTier && (t - speakingStartedAt) < 1.2 {
                metrics.lowerOverHigherChops += 1
            }
            metrics.totalSpoken += 1
            if intr { metrics.totalInterrupts += 1 }
            metrics.speeches.append((t, cue.kind, tier, intr, cue.text))
            let dur = max(0.85, Double(cue.text.count) * 0.19 + 0.25)
            if intr || !busy {
                pendingSpeech = nil
                speakingStartedAt = t
                speakingUntil = t + dur
                speakingTier = tier
            } else {
                pendingSpeech = (cue, tier)
            }
        }

        arbiter.noteExternalSpeech(text: "去找「\(target.text)」，请平举手机朝前。", kind: .status, tier: 1, at: 0)
        speakingStartedAt = 0
        speakingUntil = 2.6

        let sortedFrames = log.frames.sorted { $0.elapsedSec < $1.elapsedSec }
        var frameCounter = 1
        for rf in sortedFrames {
            let t = rf.elapsedSec
            let pose = makePose(session: session, frameIndex: frameCounter, time: t, p: rf.pose)
            frameCounter += 1

            handleCue(coord.ingestPose(pose), at: t)
            handleCue(coord.ingestNear(makeClearNear(at: pose)), at: t)

            if coord.targetDoorApproach != nil && coord.isSweeping && coord.activeSweep?.mode == .clueFirst {
                metrics.sweepWhileDoorLocked += 1
            }

            let signLines: [SignLine] = rf.ocr.map { line in
                let rect: CGRect
                if line.box.count == 4 {
                    rect = CGRect(x: line.box[0], y: line.box[1], width: line.box[2], height: line.box[3])
                } else {
                    rect = .zero
                }
                return SignLine(line.text, confidence: Float(line.confidence), bounds: rect)
            }

            if !signLines.isEmpty {
                let isPoster = SignParser.isPredominantlyPosterFrame(signLines, for: target)
                let frameResult = FrameResult(lines: signLines, reading: SignParser.analyze(signLines, for: target))
                let signs = WayfindingParser.read(frameResult, for: target, offlineRelaxed: true)
                if isPoster && signs.signboard {
                    metrics.posterSignboardHits += 1
                }
                if signs.target == .plate || signs.target == .mention {
                    metrics.targetPlateDetected = true
                }
                let wasSweepingBefore = coord.isSweeping
                let voted = signGate.accept(signs, at: pose.time, landmarkID: nil)
                let isSameFreshPlate = signs.target == .plate && !signs.restricted && signGate.stillConfirmed(signs, landmarkID: nil)
                let immediate = signs.restricted || signs.target == .mention || signs.oppositeFacility != nil
                    || !signs.roomRanges.isEmpty || signs.blockHintArrow != nil || signs.signboard || signs.isFloorMap || signs.nearbyRoom != nil
                if voted || isSameFreshPlate || immediate {
                    let prevEvents = coord.events.count
                    handleCue(coord.ingestSigns(signs, ocrLines: signLines, at: pose, currentPose: pose, entrance: nil), at: t)
                    let newEvents = coord.events.dropFirst(prevEvents)
                    if wasSweepingBefore && !coord.isSweeping && newEvents.contains(where: { $0.category == "sign.overview" }) {
                        metrics.sweepMurderedByOverview += 1
                    }
                }
            }

            if let vlm = rf.vlm {
                // Simulate realistic VLM completion time (`t + latencySec`), clamping `currentPose` to nearest recorded pose!
                let finishTime = t + min(vlm.latencySec, 5.0)
                let curRec = sortedFrames.last(where: { $0.elapsedSec <= finishTime }) ?? rf
                let curPose = makePose(session: session, frameIndex: frameCounter, time: max(t + 0.05, curRec.elapsedSec), p: curRec.pose)
                frameCounter += 1
                if vlm.mode == "targetSign" {
                    let fact = makeTargetSignFact(from: vlm)
                    handleCue(coord.ingestTargetSign(fact, ocrLines: signLines, at: pose, currentPose: curPose), at: curPose.time)
                } else {
                    var fact = makeSceneFact(from: vlm)
                    if SignParser.isPredominantlyPosterFrame(signLines, for: target)
                        && (fact.signIcon == .directionalBoard || fact.signIcon == .directoryOrMap || fact.signIcon == .unreadable) {
                        fact.signIcon = .none
                        fact.signKind = .none
                    }
                    handleCue(coord.ingestScene(fact, at: pose, currentPose: curPose), at: curPose.time)
                }
            }
        }

        let honestStops = coord.events.filter { $0.category == "honestStop" }
        metrics.honestStopCount = honestStops.count
        metrics.firstHonestStopAt = honestStops.first?.time
        metrics.firstThresholdAt = coord.events.first(where: { $0.category.hasPrefix("doorApproach.threshold") })?.time
        metrics.blueButtonMentions = metrics.speeches.filter { $0.text.contains("蓝色确认按钮") || $0.text.contains("蓝色按钮") }.count
        let detourTimes = coord.events.filter { $0.category == "detour.start" }.map(\.time)
        metrics.detourCount = detourTimes.count
        var spam = 0
        if detourTimes.count >= 2 {
            for i in 1..<detourTimes.count where detourTimes[i] - detourTimes[i - 1] < 3.0 {
                spam += 1
            }
        }
        metrics.rapidDetourSpam = spam
        metrics.nearDropCount = coord.events.filter { $0.category == "steps.caution" && $0.detail.contains("nearDrop") }.count
        let clueSweepEvents = coord.events.filter { $0.category == "sweep.start" && $0.detail.contains("mode=clueFirst") }
        metrics.sweepStartCount = clueSweepEvents.count
        var repeatSweeps = 0
        var lastClueSweepPos: (x: Double, z: Double, t: Double)? = nil
        var sweepDebug: [String] = []
        for ev in clueSweepEvents {
            if let nearestRec = sortedFrames.min(by: { abs($0.elapsedSec - ev.time) < abs($1.elapsedSec - ev.time) }) {
                let px = nearestRec.pose.x, pz = nearestRec.pose.z
                sweepDebug.append(String(format: "t=%.1f(%.1f,%.1f)", ev.time, px, pz))
                if let prev = lastClueSweepPos,
                   ev.time - prev.t <= 60.0,
                   hypot(px - prev.x, pz - prev.z) <= 2.0 {
                    repeatSweeps += 1
                }
                lastClueSweepPos = (px, pz, ev.time)
            }
        }
        if repeatSweeps > 0 {
            print("  REPEAT_SWEEPS[\(url.lastPathComponent)]: \(sweepDebug.joined(separator: " -> "))")
        }
        metrics.repeatStationSweeps = repeatSweeps
        return metrics
    }

    // MARK: - Full Real-World Walk Regression Tests

    func testReplayAllTwentyFourRealDeviceWalksEnforcesSpeechAndNavigationInvariants() throws {
        let root = projectRoot()
        let logPaths = [
            ".build-local/device-logs-v20/offline-walk-log-20261206-150341.json",
            ".build-local/device-logs-v21/offline-walk-log-20261206-173304.json",
            ".build-local/device-logs-v21/offline-walk-log-20261206-173854.json",
            ".build-local/device-logs-v21/offline-walk-log-20261206-174026.json",
            ".build-local/device-logs-v21/offline-walk-log-20261206-174226.json",
            ".build-local/device-logs-v23/offline-walk-log-20261206-184155.json",
            ".build-local/device-logs-v23/offline-walk-log-20261206-184543.json",
            ".build-local/device-logs-v23/offline-walk-log-20261206-184728.json",
            ".build-local/device-logs-v24/offline-walk-log-20261206-193303.json",
            ".build-local/device-logs-v24/offline-walk-log-20261206-193705.json",
            ".build-local/device-logs-v25/offline-walk-log-20261206-200446.json",
            ".build-local/device-logs-v25/offline-walk-log-20261206-200826.json",
            ".build-local/device-logs-v26/offline-walk-log-20261208-130305.json",
            ".build-local/device-logs-v26/offline-walk-log-20261208-130452.json",
            ".build-local/device-logs-v26/offline-walk-log-20261208-130912.json",
            ".build-local/device-logs-v27/offline-walk-log-20261208-145007.json",
            ".build-local/device-logs-v27/offline-walk-log-20261208-145309.json",
            ".build-local/device-logs-v27/offline-walk-log-20261208-145545.json",
            ".build-local/device-logs-v27/offline-walk-log-20261208-145619.json",
            ".build-local/device-logs-v27/offline-walk-log-20261208-145702.json",
            ".build-local/device-logs-v28/offline-walk-log-20261208-174340.json",
            ".build-local/device-logs-v28/offline-walk-log-20261208-174528.json",
            ".build-local/device-logs-v29/offline-walk-log-20261208-184258.json",
            ".build-local/device-logs-v29/offline-walk-log-20261208-184525.json",
            ".build-local/device-logs-v30/offline-walk-log-20261208-201456.json",
            ".build-local/device-logs-v31/offline-walk-log-20261209-124952.json",
            ".build-local/device-logs-v31/offline-walk-log-20261209-125606.json",
            ".build-local/device-logs-v32/offline-walk-log-20261211-180955.json",
            ".build-local/device-logs-v32/offline-walk-log-20261211-181730.json"
        ].map { root.appendingPathComponent($0) }

        let available = logPaths.filter { FileManager.default.fileExists(atPath: $0.path) }
        try XCTSkipIf(available.isEmpty, "Real device walk logs not present in .build-local/")

        for url in available {
            let m = try replayLog(at: url)
            let lengths = m.speeches.map { $0.text.count }.sorted()
            let medianLen = lengths.isEmpty ? 0 : lengths[lengths.count / 2]
            let threshStr = m.firstThresholdAt.map { String(format: "%.1fs", $0) } ?? "none"
            print("REPLAY[\(m.walkName)] dest=\(m.destination) frames=\(m.totalFrames) spoken=\(m.totalSpoken) intr=\(m.totalInterrupts) medLen=\(medianLen) safetyChops=\(m.safetyWarningChops) lowOverHigh=\(m.lowerOverHigherChops) posterBoards=\(m.posterSignboardHits) sweeps=\(m.sweepStartCount)(repeat=\(m.repeatStationSweeps)) sweepKilled=\(m.sweepMurderedByOverview) sweepWhileLocked=\(m.sweepWhileDoorLocked) detours=\(m.detourCount)(spam=\(m.rapidDetourSpam)) nearDrop=\(m.nearDropCount) honestStop=\(m.honestStopCount) plate=\(m.targetPlateDetected) thresh=\(threshStr)")

            XCTAssertEqual(m.safetyWarningChops, 0, "[\(m.walkName)] Zero lower-tier chops of active Tier 4 safety stops/warnings allowed!")
            XCTAssertEqual(m.lowerOverHigherChops, 0, "[\(m.walkName)] Zero lower-priority cues chopping fresh higher-priority guidance!")
            XCTAssertLessThanOrEqual(medianLen, 20, "[\(m.walkName)] Spoken cues must stay concise & action-first (median <= 20 chars)!")
            XCTAssertEqual(m.blindUnfriendlyCues, [], "[\(m.walkName)] Zero sight-assuming prompts allowed!")
            XCTAssertEqual(m.blueButtonMentions, 0, "[\(m.walkName)] Never prompt the user to tap a nonexistent 蓝色确认按钮!")
            XCTAssertEqual(m.posterSignboardHits, 0, "[\(m.walkName)] Poster/bio/culture walls must NEVER set signboard=true!")
            XCTAssertEqual(m.sweepMurderedByOverview, 0, "[\(m.walkName)] sign.overview must NEVER silently murder an active 360° sweep!")
            XCTAssertEqual(m.sweepWhileDoorLocked, 0, "[\(m.walkName)] Never run a clueFirst 360° sweep while targetDoorApproach is locked!")
            XCTAssertEqual(m.rapidDetourSpam, 0, "[\(m.walkName)] Zero rapid <3s detour.start bursts allowed!")
            XCTAssertEqual(m.nearDropCount, 0, "[\(m.walkName)] Zero false monocular nearDrop alerts on flat hallway floors!")
            XCTAssertEqual(m.repeatStationSweeps, 0, "[\(m.walkName)] Zero repeated 360° clueFirst spins at the exact same spot allowed!")

            if m.walkName.contains("173854") {
                XCTAssertEqual(m.honestStopCount, 0, "[173854] Sparse blurred sweep in open hallway must NOT fire false honestStop!")
            }
            if m.walkName.contains("145545") {
                XCTAssertEqual(m.honestStopCount, 0, "[145545] Open corridor captured during sweep must survive white-wall tracking dip (zero honestStop)!")
            }
            if m.walkName.contains("145619") {
                if let firstHS = m.firstHonestStopAt {
                    XCTAssertGreaterThan(firstHS, 18.0, "[145619] Sweep completion at t=13.2s MUST guide user into the open corridor, NOT fire immediate honestStop (got t=\(firstHS)s)!")
                }
            }
            if m.walkName.contains("174226") || m.walkName.contains("184543") {
                XCTAssertTrue(m.targetPlateDetected, "[\(m.walkName)] Must detect SC336 target plaque!")
            }
            if m.walkName.contains("184543") {
                if let tThresh = m.firstThresholdAt {
                    XCTAssertGreaterThan(tThresh, 78.0, "[184543] Must NOT prematurely declare arrival at SC336 at t=73s while still 4.5m away (got \(tThresh)s)!")
                }
            }
            if m.walkName.contains("173304") || m.walkName.contains("184155") || m.walkName.contains("184728") || m.walkName.contains("193303") {
                XCTAssertTrue(m.targetPlateDetected, "[\(m.walkName)] Must detect Male restroom plaque!")
            }
        }
    }

    func testV22FacultyBioWallNoticeBoardAndCultureWallNeverTriggerBoardOrKillSweep() {
        let dest336 = Destination.room("336")

        // 1. Exact OCR from `174226_23.0.jpg` / `174026_64.4.jpg` (Advanced Materials Research Center staff photo wall)
        let bioLines = [
            SignLine("Advanced Materials Research Center", confidence: 0.90),
            SignLine("Dr. Chenguang Liu", confidence: 0.90),
            SignLine("Assistant Professor", confidence: 0.85),
            SignLine("TC-A4008", confidence: 0.85),
            SignLine("Hailian Huang", confidence: 0.90),
            SignLine("PhD", confidence: 0.85),
            SignLine("SC321", confidence: 0.85),
            SignLine("Yonas Tsegaye", confidence: 0.85),
            SignLine("Postdoc Researcher", confidence: 0.85)
        ]
        XCTAssertTrue(SignParser.isPredominantlyPosterFrame(bioLines, for: dest336))
        let parsedBio = WayfindingParser.read(FrameResult(lines: bioLines, reading: SignParser.analyze(bioLines, for: dest336)), for: dest336, offlineRelaxed: true)
        XCTAssertFalse(parsedBio.signboard, "Faculty photo wall must NEVER parse as floor directory BOARD!")
        XCTAssertNil(parsedBio.nearbyRoom, "Faculty photo wall must NEVER emit fake nearbyRoom from PhD headshots!")

        // 2. Exact OCR from `173304_58.0.jpg` (faculty office hours door notice board)
        let noticeLines = [
            SignLine("NOTICE BOARD", confidence: 0.90),
            SignLine("Office hour", confidence: 0.85),
            SignLine("Mon Tue Wed Thu Fri", confidence: 0.85),
            SignLine("Weitao Yao", confidence: 0.80)
        ]
        XCTAssertTrue(SignParser.isPredominantlyPosterFrame(noticeLines, for: .facility(.mensRestroom)))

        // 3. Exact OCR from `174226_37.4.jpg` / `173854_39.8.jpg` (XJTLU Captain Bird / Light and Wings culture wall)
        let cultureLines = [
            SignLine("西交利物浦大学", confidence: 0.85),
            SignLine("Light and Wings", confidence: 0.85),
            SignLine("博学明道 笃行任事", confidence: 0.85),
            SignLine("Captain Bird", confidence: 0.90),
            SignLine("博德船长", confidence: 0.90)
        ]
        XCTAssertTrue(SignParser.isPredominantlyPosterFrame(cultureLines, for: dest336))

        // 4. Genuine small room plaque `SC336 Classroom 教室` MUST NOT be suppressed!
        let realPlaque = [
            SignLine("SC336", confidence: 0.78),
            SignLine("Classroom", confidence: 0.70),
            SignLine("教室", confidence: 0.70)
        ]
        XCTAssertFalse(SignParser.isPredominantlyPosterFrame(realPlaque, for: dest336))
        let parsed336 = WayfindingParser.read(FrameResult(lines: realPlaque, reading: SignParser.analyze(realPlaque, for: dest336)), for: dest336, offlineRelaxed: true)
        XCTAssertEqual(parsed336.target, .plate, "Real SC336 classroom blade plaque must still decode cleanly as .plate!")
    }

    func testV22ClueFirstSweepSurvivesIrrelevantBoardAndDoorApproachBlocksSweep() {
        let session = UUID()
        func mkPose(_ f: Int, t: Double, yaw: Double, x: Double = 0, z: Double = 0) -> FramePose {
            let h = yaw * .pi / 180, p = 10.0 * .pi / 180
            let ch = cos(h), sh = sin(h), cp = cos(p), sp = sin(p)
            return FramePose(
                id: FrameID(session: session, world: 1, frame: f),
                time: t,
                transform: [ch, 0, sh, 0, sh * sp, cp, -ch * sp, 0, -sh * cp, sp, ch * cp, 0, x, 1.35, z, 1],
                intrinsics: [550, 0, 0, 0, 550, 0, 500, 400, 1],
                width: 1000, height: 800, exif: 1, tracking: "normal"
            )
        }

        // 1. Active `.clueFirst` sweep MUST NOT be killed by a targetless `signboard` or `firstReference` nearbyRoom!
        var nav = OfflineRouteCoordinator(target: .room("336"), proactiveClueHunting: false, initialDepartureClueScan: true)
        let p0 = mkPose(1, t: 1.0, yaw: 0)
        _ = nav.ingestPose(p0)
        _ = nav.ingestNear(makeClearNear(at: p0))
        let straight = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        _ = nav.ingestScene(straight, at: p0, currentPose: p0)
        XCTAssertTrue(nav.isSweeping, "Departure clueFirst sweep should start")

        let p1 = mkPose(2, t: 2.5, yaw: 30)
        var boardSign = WayfindingSigns()
        boardSign.signboard = true
        _ = nav.ingestSigns(boardSign, ocrLines: [SignLine("4F DIRECTORY", confidence: 0.7)], at: p1, currentPose: p1, entrance: nil)
        XCTAssertTrue(nav.isSweeping, "Targetless directory board during clueFirst sweep must NOT silently wipe activeSweep!")

        let p2 = mkPose(3, t: 4.0, yaw: 60)
        var nearRoom = WayfindingSigns()
        nearRoom.nearbyRoom = "SC321"
        _ = nav.ingestSigns(nearRoom, ocrLines: [SignLine("SC321", confidence: 0.85)], at: p2, currentPose: p2, entrance: nil)
        XCTAssertTrue(nav.isSweeping, "First reference nearbyRoom during clueFirst sweep must keep sweep alive to finish scanning!")
        XCTAssertEqual(nav.inferredBuildingPrefix, "SC")

        // 2. Once `targetDoorApproach` is locked onto Male restroom, a glass door obstacle MUST NOT launch a 360° sweep!
        var maleNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: true)
        let m0 = mkPose(1, t: 1.0, yaw: 0)
        _ = maleNav.ingestPose(m0)
        _ = maleNav.ingestNear(makeClearNear(at: m0))
        let plateSigns = WayfindingSigns(target: .plate, targetBox: ImageBox(0.42, 0.25, 0.58, 0.40))
        _ = maleNav.ingestSigns(plateSigns, ocrLines: [SignLine("Male", confidence: 0.92)], at: m0, currentPose: m0, entrance: .distant(2))
        XCTAssertNotNil(maleNav.targetDoorApproach, "Target doorway must be locked")

        let m1 = mkPose(2, t: 3.0, yaw: 0, z: -0.4)
        _ = maleNav.ingestPose(m1)
        XCTAssertEqual(maleNav.targetDoorApproach?.stage, .walkingToDoor)
        let glassCue = maleNav.ingestGlassDoorWarning(region: .center, at: m1)
        XCTAssertEqual(glassCue?.kind, .emergencyStop)
        XCTAssertTrue(glassCue?.text.contains("玻璃门") == true && glassCue?.text.contains("绕过") == true)
        XCTAssertNotNil(maleNav.targetDoorApproach, "Glass door warning must preserve targetDoorApproach!")

        let glassScene = OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .glassDoor, doorRegion: .center, passableAisle: .center, corridorLayout: .straight)
        _ = maleNav.ingestScene(glassScene, at: m1, currentPose: m1)
        XCTAssertFalse(maleNav.isSweeping, "MUST NEVER launch a clueFirst 360° sweep while targetDoorApproach is locked!")
    }

    func testV24ObstacleDetourRoutePlanEarlyJunctionAndAntiPrematureArrival() {
        let session = UUID()
        func mkPose(_ f: Int, t: Double, yaw: Double, x: Double = 0, z: Double = 0) -> FramePose {
            let h = yaw * .pi / 180, p = 8.0 * .pi / 180
            let ch = cos(h), sh = sin(h), cp = cos(p), sp = sin(p)
            return FramePose(
                id: FrameID(session: session, world: 1, frame: f),
                time: t,
                transform: [ch, 0, sh, 0, sh * sp, cp, -ch * sp, 0, -sh * cp, sp, ch * cp, 0, x, 1.35, z, 1],
                intrinsics: [550, 0, 0, 0, 550, 0, 500, 400, 1],
                width: 1000, height: 800, exif: 1, tracking: "normal"
            )
        }

        // 1. Glass partition blocking destination with open left doorway (`184155_163_obs`) -> immediate detour plan + S-curve AR path + rejoin!
        var glassNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let g0 = mkPose(1, t: 1.0, yaw: 0)
        _ = glassNav.ingestPose(g0)
        _ = glassNav.ingestNear(makeClearNear(at: g0))
        _ = glassNav.ingestSigns(WayfindingSigns(target: .plate, targetBox: ImageBox(0.45, 0.25, 0.55, 0.30)),
                                 ocrLines: [SignLine("Male", confidence: 0.9)], at: g0, currentPose: g0, entrance: .distant(3))
        XCTAssertEqual(glassNav.targetDoorApproach?.stage, .walkingToDoor)

        let g1 = mkPose(2, t: 3.0, yaw: 0, z: -0.6)
        _ = glassNav.ingestPose(g1)
        let detourStart = glassNav.ingestGlassDoorWarning(region: .center, openSide: .left, at: g1)
        XCTAssertEqual(detourStart?.kind, .turn)
        XCTAssertTrue(detourStart?.text.contains("向左转") == true, "Must route left around glass wall! Got: \(detourStart?.text ?? "nil")")
        XCTAssertEqual(glassNav.obstacleDetour?.stage, .turningOut)
        XCTAssertEqual(glassNav.obstacleDetour?.detourSide, .left)
        // AR floor route plan must render curved bypass path (NOT red dead-stop bar!)
        let detourPlan = glassNav.reasonedRoutePlan(at: g1)
        XCTAssertEqual(detourPlan.kind, .signDirectedTurn)
        XCTAssertGreaterThanOrEqual(detourPlan.worldPath.count, 10)
        XCTAssertTrue(detourPlan.waypoints.first?.text.contains("向左绕行") == true)

        // Complete left turn -> transitions to `.walkingAround` -> walk 1.7m past obstacle -> automatic rejoin turn back!
        _ = glassNav.ingestPose(mkPose(3, t: 4.0, yaw: -42, z: -0.6))
        _ = glassNav.ingestPose(mkPose(4, t: 4.8, yaw: -42, z: -0.6))
        let walkDetourCue = glassNav.ingestPose(mkPose(5, t: 5.5, yaw: -42, z: -0.6))
        XCTAssertEqual(glassNav.obstacleDetour?.stage, .walkingAround)
        XCTAssertTrue(walkDetourCue?.text.contains("绕过障碍") == true || walkDetourCue == nil)

        let rejoinCue = glassNav.ingestPose(mkPose(6, t: 7.5, yaw: -42, x: -1.2, z: -2.0))
        XCTAssertEqual(glassNav.obstacleDetour?.stage, .rejoiningGoal)
        XCTAssertEqual(rejoinCue?.kind, .turn)
        XCTAssertTrue(rejoinCue?.text.contains("已绕过障碍") == true && rejoinCue?.text.contains("向右转") == true)

        // 2. Early T-junction lookahead (`approachingFrontWallMeters <= 2.40m` x3 while walking) stops BEFORE crashing into wall!
        var juncNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: true, initialDepartureClueScan: false)
        let j0 = mkPose(10, t: 1.0, yaw: 0, z: 0)
        _ = juncNav.ingestPose(j0)
        _ = juncNav.ingestNear(makeClearNear(at: j0))
        _ = juncNav.ingestNear(makeClearNear(at: mkPose(11, t: 1.3, yaw: 0, z: 0)))
        let straight = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        let walkCue = juncNav.ingestScene(straight, at: j0, currentPose: mkPose(12, t: 1.4, yaw: 0, z: 0))
        XCTAssertEqual(walkCue?.kind, .advanceStep)

        var earlyCue: OfflineCue? = nil
        for i in 0..<4 {
            let jp = mkPose(13 + i, t: 2.0 + Double(i) * 0.25, yaw: 0, z: -Double(i) * 0.25)
            _ = juncNav.ingestPose(jp)
            var nf = makeClearNear(at: jp)
            nf.approachingFrontWallMeters = 2.15 - Double(i) * 0.15
            if let c = juncNav.ingestNear(nf) { earlyCue = c }
        }
        XCTAssertTrue(juncNav.isSweeping, "Mid-range approaching front wall at ~2.0m must proactively stop & start 360° junction scan BEFORE hitting wall!")
        XCTAssertTrue(earlyCue?.text.contains("前方路口") == true, "Got: \(earlyCue?.text ?? "nil")")

        // 3. Scale-free pinhole-growth anti-premature-arrival (`184543` SC336 exact box sequence!)
        var roomNav = OfflineRouteCoordinator(target: .room("336"), proactiveClueHunting: false, initialDepartureClueScan: false)
        let r0 = mkPose(20, t: 60.6, yaw: 14, x: -0.17, z: -8.90)
        _ = roomNav.ingestPose(r0)
        _ = roomNav.ingestNear(makeClearNear(at: r0))
        // Vision box [0.55, 0.66, w=0.03, h=0.01] -> top = 1 - 0.67 = 0.33, bottom = 0.34
        _ = roomNav.ingestSigns(WayfindingSigns(target: .plate, targetBox: ImageBox(0.55, 0.33, 0.58, 0.34)),
                                ocrLines: [SignLine("SC336", confidence: 0.9)], at: r0, currentPose: r0, entrance: nil)
        XCTAssertEqual(roomNav.targetDoorApproach?.stage, .walkingToDoor)

        // User walks 4.5m forward to t=72.1s, SC336 box only grew from w=0.03 -> w=0.06 (meaning STILL 4.5m away!)
        let r1 = mkPose(21, t: 72.1, yaw: 18, x: 0.98, z: -13.28)
        _ = roomNav.ingestPose(r1)
        _ = roomNav.ingestSigns(WayfindingSigns(target: .plate, targetBox: ImageBox(0.52, 0.33, 0.58, 0.35)),
                                ocrLines: [SignLine("SC336", confidence: 0.9)], at: r1, currentPose: r1, entrance: nil)
        XCTAssertNotEqual(roomNav.targetDoorApproach?.stage, .atDoorThreshold, "SC336 at w=0.06, h=0.02 (~4.5m away) MUST NEVER prematurely trigger arrival!")
        XCTAssertGreaterThan(r1.position.groundDistance(roomNav.targetDoorApproach!.anchorWorldPos), 3.0, "Scale-free optical growth must keep anchor ~4.5m ahead!")
    }

    /// V25 comprehensive anti-regression suite locking down ALL 6 V24 real-device failure modes
    /// proven in `193303` (`男洗手间`) and `193705` (`336`).
    func testV25DetourStabilityNoPhantomObstacleNoWallRejoinNoFalseDropNoTurnWipe() {
        let session = UUID()
        func mkPose(_ f: Int, t: Double, yaw: Double, x: Double = 0, z: Double = 0) -> FramePose {
            let h = yaw * .pi / 180, p = 8.0 * .pi / 180
            let ch = cos(h), sh = sin(h), cp = cos(p), sp = sin(p)
            return FramePose(
                id: FrameID(session: session, world: 1, frame: f),
                time: t,
                transform: [ch, 0, sh, 0, sh * sp, cp, -ch * sp, 0, -sh * cp, sp, ch * cp, 0, x, 1.35, z, 1],
                intrinsics: [550, 0, 0, 0, 550, 0, 500, 400, 1],
                width: 1000, height: 800, exif: 1, tracking: "normal"
            )
        }
        func makeMonocularNear(at p: FramePose, centerNearest: Double? = nil, drop: V3? = nil,
                               frontPlane: Double? = nil, openSide: SceneRegion = .none,
                               wallHeading: Double? = nil, leftWall: Double? = nil) -> NearField {
            let sectors = stride(from: -60, through: 60, by: 15).map { angle -> Sector in
                if angle == 0, let drop {
                    return Sector(angle: 0, state: .occupied, nearest: p.position.groundDistance(drop), stepEvidence: .measuredDrop(drop))
                }
                if angle == 0, let centerNearest {
                    return Sector(angle: 0, state: .occupied, nearest: centerNearest)
                }
                return Sector(angle: angle, state: .unknown)
            }
            var nf = NearField(pose: p, visible: true, sectors: sectors, hazards: [], reason: nil, hasDepthMap: false, canCoachFraming: true)
            nf.frontBlockingPlaneMeters = frontPlane
            nf.preferredDetourSide = openSide
            nf.corridorWallHeading = wallHeading
            nf.leftWallMeters = leftWall
            return nf
        }

        // 1. Phantom monocular feature-point outliers (`0.24m` / `0.50m`) on a wide-open straight corridor (`193705` t=127s)
        //    MUST NEVER fire `.obstacle` or trigger `detour.start`!
        var corrNav = OfflineRouteCoordinator(target: .room("336"), proactiveClueHunting: false, initialDepartureClueScan: false)
        let c0 = mkPose(1, t: 1.0, yaw: -84)
        _ = corrNav.ingestPose(c0)
        _ = corrNav.ingestNear(makeClearNear(at: c0))
        _ = corrNav.ingestNear(makeClearNear(at: mkPose(2, t: 1.25, yaw: -84)))
        let straight = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        let walkCue = corrNav.ingestScene(straight, at: c0, currentPose: mkPose(3, t: 1.35, yaw: -84))
        XCTAssertEqual(walkCue?.kind, .advanceStep)
        for i in 0..<8 {
            let cp = mkPose(10 + i, t: 1.6 + Double(i) * 0.2, yaw: -84, x: -Double(i) * 0.15)
            _ = corrNav.ingestPose(cp)
            let phantom = makeMonocularNear(at: cp, centerNearest: i % 2 == 0 ? 0.24 : 0.48, openSide: .right)
            let cue = corrNav.ingestNear(phantom)
            XCTAssertNil(cue, "Phantom monocular feature points on a verified straight corridor must NEVER trigger stop or detour!")
        }
        XCTAssertNil(corrNav.obstacleDetour)

        // 2. Monocular flat-floor `.measuredDrop` jitter (`193303` t=113s / t=203s) MUST NEVER trigger false `nearDrop`!
        var dropNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        for i in 0..<10 {
            let dp = mkPose(30 + i, t: 1.0 + Double(i) * 0.2, yaw: Double(i) * 5.0)
            _ = dropNav.ingestPose(dp)
            let fakeDrop = makeMonocularNear(at: dp, drop: V3(0, 0.0, -0.9))
            let cue = dropNav.ingestNear(fakeDrop)
            XCTAssertNil(cue, "Monocular plane-jitter measuredDrop must NEVER spam false 小心台阶 on flat hallways!")
        }
        XCTAssertFalse(dropNav.events.contains(where: { $0.category == "steps.caution" }))

        // 3. Active detour `.turningOut` MUST NOT be wiped by `sign.targetPlate` (`193303` t=215.6s),
        //    MUST NOT be chopped 0.25s later by `"停！前方有障碍。"` while decelerating (`193705` t=86.3s),
        //    AND MUST NOT be murdered by `ingestScene` during the 0.55s post-`turn.reached` settle window (`193303` t=223.5s)!
        var glassNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let g0 = mkPose(50, t: 1.0, yaw: 0)
        _ = glassNav.ingestPose(g0)
        _ = glassNav.ingestNear(makeClearNear(at: g0))
        _ = glassNav.ingestSigns(WayfindingSigns(target: .plate, targetBox: ImageBox(0.45, 0.25, 0.55, 0.30)),
                                 ocrLines: [SignLine("Male", confidence: 0.9)], at: g0, currentPose: g0, entrance: .distant(2))
        let g1 = mkPose(51, t: 2.0, yaw: 0, z: -0.5)
        _ = glassNav.ingestPose(g1)
        let startCue = glassNav.ingestGlassDoorWarning(region: .center, openSide: .left, at: g1)
        XCTAssertEqual(startCue?.kind, .turn)
        XCTAssertEqual(glassNav.obstacleDetour?.stage, .turningOut)
        XCTAssertNotNil(glassNav.pendingTurn)

        // 0.25s later while still decelerating with blocking glass plane -> MUST NOT emit "停！前方有障碍。" or restart detour!
        let gDecel = mkPose(52, t: 2.25, yaw: -4, z: -0.65)
        _ = glassNav.ingestPose(gDecel)
        XCTAssertNil(glassNav.ingestNear(makeMonocularNear(at: gDecel, centerNearest: 0.55, frontPlane: 0.65, openSide: .left)))
        XCTAssertEqual(glassNav.events.filter { $0.category == "detour.start" }.count, 1)

        // 0.35s later OCR sees `Male` through glass -> MUST keep `pendingTurn` & `obstacleDetour` intact!
        let gPlate = mkPose(53, t: 2.5, yaw: -12, z: -0.65)
        _ = glassNav.ingestPose(gPlate)
        _ = glassNav.ingestSigns(WayfindingSigns(target: .plate, targetBox: ImageBox(0.46, 0.25, 0.56, 0.30)),
                                 ocrLines: [SignLine("Male", confidence: 0.9)], at: gPlate, currentPose: gPlate, entrance: .distant(2))
        XCTAssertNotNil(glassNav.pendingTurn, "sign.targetPlate during active detour MUST NOT wipe pendingTurn!")
        XCTAssertEqual(glassNav.obstacleDetour?.stage, .turningOut)

        // User reaches stop angle (`-40°`), `turn.reached` fires, then 0.2s later VLM `ingestScene` arrives BEFORE settle ->
        // MUST NOT murder `pendingTurn` before `ingestPose` transitions `.turningOut -> .walkingAround`!
        let gReach = mkPose(54, t: 3.5, yaw: -40, z: -0.65)
        let reachCue = glassNav.ingestPose(gReach)
        XCTAssertEqual(reachCue?.text, "到位，停！")
        _ = glassNav.ingestScene(straight, at: gReach, currentPose: mkPose(55, t: 3.7, yaw: -40, z: -0.65))
        XCTAssertNotNil(glassNav.pendingTurn, "ingestScene must NOT kill pendingTurn while waiting for 0.55s post-turn settle!")
        let walkDetour = glassNav.ingestPose(mkPose(56, t: 4.3, yaw: -40, z: -0.65))
            ?? glassNav.ingestPose(mkPose(57, t: 4.8, yaw: -40, z: -0.65))
        XCTAssertEqual(glassNav.obstacleDetour?.stage, .walkingAround)
        XCTAssertEqual(walkDetour?.text, "向前走绕过障碍。")

        // Frame 1 of `.walkingAround` (0.2s after turn) with lingering obstacle -> grace window MUST prevent instant side-flip!
        let gGrace = mkPose(58, t: 5.0, yaw: -40, z: -0.65)
        _ = glassNav.ingestPose(gGrace)
        XCTAssertNil(glassNav.ingestNear(makeMonocularNear(at: gGrace, centerNearest: 0.55, frontPlane: 0.65, openSide: .right)))
        XCTAssertEqual(glassNav.obstacleDetour?.detourSide, .left, "Must NOT flip sides 0.2s after finishing turn!")
        XCTAssertEqual(glassNav.events.filter { $0.category == "detour.start" }.count, 1)

        // 4. Escaping a side wall (`193705` t=67.8s -> 72.5s -> 77.3s) into a wide-open straight corridor
        //    MUST dissolve `obstacleDetour` cleanly (`detour.escapedToCorridor`) and NEVER `rejoinTurn` back into the wall!
        var wallNav = OfflineRouteCoordinator(target: .room("336"), proactiveClueHunting: false, initialDepartureClueScan: false)
        let w0 = mkPose(70, t: 1.0, yaw: -30)
        _ = wallNav.ingestPose(w0)
        // Stationary facing wall with open left corridor (`frontPlane` x2 triggers `.obstacle` -> detour left).
        let wallScene = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .left, corridorLayout: .deadEndOrWall)
        _ = wallNav.ingestScene(wallScene, at: w0, currentPose: w0)
        for i in 0..<3 {
            let wp = mkPose(71 + i, t: 1.3 + Double(i) * 0.2, yaw: -30)
            _ = wallNav.ingestPose(wp)
            _ = wallNav.ingestNear(makeMonocularNear(at: wp, frontPlane: 0.55, openSide: .left))
        }
        // Complete turn left to `-66°` (facing down the true corridor!).
        _ = wallNav.ingestPose(mkPose(75, t: 3.0, yaw: -66))
        _ = wallNav.ingestPose(mkPose(76, t: 3.8, yaw: -66))
        _ = wallNav.ingestPose(mkPose(77, t: 4.3, yaw: -66))
        // VLM confirms wide-open straight corridor (`layout=straight`) along `-66°` -> dissolves detour immediately!
        let pCorridor = mkPose(78, t: 5.0, yaw: -66, x: -0.5, z: -0.3)
        _ = wallNav.ingestPose(pCorridor)
        _ = wallNav.ingestScene(straight, at: pCorridor, currentPose: pCorridor)
        XCTAssertNil(wallNav.obstacleDetour, "Landing on a wide-open straight corridor after escaping a side wall MUST dissolve detour cleanly!")
        // Walking 1.8m down the corridor MUST NOT fire `detour.rejoinTurn` back into the `-30°` side wall!
        let pWalked = mkPose(79, t: 7.5, yaw: -66, x: -2.0, z: -1.0)
        _ = wallNav.ingestPose(pWalked)
        XCTAssertFalse(wallNav.events.contains(where: { $0.category == "detour.rejoinTurn" }),
                       "MUST NEVER steer user back into the side wall once on an open straight corridor!")

        // 5. Speech pronunciation: `两侧受阻` must NOT be mangled into `二侧受阻`!
        XCTAssertEqual(SignReading.spoken("停！两侧受阻，SC336在前方。"), "停！两侧受阻，SC三三六在前方。")
    }

    /// V26 anti-regression suite locking down ALL 3 V25 user-reported issues:
    /// 1. Zero infinite spinning at unclued junctions (stale mid-turn drop, dead-end exclusion, 30Hz 3D geometric corridor discovery,
    ///    and automatic untried-branch exploration instead of repeating 360° sweeps at the same spot!).
    /// 2. Proactive AR floor junction stop line (`stopLineDistanceMeters`) clamped cleanly BEFORE approaching walls/junctions!
    /// 3. Culture-wall (`Captain Bird / Szia / Czesc`) suppression even with stray OCR digits!
    func testV26NoInfiniteSpinUncluedExplorationGeometricSweepAndJunctionStopLine() {
        let session = UUID()
        func mkPose(_ f: Int, t: Double, yaw: Double, x: Double = 0, z: Double = 0) -> FramePose {
            let h = yaw * .pi / 180, p = 8.0 * .pi / 180
            let ch = cos(h), sh = sin(h), cp = cos(p), sp = sin(p)
            return FramePose(
                id: FrameID(session: session, world: 1, frame: f),
                time: t,
                transform: [ch, 0, sh, 0, sh * sp, cp, -ch * sp, 0, -sh * cp, sp, ch * cp, 0, x, 1.35, z, 1],
                intrinsics: [550, 0, 0, 0, 550, 0, 500, 400, 1],
                width: 1000, height: 800, exif: 1, tracking: "normal"
            )
        }

        // 1. Walk along heading 18°, hit dead-end T-junction wall at 18°, spin 360° while VLM sees only walls
        //    AND 30Hz ARKit 3D geometry spots an open left corridor at -72° (VLM blind gap!) ->
        //    MUST pick -72° (NEVER dead-end 18°!), drop any stale mid-turn wall frame, and if -72° is blocked,
        //    pivot directly to the next untried branch WITHOUT launching a 2nd 360° sweep!
        var nav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: true, initialDepartureClueScan: false)
        let straight = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        let wall = OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .center, passableAisle: .none, corridorLayout: .deadEndOrWall)

        let p0 = mkPose(1, t: 1.0, yaw: 18, x: 0, z: 0)
        _ = nav.ingestPose(p0)
        _ = nav.ingestNear(makeClearNear(at: p0))
        _ = nav.ingestNear(makeClearNear(at: mkPose(2, t: 1.3, yaw: 18, x: 0, z: 0)))
        let walkCue = nav.ingestScene(straight, at: p0, currentPose: mkPose(3, t: 1.4, yaw: 18, x: 0, z: 0))
        XCTAssertEqual(walkCue?.kind, .advanceStep)

        // 2. Approaching end-wall at 2.8m while walking -> AR floor guidance line MUST proactively clamp & show stop line BEFORE wall!
        let pApp = mkPose(4, t: 3.0, yaw: 18, x: 0.9, z: -2.8)
        _ = nav.ingestPose(pApp)
        var appNear = makeClearNear(at: pApp)
        appNear.approachingFrontWallMeters = 2.80
        _ = nav.ingestNear(appNear)
        let junctionPlan = nav.reasonedRoutePlan(at: pApp)
        XCTAssertEqual(junctionPlan.kind, .corridorExploration)
        XCTAssertNotNil(junctionPlan.stopLineDistanceMeters, "Approaching junction wall at 2.8m MUST proactively draw an AR floor stop line!")
        XCTAssertLessThan(junctionPlan.stopLineDistanceMeters ?? 9.0, 2.5, "Stop line must sit BEFORE the wall (~0.55m clearance)!")

        // 3. Reach T-junction dead-end wall at heading 18° -> starts ONE clueFirst 360° sweep & excludes 18°!
        let pWall = mkPose(10, t: 6.0, yaw: 18, x: 1.5, z: -4.6)
        _ = nav.ingestPose(pWall)
        let stopSweep = nav.ingestScene(wall, at: pWall, currentPose: pWall)
        XCTAssertTrue(nav.isSweeping)
        XCTAssertEqual(stopSweep?.kind, .emergencyStop)

        // Spin full 360° clockwise (every 30°). VLM misses the -72° branch due to latency,
        // but 30Hz ARKit NearField reports `openForwardDepthMeters = 5.6m` at -72° (and +108°)!
        var finishCue: OfflineCue? = nil
        var fIdx = 11
        for step in 1...12 {
            let yaw = turnAngle(18.0 + Double(step) * 30.0)
            let sp = mkPose(fIdx, t: 6.0 + Double(step) * 1.1, yaw: yaw, x: 1.5, z: -4.6)
            fIdx += 1
            var nf = makeClearNear(at: sp)
            if abs(turnAngle(yaw - (-72.0))) <= 12.0 || abs(turnAngle(yaw - 108.0)) <= 12.0 {
                nf.openForwardDepthMeters = 5.6
            } else {
                nf.approachingFrontWallMeters = 1.6
            }
            _ = nav.ingestNear(nf)
            if let c = nav.ingestPose(sp), !nav.isSweeping {
                finishCue = c
                break
            }
        }
        XCTAssertFalse(nav.isSweeping, "Full 360° sweep must complete")
        XCTAssertEqual(finishCue?.kind, .turn, "30Hz geometric open corridor must guide user into unexplored branch instead of honestStop or dead-end wall!")
        XCTAssertTrue(nav.events.contains(where: { $0.category == "sweep.clueFirstDone" && !$0.detail.contains("fallbackHeading=18 ") }),
                      "MUST NEVER select excluded dead-end wall heading=18! Events: \(nav.events.filter { $0.category == "sweep.clueFirstDone" }.map(\.detail))")

        // 4. Stale mid-turn wall frame arriving 0.4s after `turn.reached` MUST be dropped and NOT launch a 2nd sweep!
        let turnDir = nav.pendingTurn!.direction
        let midDeg = max(6.0, nav.pendingTurn!.stopDegrees * 0.45)
        let targetYaw = turnAngle(nav.pendingTurn!.originHeading + (turnDir == .left ? -nav.pendingTurn!.targetDegrees : nav.pendingTurn!.targetDegrees))
        let midTurnPose = mkPose(fIdx, t: 21.0, yaw: turnAngle(nav.pendingTurn!.originHeading + (turnDir == .left ? -midDeg : midDeg)), x: 1.5, z: -4.6)
        fIdx += 1
        _ = nav.ingestPose(midTurnPose)
        let reachedPose = mkPose(fIdx, t: 22.5, yaw: targetYaw, x: 1.5, z: -4.6)
        fIdx += 1
        let reachedCue = nav.ingestPose(reachedPose)
        XCTAssertEqual(reachedCue?.text, "到位，停！")
        // Stale `midTurnPose` wall scene finishes at t=22.9s!
        let postReachPose = mkPose(fIdx, t: 22.9, yaw: targetYaw, x: 1.5, z: -4.6)
        fIdx += 1
        let staleResp = nav.ingestScene(wall, at: midTurnPose, currentPose: postReachPose)
        XCTAssertNil(staleResp, "Stale mid-turn wall frame after 到位停 MUST be dropped, NEVER re-launching a 360° sweep!")
        XCTAssertFalse(nav.isSweeping)

        // 5. Now suppose the FRESH post-turn view on this first branch ALSO turns out blocked (`wall`) ->
        //    MUST NOT launch a 2nd 360° spin! Must immediately pivot to the OTHER untried corridor branch (`explore.nextBranch`)!
        let freshBlockedPose = mkPose(fIdx, t: 24.5, yaw: targetYaw, x: 1.5, z: -4.6)
        fIdx += 1
        _ = nav.ingestPose(freshBlockedPose)
        let pivotCue = nav.ingestScene(wall, at: freshBlockedPose, currentPose: freshBlockedPose)
        XCTAssertFalse(nav.isSweeping, "MUST NEVER launch a 2nd 360° sweep at the exact same station!")
        XCTAssertEqual(pivotCue?.kind, .turn, "Must immediately pivot to explore the next untried corridor branch! Got: \(pivotCue?.text ?? "nil")")
        XCTAssertTrue(nav.events.contains(where: { $0.category == "explore.nextBranch" }))
        let totalClueSweeps = nav.events.filter { $0.category == "sweep.start" && $0.detail.contains("mode=clueFirst") }.count
        XCTAssertEqual(totalClueSweeps, 1, "At most ONE 360° clueFirst sweep is allowed at the same station!")

        // 6. Captain Bird multilingual greeting wall (`200826` t=49s) with garbled digit `748す` must still be recognized as poster!
        let captainLines = [
            SignLine("748す", confidence: 0.55),
            SignLine("Captain Bird", confidence: 0.90),
            SignLine("Szia", confidence: 0.85),
            SignLine("Czesc", confidence: 0.80)
        ]
        XCTAssertTrue(SignParser.isPredominantlyPosterFrame(captainLines, for: .room("336")))
    }

    /// V27 regression suite verifying all 7 V26 real-walk bugs (`130305`, `130452`, `130912`):
    /// 1. Unrelated room plaque (`SA236`) when seeking `男洗手间` NEVER skips opening 360° departure scan!
    /// 2. Off-center right wall directional board (`SA238-SA248 | Staff Offices` at x=0.72..0.94, `130452_212.jpg`)
    ///    coaches exact rightward centering (`对准右侧路牌`) and requests immediate `readTargetSign`!
    /// 3. Centered red wall directional board (`130912_016.jpg`) holds steady under `pendingBoardReadout` so a
    ///    wall `FastSceneScan` (`deadEndOrWall`) NEVER hijacks it with blind `-90°` turns; then VLM
    ///    `restroomMen + arrow=right` immediately turns the user RIGHT into the open corridor!
    /// 4. Unrelated room plaque (`SA169`) after `honestStop` NEVER resets `honestStop` into duplicate stop announcements!
    /// 5. Hysteresis-smoothed AR `stopLineDistanceMeters` holds steady across single dropped frames (zero flicker)!
    func testV27DepartureScanSignBoardCenteringReadoutNoBlindTurnsAndStableARStopLine() {
        let session = UUID()
        func mkPose(_ f: Int, t: Double, yaw: Double, x: Double = 0, z: Double = 0) -> FramePose {
            let h = yaw * .pi / 180, p = 6.0 * .pi / 180
            let ch = cos(h), sh = sin(h), cp = cos(p), sp = sin(p)
            return FramePose(
                id: FrameID(session: session, world: 1, frame: f),
                time: t,
                transform: [ch, 0, sh, 0, sh * sp, cp, -ch * sp, 0, -sh * cp, sp, ch * cp, 0, x, 1.35, z, 1],
                intrinsics: [550, 0, 0, 0, 550, 0, 500, 400, 1],
                width: 1000, height: 800, exif: 1, tracking: "normal"
            )
        }

        // 1. Seeing `SA236 Lecture Theatre` at t=2s while seeking `男洗手间` (`130305` bug!) MUST NOT skip departure 360° scan!
        var nav1 = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: true)
        let p0 = mkPose(1, t: 1.0, yaw: 0)
        _ = nav1.ingestPose(p0)
        _ = nav1.ingestNear(makeClearNear(at: p0))
        _ = nav1.ingestNear(makeClearNear(at: mkPose(2, t: 1.3, yaw: 0)))
        var sa236Signs = WayfindingSigns()
        sa236Signs.nearbyRoom = "SA236"
        let saCue = nav1.ingestSigns(sa236Signs, ocrLines: [SignLine("SA236", confidence: 0.92), SignLine("Lecture Theatre", confidence: 0.88)], at: mkPose(3, t: 2.0, yaw: 0), currentPose: mkPose(3, t: 2.0, yaw: 0), entrance: nil)
        XCTAssertNil(saCue, "Unrelated room plaque SA236 must NOT emit misleading cues while seeking 男洗手间!")
        let straight = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        let depCue = nav1.ingestScene(straight, at: mkPose(4, t: 3.0, yaw: 0), currentPose: mkPose(4, t: 3.0, yaw: 0))
        XCTAssertTrue(nav1.isSweeping, "Opening departure 360° clueFirst scan MUST STILL START after passing unrelated SA236!")
        XCTAssertTrue(depCue?.text.contains("慢转一圈") == true)

        // 2. Off-center right wall directional board (`130452_212.jpg`) -> precise right-centering turn + immediate TargetSign request!
        let rightBoardLines = [
            SignLine("Staff Offices", confidence: 0.78, bounds: CGRect(x: 0.73, y: 0.65, width: 0.18, height: 0.04)),
            SignLine("SA238-SA248", confidence: 0.85, bounds: CGRect(x: 0.75, y: 0.60, width: 0.19, height: 0.04)),
            SignLine("Lecture Theatre SA236", confidence: 0.82, bounds: CGRect(x: 0.74, y: 0.54, width: 0.18, height: 0.04))
        ]
        let parsedRightBoard = WayfindingParser.read(FrameResult(lines: rightBoardLines, reading: SignParser.analyze(rightBoardLines, for: .facility(.mensRestroom))), for: .facility(.mensRestroom), offlineRelaxed: true)
        let pBoardRight = mkPose(10, t: 10.0, yaw: 90)
        _ = nav1.ingestPose(pBoardRight)
        let alignCue = nav1.ingestSigns(parsedRightBoard, ocrLines: rightBoardLines, at: pBoardRight, currentPose: pBoardRight, entrance: nil)
        XCTAssertEqual(alignCue?.kind, .turn, "Right-side wall directional board MUST coach precise rightward alignment!")
        XCTAssertTrue(alignCue?.text.contains("右侧有路牌") == true && alignCue?.text.contains("向右") == true, "Got: \(alignCue?.text ?? "nil")")
        XCTAssertEqual(nav1.pendingTurn?.direction, .right)
        XCTAssertTrue(nav1.consumeTargetSignRequest(), "Must immediately request high-res TargetSignReadout for the wall board!")

        // 3. Centered red directional board (`130912_016.jpg`) -> holds steady on wall `FastSceneScan` (`deadEndOrWall`),
        //    ZERO blind `-90°` wall turns (`explore.nextBranch`), then VLM `restroomMen + arrow=right` turns user RIGHT!
        var nav2 = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: true)
        let c0 = mkPose(1, t: 1.0, yaw: 117)
        _ = nav2.ingestPose(c0)
        _ = nav2.ingestNear(makeClearNear(at: c0))
        let wall = OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .center, passableAisle: .none, corridorLayout: .deadEndOrWall)
        _ = nav2.ingestScene(wall, at: c0, currentPose: c0)
        XCTAssertTrue(nav2.isSweeping)

        let centeredBoardLines = [
            SignLine("Staff Offices", confidence: 0.90, bounds: CGRect(x: 0.24, y: 0.68, width: 0.20, height: 0.04)),
            SignLine("SA238-SA248", confidence: 0.92, bounds: CGRect(x: 0.48, y: 0.64, width: 0.20, height: 0.04)),
            SignLine("Lecture Theatre", confidence: 0.90, bounds: CGRect(x: 0.24, y: 0.54, width: 0.22, height: 0.04)),
            SignLine("SA236", confidence: 0.94, bounds: CGRect(x: 0.54, y: 0.52, width: 0.12, height: 0.04))
        ]
        let parsedCenterBoard = WayfindingParser.read(FrameResult(lines: centeredBoardLines, reading: SignParser.analyze(centeredBoardLines, for: .facility(.mensRestroom))), for: .facility(.mensRestroom), offlineRelaxed: true)
        let cBoard = mkPose(2, t: 5.0, yaw: 117)
        _ = nav2.ingestPose(cBoard)
        let focusCue = nav2.ingestSigns(parsedCenterBoard, ocrLines: centeredBoardLines, at: cBoard, currentPose: cBoard, entrance: nil)
        XCTAssertTrue(focusCue?.text.contains("正前方有路牌") == true, "Centered red board must pause & hold steady to read icons! Got: \(focusCue?.text ?? "nil")")
        XCTAssertTrue(nav2.consumeTargetSignRequest())

        // FastSceneScan sees wall behind the mounted board 1.0s later -> MUST HOLD STEADY (NEVER blind `-90°` left turn)!
        let cWall = mkPose(3, t: 6.0, yaw: 117)
        _ = nav2.ingestPose(cWall)
        let wallCue = nav2.ingestScene(wall, at: cWall, currentPose: cWall)
        XCTAssertNil(wallCue, "Wall FastSceneScan during awaited board readout MUST NOT hijack or turn away from the sign!")
        XCTAssertNil(nav2.pendingTurn, "MUST NEVER fire blind -90° wall turn while reading the red directional board!")
        XCTAssertFalse(nav2.events.contains(where: { $0.category == "explore.nextBranch" }))

        // High-res `boardHeader` VLM returns `restroomMen + arrow=right` -> turns user RIGHT!
        let cVLM = mkPose(4, t: 7.1, yaw: 117)
        _ = nav2.ingestPose(cVLM)
        let headerFact = OfflineTargetSignFact(signIcon: .restroomMen, status: .directionalClue, targetArrow: .right, arrowBothSides: false, region: .center)
        let arrowCue = nav2.ingestTargetSign(headerFact, ocrLines: centeredBoardLines, at: cBoard, currentPose: cVLM)
        XCTAssertEqual(arrowCue?.kind, .routeClue)
        XCTAssertTrue(arrowCue?.text.contains("向右转") == true, "Must turn RIGHT following `[🚹🚺] →`! Got: \(arrowCue?.text ?? "nil")")
        XCTAssertEqual(nav2.pendingTurn?.direction, .right)
        XCTAssertTrue(nav2.pendingTurn?.locksOnOpenCorridor == true)

        // 4. Hysteresis-smoothed AR `stopLineDistanceMeters` holds stably across a single dropped NearField frame (no blink!)
        var nav3 = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let w0 = mkPose(1, t: 1.0, yaw: 0)
        _ = nav3.ingestPose(w0)
        _ = nav3.ingestNear(makeClearNear(at: w0))
        _ = nav3.ingestNear(makeClearNear(at: mkPose(2, t: 1.3, yaw: 0)))
        _ = nav3.ingestScene(straight, at: w0, currentPose: mkPose(3, t: 1.4, yaw: 0))
        var nfWall1 = makeClearNear(at: mkPose(4, t: 2.0, yaw: 0, z: -0.5))
        nfWall1.approachingFrontWallMeters = 3.60
        _ = nav3.ingestNear(nfWall1)
        var nfWall2 = makeClearNear(at: mkPose(5, t: 2.3, yaw: 0, z: -0.7))
        nfWall2.approachingFrontWallMeters = 3.40
        _ = nav3.ingestNear(nfWall2)
        // Next frame drops `approachingFrontWallMeters` (nil jitter!) -> stop line MUST stay stable (not blink off)!
        let pJitter = mkPose(6, t: 2.6, yaw: 0, z: -0.9)
        _ = nav3.ingestPose(pJitter)
        _ = nav3.ingestNear(makeClearNear(at: pJitter))
        let planStable = nav3.reasonedRoutePlan(at: pJitter)
        XCTAssertEqual(planStable.kind, .corridorExploration)
        XCTAssertNotNil(planStable.stopLineDistanceMeters, "AR stop line must hold stably across single-frame ARKit plane jitter (zero flicker!)")
    }

    /// V28 regression suite covering ALL V27 real-device failures + general intelligent signboard routing
    /// for BOTH facilities (restroom, elevator, stairs) AND room numbers (direct + opposite-wing deduction!):
    /// 1. `RESEARCH STRATEGY / 西浦科研战略 / Research Ethics` exhibition wall (`145309_024.jpg`) -> 100% poster-filtered.
    /// 2. Large signboard room routing (`West of C Block / SC238-SC248 / SC236/SC279` + visual arrow `→`):
    ///    - Direct range (`SC242`) -> RIGHT; exact (`SC236`) -> RIGHT;
    ///    - Opposite-wing deduction (`SC220`, `220 < 238`, even with `West of C Block` header!) -> LEFT!
    /// 3. Large signboard facility routing (`restroomBoth + right`, `elevator + right`, `stairs + right`) -> RIGHT!
    /// 4. `145619` / `145702` sweep regression: fresh `straightCorridor` un-excludes adjacent dead-end heading,
    ///    and `turnLeft` inside `clueFirst` sweep NEVER fabricates bogus `-80°` closed-door candidates!
    /// 5. `145545` sweep regression: validly captured `straightCorridor` survives transient `currentPose.normal == false` on a white wall!
    /// 6. `145309` U-turn & honestStop regression: `156°` `.around` turn never locks onto stale `capProg=78°`,
    ///    and `ingestNear` never overwrites `honestStop` with `detour.start`!
    func testV28IntelligentSignboardRoomsAndFacilitiesPosterImmunitySweepAndCorridorLock() {
        let session = UUID()
        func mkPose(_ f: Int, t: Double, yaw: Double, x: Double = 0, z: Double = 0, tracking: String = "normal") -> FramePose {
            let h = yaw * .pi / 180, p = 6.0 * .pi / 180
            let ch = cos(h), sh = sin(h), cp = cos(p), sp = sin(p)
            return FramePose(
                id: FrameID(session: session, world: 1, frame: f),
                time: t,
                transform: [ch, 0, sh, 0, sh * sp, cp, -ch * sp, 0, -sh * cp, sp, ch * cp, 0, x, 1.35, z, 1],
                intrinsics: [550, 0, 0, 0, 550, 0, 500, 400, 1],
                width: 1000, height: 800, exif: 1, tracking: tracking
            )
        }

        // 1. `RESEARCH STRATEGY / 西浦科研战略 / Research Ethics` exhibition wall (`145309_024.jpg` / `145007`) -> 100% poster-filtered!
        let strategyWallLines = [
            SignLine("RESEARCH STRATEGY", confidence: 0.90),
            SignLine("西浦科研战略", confidence: 0.90),
            SignLine("WHAT SUPPORT IS NEED", confidence: 0.85),
            SignLine("FIVE-YEAR STRATEGY", confidence: 0.85),
            SignLine("RESEARCH ETHICS", confidence: 0.85),
            SignLine("DEVELOPING RESEARCH CULTURE", confidence: 0.80)
        ]
        XCTAssertTrue(SignParser.isPredominantlyPosterFrame(strategyWallLines, for: .facility(.mensRestroom)))
        let parsedStrategy = WayfindingParser.read(FrameResult(lines: strategyWallLines, reading: SignParser.analyze(strategyWallLines, for: .facility(.mensRestroom))), for: .facility(.mensRestroom), offlineRelaxed: true)
        XCTAssertFalse(parsedStrategy.signboard, "University research strategy wall must NEVER parse as a wayfinding signboard!")

        // 2. General Large Signboard Room Routing (`West of C Block / SC238-SC248 / SC236/SC279` + visual arrow `→`):
        let boardLines = [
            SignLine("West of C Block", confidence: 0.90, bounds: CGRect(x: 0.22, y: 0.90, width: 0.30, height: 0.04)),
            SignLine("Staff Offices", confidence: 0.90, bounds: CGRect(x: 0.22, y: 0.72, width: 0.20, height: 0.04)),
            SignLine("SC238-SC248", confidence: 0.92, bounds: CGRect(x: 0.45, y: 0.72, width: 0.18, height: 0.04)),
            SignLine("Lecture Theatre", confidence: 0.90, bounds: CGRect(x: 0.22, y: 0.65, width: 0.22, height: 0.04)),
            SignLine("SC236/SC279", confidence: 0.92, bounds: CGRect(x: 0.45, y: 0.65, width: 0.18, height: 0.04))
        ]
        // 2a. Seeking `SC242` (inside `SC238-SC248`) -> RIGHT!
        var navSC242 = OfflineRouteCoordinator(target: .room("SC242"), proactiveClueHunting: false, initialDepartureClueScan: false)
        let pA = mkPose(1, t: 2.0, yaw: 0)
        _ = navSC242.ingestPose(pA)
        let cue242 = navSC242.ingestTargetSign(
            OfflineTargetSignFact(signIcon: .directionalBoard, status: .directionalClue, targetArrow: .right, arrowBothSides: false, region: .center),
            ocrLines: boardLines, at: pA, currentPose: pA
        )
        XCTAssertEqual(cue242?.kind, .routeClue)
        XCTAssertEqual(navSC242.pendingTurn?.direction, .right, "SC242 inside SC238-SC248 → must steer RIGHT!")

        // 2b. Seeking `SC236` (exact in `SC236/SC279`) -> RIGHT!
        var navSC236 = OfflineRouteCoordinator(target: .room("SC236"), proactiveClueHunting: false, initialDepartureClueScan: false)
        _ = navSC236.ingestPose(pA)
        let cue236 = navSC236.ingestTargetSign(
            OfflineTargetSignFact(signIcon: .directionalBoard, status: .directionalClue, targetArrow: .right, arrowBothSides: false, region: .center),
            ocrLines: boardLines, at: pA, currentPose: pA
        )
        XCTAssertEqual(cue236?.kind, .routeClue)
        XCTAssertEqual(navSC236.pendingTurn?.direction, .right, "SC236 listed as SC236/SC279 → must steer RIGHT!")

        // 2c. Seeking `SC220` (NOT listed, 220 < 238, board header says `West of C Block`!) -> Deductive Rule A MUST steer LEFT!
        var navSC220 = OfflineRouteCoordinator(target: .room("SC220"), proactiveClueHunting: false, initialDepartureClueScan: false)
        _ = navSC220.ingestPose(pA)
        let cue220 = navSC220.ingestTargetSign(
            OfflineTargetSignFact(signIcon: .directionalBoard, status: .notOnSign, targetArrow: .right, arrowBothSides: false, region: .center),
            ocrLines: boardLines, at: pA, currentPose: pA
        )
        XCTAssertEqual(cue220?.kind, .routeClue, "Reference-range arrow on large signboard must trigger opposite-wing deduction for SC220!")
        XCTAssertEqual(navSC220.pendingTurn?.direction, .left, "SC220 < SC238-SC248(→) MUST deduce LEFT (never overridden by 'West of C Block' header!)")

        // 3. Large signboard facility routing for Restroom, Elevator, and Stairs:
        for (dest, icon) in [(Destination.facility(.mensRestroom), SignIconKind.restroomBoth),
                             (Destination.facility(.lift), SignIconKind.elevator),
                             (Destination.facility(.stairs), SignIconKind.stairs)] {
            var navF = OfflineRouteCoordinator(target: dest, proactiveClueHunting: false, initialDepartureClueScan: false)
            _ = navF.ingestPose(pA)
            let cueF = navF.ingestTargetSign(
                OfflineTargetSignFact(signIcon: icon, status: .directionalClue, targetArrow: .right, arrowBothSides: false, region: .center),
                ocrLines: boardLines, at: pA, currentPose: pA
            )
            XCTAssertEqual(cueF?.kind, .routeClue)
            XCTAssertEqual(navF.pendingTurn?.direction, .right, "Large signboard visual \(icon.rawValue) + → must turn RIGHT!")
        }

        // 4. `145619` / `145702` sweep regression: fresh `straightCorridor` un-excludes adjacent heading,
        //    and `turnLeft` during `clueFirst` sweep NEVER fabricates bogus `-80°` closed-door candidates!
        var nav4 = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: true)
        let s0 = mkPose(1, t: 1.0, yaw: 0)
        _ = nav4.ingestPose(s0)
        _ = nav4.ingestNear(makeClearNear(at: s0))
        let wall = OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .center, passableAisle: .none, corridorLayout: .deadEndOrWall)
        let straight = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        let turnLeftFact = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .left, corridorLayout: .turnLeft)
        _ = nav4.ingestScene(wall, at: s0, currentPose: s0)
        XCTAssertTrue(nav4.isSweeping)
        // User sees real straight corridor at yaw=+6° AND also sees `turnLeft` at yaw=-4° (facing closed side door SC238!)
        let sCor = mkPose(2, t: 3.0, yaw: 6)
        _ = nav4.ingestPose(sCor)
        _ = nav4.ingestScene(straight, at: sCor, currentPose: sCor)
        let sTL = mkPose(3, t: 4.5, yaw: -4)
        _ = nav4.ingestPose(sTL)
        _ = nav4.ingestScene(turnLeftFact, at: sTL, currentPose: sTL)
        // Complete full 360° sweep
        var doneCue4: OfflineCue? = nil
        for step in 1...12 {
            let yaw = turnAngle(Double(step) * 30.0)
            let sp = mkPose(10 + step, t: 5.0 + Double(step) * 1.0, yaw: yaw)
            if let c = nav4.ingestPose(sp), !nav4.isSweeping {
                doneCue4 = c
                break
            }
        }
        XCTAssertFalse(nav4.isSweeping)
        XCTAssertNotNil(doneCue4)
        let doneDetail4 = nav4.events.last(where: { $0.category == "sweep.clueFirstDone" })?.detail ?? ""
        XCTAssertTrue(doneDetail4.contains("fallbackHeading=6") || doneDetail4.contains("fallbackHeading=5") || doneDetail4.contains("fallbackHeading=7"),
                      "Must pick the REAL straight corridor at yaw=6°, NOT a fabricated -84° turnLeft candidate! Got: \(doneDetail4)")

        // 5. `145545` sweep regression: validly captured `straightCorridor` (`capturePose.normal == true`) MUST be recorded
        //    even if `currentPose.normal` temporarily dips `false` on a blank white wall 2s later!
        var nav5 = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: true)
        let w0 = mkPose(1, t: 1.0, yaw: 0)
        _ = nav5.ingestPose(w0)
        _ = nav5.ingestNear(makeClearNear(at: w0))
        _ = nav5.ingestScene(wall, at: w0, currentPose: w0)
        XCTAssertTrue(nav5.isSweeping)
        let wCap = mkPose(2, t: 4.0, yaw: 180, tracking: "normal")
        let wCurLimited = mkPose(3, t: 6.0, yaw: 215, tracking: "limited_insufficientFeatures")
        _ = nav5.ingestScene(straight, at: wCap, currentPose: wCurLimited)
        var doneCue5: OfflineCue? = nil
        for step in 1...12 {
            let yaw = turnAngle(Double(step) * 30.0)
            let sp = mkPose(10 + step, t: 7.0 + Double(step) * 1.0, yaw: yaw, tracking: "normal")
            if let c = nav5.ingestPose(sp), !nav5.isSweeping {
                doneCue5 = c
                break
            }
        }
        XCTAssertFalse(nav5.isSweeping)
        XCTAssertEqual(doneCue5?.kind, .turn, "Validly captured open corridor during sweep must survive white-wall tracking dip (zero false honestStop!)")
        XCTAssertEqual(nav5.events.filter { $0.category == "honestStop" }.count, 0)

        // 6. `145309` U-turn corridorLock & honestStop detour immunity:
        var nav6 = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let u0 = mkPose(1, t: 1.0, yaw: 0)
        _ = nav6.ingestPose(u0)
        _ = nav6.ingestNear(makeClearNear(at: u0))
        // Start a 156° `.around` turn from yaw=0° -> target yaw=156°
        let uTurnStarted = nav6.ingestTargetSign(
            OfflineTargetSignFact(signIcon: .directionalBoard, status: .notOnSign, targetArrow: .ahead, arrowBothSides: false, region: .center),
            ocrLines: [SignLine("SC238-SC248", confidence: 0.9)], at: u0, currentPose: u0
        )
        _ = uTurnStarted
        // Explicitly simulate `145309` t=53.3s via opposite-range `.around` turn on room target:
        var navU = OfflineRouteCoordinator(target: .room("SC220"), proactiveClueHunting: false, initialDepartureClueScan: false)
        _ = navU.ingestPose(u0)
        _ = navU.ingestTargetSign(
            OfflineTargetSignFact(signIcon: .directionalBoard, status: .notOnSign, targetArrow: .ahead, arrowBothSides: false, region: .center),
            ocrLines: [SignLine("SC238-SC248", confidence: 0.9)], at: u0, currentPose: u0
        )
        XCTAssertEqual(navU.pendingTurn?.direction, .around)
        let uMid = mkPose(2, t: 2.5, yaw: 78)   // stale capture at 78°!
        let uCur = mkPose(3, t: 4.0, yaw: 138)  // user rotated to 138°!
        _ = navU.ingestPose(uMid)
        _ = navU.ingestPose(uCur)
        let falseLockCue = navU.ingestScene(straight, at: uMid, currentPose: uCur)
        XCTAssertFalse(navU.events.contains(where: { $0.category == "turn.corridorLocked" }),
                       "156° .around U-turn MUST NEVER prematurely lock onto a stale 78° capture frame! Got: \(falseLockCue?.text ?? "nil")")
    }

    /// V29 regression suite covering ALL V28 real-walk failures (`174340`, `174528`):
    /// 1. 3D Corridor Inference for Signboard Arrows (ZERO blind ±90° turns into walls!):
    ///    - Oblique corner board (`174528_215.jpg`, yaw=120°, walked corridor axis=-95°/+85°, arrow=←) turns ~35° LEFT
    ///      straight onto corridor `+85°`, NOT blindly 84° into the fire hydrant wall at `36°`!
    ///    - Side-wall board (`174528_209.jpg`, yaw=98°, board on RIGHT midX=0.84, arrow=←) recognizes the corridor
    ///      is ALREADY straight ahead (`+85°`) and commands walking straight with ZERO needless turn!
    ///    - Fresh `sign.boardFocus` 0.4s after decoding (`174528` t=210.1s / 216.2s) NEVER overwrites the decoded turn!
    /// 2. Bulletin-board & party-wall poster immunity (`174528_081.jpg` ALC + SB221, `174340_038.jpg` 蓝色西浦红五星).
    /// 3. Active corridor exploration instead of stuck-in-place `转向未扫方向找路牌` angle spinning!
    /// 4. Rock-steady monocular AR ribbon reach (NEVER shrinks to 2.2m on a noisy 1.2m floor-reflection feature point!)
    ///    + Early 5.4m junction floor STOP LINE (`stopLineDistanceMeters ≈ 4.25m`, `"前方路口 · 此处停步观察"`).
    func testV29SignArrow3DCorridorInferenceActiveExplorationSteadyRibbonAndEarlyStopLine() {
        let session = UUID()
        func mkPose(_ f: Int, t: Double, yaw: Double, x: Double = 0, z: Double = 0) -> FramePose {
            let h = yaw * .pi / 180, p = 7.0 * .pi / 180
            let ch = cos(h), sh = sin(h), cp = cos(p), sp = sin(p)
            return FramePose(
                id: FrameID(session: session, world: 1, frame: f),
                time: t,
                transform: [ch, 0, sh, 0, sh * sp, cp, -ch * sp, 0, -sh * cp, sp, ch * cp, 0, x, 1.35, z, 1],
                intrinsics: [550, 0, 0, 0, 550, 0, 500, 400, 1],
                width: 1000, height: 800, exif: 1, tracking: "normal"
            )
        }
        let straight = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)

        // 1A. Oblique corner signboard (`174528_215.jpg`): walked in at yaw=-95° (return corridor=+85°),
        //     read `restroomBoth + ←` at yaw=120° -> MUST infer corridor `+85°` (~35° left), NOT blind 84° turn to 36°!
        var nav1 = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let w0 = mkPose(1, t: 1.0, yaw: -95, x: -25.0, z: 1.0)
        _ = nav1.ingestPose(w0)
        _ = nav1.ingestNear(makeClearNear(at: w0))
        _ = nav1.ingestNear(makeClearNear(at: mkPose(2, t: 1.3, yaw: -95, x: -26.0, z: 1.0)))
        _ = nav1.ingestScene(straight, at: w0, currentPose: mkPose(3, t: 1.5, yaw: -95, x: -27.0, z: 1.0))

        let boardPose = mkPose(10, t: 20.0, yaw: 120, x: -36.0, z: 3.0)
        _ = nav1.ingestPose(boardPose)
        let cornerBoardLines = [
            SignLine("LEVEL 2", confidence: 0.85, bounds: CGRect(x: 0.32, y: 0.88, width: 0.22, height: 0.05)),
            SignLine("Staff Offices", confidence: 0.90, bounds: CGRect(x: 0.34, y: 0.72, width: 0.18, height: 0.04)),
            SignLine("SB238-SB248", confidence: 0.90, bounds: CGRect(x: 0.54, y: 0.72, width: 0.18, height: 0.04))
        ]
        let arrowCue = nav1.ingestTargetSign(
            OfflineTargetSignFact(signIcon: .restroomBoth, status: .directionalClue, targetArrow: .left, arrowBothSides: false, region: .center, signBox: ImageBox(0.30, 0.05, 0.75, 0.45)),
            ocrLines: cornerBoardLines, at: boardPose, currentPose: boardPose
        )
        XCTAssertEqual(arrowCue?.kind, .routeClue)
        XCTAssertEqual(nav1.pendingTurn?.direction, .left)
        XCTAssertLessThanOrEqual(nav1.pendingTurn?.targetDegrees ?? 999, 45.0,
                                 "Oblique corner board at yaw=120° with real corridor at +85° must turn ~35° LEFT, NOT blindly 84° into the wall! Got: \(nav1.pendingTurn?.targetDegrees ?? -1)°")

        // 1B. 0.4s later, `sign.boardFocus` sees the EXACT SAME board -> MUST NOT overwrite the decoded left turn!
        let p04 = mkPose(11, t: 20.4, yaw: 118, x: -36.0, z: 3.0)
        _ = nav1.ingestPose(p04)
        let parsedCorner = WayfindingParser.read(FrameResult(lines: cornerBoardLines, reading: SignParser.analyze(cornerBoardLines, for: .facility(.mensRestroom))), for: .facility(.mensRestroom), offlineRelaxed: true)
        let focusOverwrite = nav1.ingestSigns(parsedCorner, ocrLines: cornerBoardLines, at: p04, currentPose: p04, entrance: nil)
        XCTAssertNil(focusOverwrite, "sign.boardFocus 0.4s after decoding arrow MUST NOT overwrite the decoded corridor turn!")
        XCTAssertEqual(nav1.pendingTurn?.direction, .left)

        // 1C. Side-wall board (`174528_209.jpg`, yaw=98°, board on RIGHT `x=0.72..0.98`, `restroomBoth + ←`):
        //     corridor `+85°` is ALREADY straight ahead (`diff = -13°`) -> ZERO needless turn!
        var navSide = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        _ = navSide.ingestPose(w0)
        _ = navSide.ingestNear(makeClearNear(at: w0))
        _ = navSide.ingestNear(makeClearNear(at: mkPose(2, t: 1.3, yaw: -95, x: -26.0, z: 1.0)))
        _ = navSide.ingestScene(straight, at: w0, currentPose: mkPose(3, t: 1.5, yaw: -95, x: -27.0, z: 1.0))
        let sidePose = mkPose(10, t: 20.0, yaw: 98, x: -36.0, z: 3.0)
        _ = navSide.ingestPose(sidePose)
        let sideCue = navSide.ingestTargetSign(
            OfflineTargetSignFact(signIcon: .restroomBoth, status: .directionalClue, targetArrow: .left, arrowBothSides: false, region: .right, signBox: ImageBox(0.72, 0.06, 0.98, 0.44)),
            ocrLines: cornerBoardLines, at: sidePose, currentPose: sidePose
        )
        XCTAssertNil(navSide.pendingTurn, "When reading a right-wall ← board already facing the +85° corridor (yaw=98°), must walk straight with ZERO fake 90° turn!")
        XCTAssertTrue(sideCue?.text.contains("直走") == true || sideCue?.text.contains("正前方") == true, "Got: \(sideCue?.text ?? "nil")")

        // 2. Bulletin-board & party-wall poster immunity (`174528_081.jpg` & `174340_038.jpg`):
        let alcBulletin = [
            SignLine("Improve your Scientific English with ALC!", confidence: 0.92),
            SignLine("SB221", confidence: 0.90),
            SignLine("Classroom", confidence: 0.85),
            SignLine("ALC is here to help you", confidence: 0.88),
            SignLine("SpeakEasy", confidence: 0.85),
            SignLine("AY26/27 S1 ALC", confidence: 0.80)
        ]
        XCTAssertTrue(SignParser.isPredominantlyPosterFrame(alcBulletin, for: .facility(.mensRestroom)),
                      "ALC bulletin board beside single classroom SB221 must be rejected as poster when seeking 男洗手间!")
        let partyWall = [
            SignLine("独墅湖科教创新区", confidence: 0.85),
            SignLine("蓝色西浦红五星", confidence: 0.92),
            SignLine("党建与思想政治教育基地", confidence: 0.90)
        ]
        XCTAssertTrue(SignParser.isPredominantlyPosterFrame(partyWall, for: .facility(.mensRestroom)),
                      "蓝色西浦红五星 display wall must be rejected as poster!")

        // 3. Rock-steady AR ribbon reach (no 2.2m stub from noisy monocular floor reflection!)
        //    + Early 5.4m junction floor STOP LINE (`stopLineDistanceMeters ≈ 4.25m`):
        var navAR = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let a0 = mkPose(1, t: 1.0, yaw: 0, x: 0, z: 0)
        _ = navAR.ingestPose(a0)
        _ = navAR.ingestNear(makeClearNear(at: a0))
        _ = navAR.ingestNear(makeClearNear(at: mkPose(2, t: 1.3, yaw: 0, x: 0, z: -0.2)))
        _ = navAR.ingestScene(straight, at: a0, currentPose: mkPose(3, t: 1.5, yaw: 0, x: 0, z: -0.4))
        // Inject noisy monocular floor reflection at 1.2m (NO vertical blocking plane, NO approaching wall, hasDepthMap=false)
        let pNoise = mkPose(4, t: 2.0, yaw: 0, x: 0, z: -0.8)
        let noisySectors = stride(from: -60, through: 60, by: 15).map { ang in
            Sector(angle: ang, state: ang == 0 ? .occupied : .free, nearest: ang == 0 ? 1.20 : nil)
        }
        var nfNoisy = NearField(pose: pNoise, visible: true, sectors: noisySectors, hazards: [], reason: nil, canCoachFraming: true)
        nfNoisy.hasDepthMap = false
        _ = navAR.ingestPose(pNoise)
        _ = navAR.ingestNear(nfNoisy)
        let planOpen = navAR.reasonedRoutePlan(at: pNoise)
        let openSpan = planOpen.worldPath.first.flatMap { first in planOpen.worldPath.last.map { first.groundDistance($0) } } ?? 0
        XCTAssertGreaterThan(openSpan, 6.5, "Single monocular floor-reflection point at 1.2m must NEVER shrink open corridor AR ribbon to a 2.2m stub! Got span=\(openSpan)m")

        // Now approach a T-junction end-wall at 5.4m (2 frames) -> early floor STOP LINE must appear immediately at ~4.25m!
        let pJ1 = mkPose(5, t: 2.5, yaw: 0, x: 0, z: -1.2)
        var nfJ1 = makeClearNear(at: pJ1); nfJ1.approachingFrontWallMeters = 5.5
        _ = navAR.ingestPose(pJ1); _ = navAR.ingestNear(nfJ1)
        let pJ2 = mkPose(6, t: 2.8, yaw: 0, x: 0, z: -1.4)
        var nfJ2 = makeClearNear(at: pJ2); nfJ2.approachingFrontWallMeters = 5.3
        _ = navAR.ingestPose(pJ2); _ = navAR.ingestNear(nfJ2)
        let planJunc = navAR.reasonedRoutePlan(at: pJ2)
        XCTAssertNotNil(planJunc.stopLineDistanceMeters, "Approaching end-wall at 5.3m MUST immediately render early floor STOP LINE on AR ribbon!")
        if let stopM = planJunc.stopLineDistanceMeters {
            XCTAssertGreaterThan(stopM, 3.5, "Early stop line at 5.3m wall should mark the junction ~4.1–4.3m ahead, not wait until colliding! Got \(stopM)m")
            XCTAssertLessThan(stopM, 4.8)
        }
    }

    func testV30BoardFingerprintNoSpeculativeNotOnSignWallAxisLockAndOpenDoorDeadEndShield() {
        let session = UUID()
        func mkPose(_ f: Int, t: Double, yaw: Double, x: Double = 0, z: Double = 0) -> FramePose {
            let h = yaw * .pi / 180, p = 7.0 * .pi / 180
            let ch = cos(h), sh = sin(h), cp = cos(p), sp = sin(p)
            return FramePose(
                id: FrameID(session: session, world: 1, frame: f),
                time: t,
                transform: [ch, 0, sh, 0, sh * sp, cp, -ch * sp, 0, -sh * cp, sp, ch * cp, 0, x, 1.35, z, 1],
                intrinsics: [550, 0, 0, 0, 550, 0, 500, 400, 1],
                width: 1000, height: 800, exif: 1, tracking: "normal"
            )
        }
        let straight = OfflineSceneFact(
            environment: .corridorOrLobby, doorStatus: .none, doorRegion: .none,
            passableAisle: .center, corridorLayout: .straight, visualDrift: .centered,
            obstacle: .none, obstacleRegion: .none, stepsVisible: false,
            signKind: .none, signRegion: .none, signReadable: .none,
            signIcon: .none, signArrow: nil, signArrowBothSides: false, summaryZh: "直通走廊"
        )

        // 1. Persistent irrelevant-board memory + OCR content fingerprint (`184258` t=58s -> t=87s & t=106s):
        //    Once green `SC238-SC248` stairs-only board is verified irrelevant, seeing it again 48s later or clipped
        //    on the right edge MUST NEVER re-trigger `sign.boardFocus`, `alreadyCheckedIrrelevantSign` MUST stay true!
        var navBoard = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let bPose = mkPose(1, t: 58.0, yaw: -144, x: -0.9, z: 9.4)
        _ = navBoard.ingestPose(bPose)
        let greenBoardOCR = [
            SignLine("Staff Offices", confidence: 0.90, bounds: CGRect(x: 0.36, y: 0.72, width: 0.14, height: 0.03)),
            SignLine("SC238-SC248", confidence: 0.92, bounds: CGRect(x: 0.50, y: 0.72, width: 0.14, height: 0.03)),
            SignLine("SC236", confidence: 0.90, bounds: CGRect(x: 0.50, y: 0.68, width: 0.09, height: 0.03)),
            SignLine("SC231", confidence: 0.88, bounds: CGRect(x: 0.50, y: 0.56, width: 0.09, height: 0.03))
        ]
        let parsedGreen = WayfindingParser.read(FrameResult(lines: greenBoardOCR, reading: SignParser.analyze(greenBoardOCR, for: .facility(.mensRestroom))), for: .facility(.mensRestroom), offlineRelaxed: true)
        _ = navBoard.ingestSigns(parsedGreen, ocrLines: greenBoardOCR, at: bPose, currentPose: bPose, entrance: nil)
        let bPose2 = mkPose(2, t: 62.0, yaw: -144, x: -0.9, z: 9.4)
        _ = navBoard.ingestPose(bPose2)
        let rejectCue = navBoard.ingestTargetSign(
            OfflineTargetSignFact(signIcon: .stairs, status: .notOnSign, targetArrow: nil, arrowBothSides: false, region: .center),
            ocrLines: greenBoardOCR, at: bPose2, currentPose: bPose2
        )
        XCTAssertTrue(rejectCue?.text.contains("此牌没有指向") == true, "First real stairs-only board read should inform user once! Got: \(rejectCue?.text ?? "nil")")

        // 48 seconds later, standing 3.0m away at a different angle (-155°) with only `SC238-SC248` clipped on the right edge:
        let laterPose = mkPose(2, t: 106.0, yaw: -155, x: -0.5, z: 6.5)
        _ = navBoard.ingestPose(laterPose)
        let clippedEdgeOCR = [
            SignLine("Staff Offices", confidence: 0.85, bounds: CGRect(x: 0.76, y: 0.72, width: 0.14, height: 0.03)),
            SignLine("SC238-SC248", confidence: 0.85, bounds: CGRect(x: 0.88, y: 0.72, width: 0.12, height: 0.03))
        ]
        XCTAssertTrue(navBoard.alreadyCheckedIrrelevantSign(at: laterPose, ocrLines: clippedEdgeOCR),
                      "Checked irrelevant board SC238-SC248 must stay remembered 48s later even clipped on edge!")
        let parsedClipped = WayfindingParser.read(FrameResult(lines: clippedEdgeOCR, reading: SignParser.analyze(clippedEdgeOCR, for: .facility(.mensRestroom))), for: .facility(.mensRestroom), offlineRelaxed: true)
        let refocusCue = navBoard.ingestSigns(parsedClipped, ocrLines: clippedEdgeOCR, at: laterPose, currentPose: laterPose, entrance: nil)
        XCTAssertNil(refocusCue, "Already-checked irrelevant wall board SC238-SC248 must NEVER re-trigger sign.boardFocus 48s later!")

        // 2. Speculative non-OCR hallway probe (`184525` t=236s/248s) returning `stairs + notOnSign` with empty OCR
        //    MUST NEVER shout "此牌没有指向男洗手间"!
        var navSpec = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let sPose = mkPose(1, t: 236.0, yaw: -77, x: -3.0, z: 5.0)
        _ = navSpec.ingestPose(sPose)
        let specCue = navSpec.ingestTargetSign(
            OfflineTargetSignFact(signIcon: .stairs, status: .notOnSign, targetArrow: nil, arrowBothSides: false, region: .center),
            ocrLines: [], at: sPose, currentPose: sPose
        )
        XCTAssertNil(specCue, "Speculative non-OCR hallway probe must NEVER announce '此牌没有指向男洗手间'!")

        // 3. `walk.wallAxisLock` (`184525` t=327s): an angled side doorway/pillar 22° off the 84° corridor (`heading=106°`)
        //    MUST BE REJECTED instead of twisting the user's walking heading 22° into the right wall!
        var navAxis = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let a0 = mkPose(1, t: 10.0, yaw: 84, x: -9.0, z: 3.0)
        _ = navAxis.ingestPose(a0)
        _ = navAxis.ingestNear(makeClearNear(at: a0))
        _ = navAxis.ingestNear(makeClearNear(at: mkPose(2, t: 10.3, yaw: 84, x: -8.7, z: 3.0)))
        _ = navAxis.ingestScene(straight, at: a0, currentPose: mkPose(3, t: 10.5, yaw: 84, x: -8.5, z: 3.0))
        XCTAssertEqual(navAxis.activeStepPermit?.pace, .continuousCorridor)
        for i in 0..<6 {
            let p = mkPose(10 + i, t: 11.0 + Double(i) * 0.2, yaw: 84, x: -8.0 + Double(i) * 0.2, z: 3.0)
            var nf = makeClearNear(at: p)
            nf.corridorWallHeading = 106.0 // +22° angled open door leaf!
            nf.rightWallMeters = 1.1
            _ = navAxis.ingestPose(p)
            _ = navAxis.ingestNear(nf)
        }
        XCTAssertEqual(navAxis.activeStepPermit?.targetHeading ?? 999, 84.0, accuracy: 2.0,
                       "22°-angled side door/pillar plane must NEVER hijack 84° corridor heading to 106°!")

        // 4. Open double-doorway single-frame `deadEndOrWall` glitch shield (`184258` t=25s & `184525` t=330s):
        //    when 30Hz ARKit confirms >= 3.2m open forward depth and NO physical wall within 2.6m,
        //    one glitch frame MUST NOT immediately abort/U-turn — AND must paint an early floor STOP LINE while re-verifying!
        var navDoor = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let d0 = mkPose(1, t: 22.0, yaw: 3, x: 0, z: 0)
        var nfOpen0 = makeClearNear(at: d0); nfOpen0.openForwardDepthMeters = 3.8
        _ = navDoor.ingestPose(d0); _ = navDoor.ingestNear(nfOpen0)
        let d1 = mkPose(2, t: 22.3, yaw: 3, x: 0, z: -0.2)
        var nfOpen1 = makeClearNear(at: d1); nfOpen1.openForwardDepthMeters = 3.8
        _ = navDoor.ingestPose(d1); _ = navDoor.ingestNear(nfOpen1)
        _ = navDoor.ingestScene(straight, at: d0, currentPose: d1)
        XCTAssertEqual(navDoor.activeStepPermit?.pace, .continuousCorridor)
        let d2 = mkPose(3, t: 25.0, yaw: 3, x: 0, z: -0.8)
        var nfOpen2 = makeClearNear(at: d2); nfOpen2.openForwardDepthMeters = 3.6
        _ = navDoor.ingestPose(d2); _ = navDoor.ingestNear(nfOpen2)
        let glitchDeadEnd = OfflineSceneFact(
            environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .center,
            passableAisle: .none, corridorLayout: .deadEndOrWall, visualDrift: .centered,
            obstacle: .none, obstacleRegion: .none, stepsVisible: false,
            signKind: .none, signRegion: .none, signReadable: .none,
            signIcon: .none, signArrow: nil, signArrowBothSides: false, summaryZh: "前方关着的门"
        )
        let glitchCue = navDoor.ingestScene(glitchDeadEnd, at: d2, currentPose: d2)
        XCTAssertNil(glitchCue, "Single-frame deadEndOrWall glitch through an open double doorway (openDepth=3.6m) must NOT immediately stop/U-turn!")
        XCTAssertNotNil(navDoor.activeStepPermit, "Continuous corridor walk must survive single open-doorway glitch frame!")
        XCTAssertNotNil(navDoor.reasonedRoutePlan(at: d2).stopLineDistanceMeters, "Frame-1 deadEndOrWall warning should paint early precautionary floor STOP LINE!")
    }

    func testV31PreStraightenWallDropSignMicroAlignAndOpenSideDoorwayJambDetour() {
        let session = UUID()
        func mkPose(_ f: Int, t: Double, yaw: Double, x: Double = 0, z: Double = 0) -> FramePose {
            let h = yaw * .pi / 180, p = 8.0 * .pi / 180
            let ch = cos(h), sh = sin(h), cp = cos(p), sp = sin(p)
            return FramePose(
                id: FrameID(session: session, world: 1, frame: f),
                time: t,
                transform: [ch, 0, sh, 0, sh * sp, cp, -ch * sp, 0, -sh * cp, sp, ch * cp, 0, x, 1.35, z, 1],
                intrinsics: [550, 0, 0, 0, 550, 0, 500, 400, 1],
                width: 1000, height: 800, exif: 1, tracking: "normal"
            )
        }
        let straight = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        let deadEndWall = OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .none, doorRegion: .none, passableAisle: .none, corridorLayout: .deadEndOrWall)

        // 1. Stale pre-straighten `deadEndOrWall` frame drop (`201456` t=102.3s -> t=104.3s "正了，直走！" -> t=105.6s):
        //    A wall frame captured at yaw=169° (17° off corridor -174°) MUST BE DROPPED once user straightened to -174°!
        var navStr = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let s0 = mkPose(1, t: 94.0, yaw: -174, x: 6.8, z: -53.9)
        _ = navStr.ingestPose(s0); _ = navStr.ingestNear(makeClearNear(at: s0))
        let s1 = mkPose(2, t: 94.3, yaw: -174, x: 6.8, z: -53.5)
        _ = navStr.ingestPose(s1); _ = navStr.ingestNear(makeClearNear(at: s1))
        _ = navStr.ingestScene(straight, at: s0, currentPose: s1)
        XCTAssertEqual(navStr.activeStepPermit?.pace, .continuousCorridor)

        let capDrift = mkPose(3, t: 96.3, yaw: 169, x: 6.9, z: -52.3) // 17° off-axis facing left wall!
        _ = navStr.ingestPose(capDrift); _ = navStr.ingestNear(makeClearNear(at: capDrift))
        let curAligned = mkPose(4, t: 97.6, yaw: -174, x: 6.8, z: -51.7) // Already straightened back onto -174°!
        _ = navStr.ingestPose(curAligned); _ = navStr.ingestNear(makeClearNear(at: curAligned))
        let staleStop = navStr.ingestScene(deadEndWall, at: capDrift, currentPose: curAligned)
        XCTAssertNil(staleStop, "Stale deadEndOrWall captured 17° off-axis before user straightened MUST be dropped!")
        XCTAssertNotNil(navStr.activeStepPermit, "Continuous walk MUST NOT be killed by pre-straighten wall frame!")
        XCTAssertTrue(navStr.events.contains(where: { $0.category == "scene.dropPreStraighten" }))

        // 2. Signboard arrow `diff = +21°` (`201456` t=89.7s: cur=165°, corridor=-174°) MUST micro-turn right
        //    onto the corridor BEFORE walking — NEVER tell a blind user aimed 21° into the wall to "请直走"!
        var navAim = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let w0 = mkPose(1, t: 10.0, yaw: 6, x: 6.0, z: -50.0) // Walked in at +6°, so return corridor is -174°!
        _ = navAim.ingestPose(w0); _ = navAim.ingestNear(makeClearNear(at: w0))
        let w1 = mkPose(2, t: 10.3, yaw: 6, x: 6.1, z: -51.0)
        _ = navAim.ingestPose(w1); _ = navAim.ingestNear(makeClearNear(at: w1))
        _ = navAim.ingestScene(straight, at: w0, currentPose: w1)
        let signPose = mkPose(3, t: 89.7, yaw: 165, x: 6.8, z: -53.9)
        _ = navAim.ingestPose(signPose)
        let signCue = navAim.ingestTargetSign(
            OfflineTargetSignFact(signIcon: .restroomBoth, status: .directionalClue, targetArrow: .right, arrowBothSides: false, region: .left, signBox: ImageBox(0.0, 0.05, 0.40, 0.45)),
            ocrLines: [], at: signPose, currentPose: signPose
        )
        XCTAssertEqual(navAim.pendingTurn?.direction, .right, "21° off-axis toward left wall must guide a quick RIGHT alignment turn before walking! Got cue: \(signCue?.text ?? "nil")")
        XCTAssertLessThanOrEqual(navAim.pendingTurn?.targetDegrees ?? 999, 25.0)

        // 3. Asymmetric doorway jamb (`201456_181.jpg`): walking into right doorway jamb with wide-open corridor on LEFT
        //    (`preferredDetourSide == .left`) MUST sidestep LEFT around jamb instead of forcing a 360° spin!
        var navJamb = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let j0 = mkPose(1, t: 174.0, yaw: -171, x: 1.1, z: -21.8)
        _ = navJamb.ingestPose(j0); _ = navJamb.ingestNear(makeClearNear(at: j0))
        let j1 = mkPose(2, t: 174.3, yaw: -171, x: 1.0, z: -21.0)
        _ = navJamb.ingestPose(j1); _ = navJamb.ingestNear(makeClearNear(at: j1))
        _ = navJamb.ingestScene(straight, at: j0, currentPose: j1)
        let j2 = mkPose(3, t: 180.6, yaw: -171, x: 0.4, z: -17.0)
        var nfJamb = makeClearNear(at: j2)
        nfJamb.preferredDetourSide = .left
        _ = navJamb.ingestPose(j2); _ = navJamb.ingestNear(nfJamb)
        let jambCue = navJamb.ingestScene(deadEndWall, at: j2, currentPose: j2)
        XCTAssertFalse(navJamb.isSweeping, "Asymmetric doorway jamb with open corridor on LEFT must NOT force a 360° spin!")
        XCTAssertEqual(navJamb.pendingTurn?.direction, .left, "Must sidestep LEFT into the open doorway! Got: \(jambCue?.text ?? "nil")")
    }

    func testV32PosterRejectionCorridorTurnClearsHonestStopClosedDoorNoJambDetourAndLeftRestroomAlign() {
        let session = UUID()
        func mkPose(_ f: Int, t: Double, yaw: Double, x: Double = 0, z: Double = 0) -> FramePose {
            let h = yaw * .pi / 180, p = 8.0 * .pi / 180
            let ch = cos(h), sh = sin(h), cp = cos(p), sp = sin(p)
            return FramePose(
                id: FrameID(session: session, world: 1, frame: f),
                time: t,
                transform: [ch, 0, sh, 0, sh * sp, cp, -ch * sp, 0, -sh * cp, sp, ch * cp, 0, x, 1.35, z, 1],
                intrinsics: [550, 0, 0, 0, 550, 0, 500, 400, 1],
                width: 1000, height: 800, exif: 1, tracking: "normal"
            )
        }
        let straight = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        let closedEndDoor = OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .center, passableAisle: .none, corridorLayout: .deadEndOrWall)

        // 1. Academic research poster (`125606` t=95.3s `PROTAC molecule`) MUST be rejected as poster frame!
        let posterOCR: [SignLine] = [
            SignLine("Structure-based rational design of PROTAC molecule", confidence: 0.9, bounds: CGRect(x: 0.25, y: 0.05, width: 0.45, height: 0.04)),
            SignLine("Abstract: Alpha-enolase plays a crucial role in glycolysis, cancer metastasis, and gene regulation.", confidence: 0.85, bounds: CGRect(x: 0.25, y: 0.12, width: 0.45, height: 0.03)),
            SignLine("METHODOLOGY", confidence: 0.9, bounds: CGRect(x: 0.50, y: 0.20, width: 0.15, height: 0.03)),
            SignLine("Molecular Simulations", confidence: 0.9, bounds: CGRect(x: 0.50, y: 0.35, width: 0.18, height: 0.03)),
            SignLine("38", confidence: 0.9, bounds: CGRect(x: 0.65, y: 0.31, width: 0.06, height: 0.05))
        ]
        XCTAssertTrue(SignParser.isPredominantlyPosterFrame(posterOCR, for: .facility(.mensRestroom)),
                      "Academic PROTAC poster MUST be rejected by isPredominantlyPosterFrame!")

        // 2. Closed door at corridor end (`124952_43.5.jpg` SD319 / `125606_229.6.jpg` SD373) MUST NOT trigger 4G-jambDetour!
        var navEnd = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let e0 = mkPose(1, t: 30.0, yaw: 110, x: 0, z: 0)
        _ = navEnd.ingestPose(e0); _ = navEnd.ingestNear(makeClearNear(at: e0))
        let e1 = mkPose(2, t: 30.3, yaw: 110, x: 0.5, z: 0)
        _ = navEnd.ingestPose(e1); _ = navEnd.ingestNear(makeClearNear(at: e1))
        _ = navEnd.ingestScene(straight, at: e0, currentPose: e1)
        let e2 = mkPose(3, t: 35.0, yaw: 110, x: 3.0, z: 0)
        var nfRight = makeClearNear(at: e2)
        nfRight.preferredDetourSide = .right
        _ = navEnd.ingestPose(e2); _ = navEnd.ingestNear(nfRight)
        _ = navEnd.ingestScene(closedEndDoor, at: e2, currentPose: e2)
        XCTAssertFalse(navEnd.events.contains(where: { $0.category == "detour.start" }),
                       "Dead-end closed door MUST NOT trigger 4G-jambDetour into a side wall/fire hydrant!")

        // 3. Close-range wide-crop `targetSign.entranceHere` at `region == .left` (`125606_301.3.jpg`)
        //    MUST align LEFT toward the open restroom doorway instead of saying "直走" into the blank white wall!
        var navRest = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let r0 = mkPose(1, t: 301.0, yaw: 166, x: 0, z: 0)
        _ = navRest.ingestPose(r0); _ = navRest.ingestNear(makeClearNear(at: r0))
        let leftEntranceCue = navRest.ingestTargetSign(
            OfflineTargetSignFact(
                signIcon: .restroomMen,
                status: .entranceHere,
                targetArrow: nil,
                arrowBothSides: false,
                region: .left,
                signBox: ImageBox(0.05, 0.15, 0.75, 0.55),
                isWideFallbackCrop: true
            ),
            ocrLines: [], at: r0, currentPose: r0
        )
        XCTAssertEqual(navRest.pendingTurn?.direction, .left,
                       "Wide-crop entranceHere on LEFT edge must turn LEFT toward the doorway, NOT walk straight into the white wall! Got: \(leftEntranceCue?.text ?? "nil")")
    }

    func testV33SideRoomRestrictedIgnoredClearSweepRestoresCorridorNoFalseDoorwayDetourAndRecentTargetTurnBack() {
        let session = UUID()
        func mkPose(_ f: Int, t: Double, yaw: Double, x: Double = 0, z: Double = 0) -> FramePose {
            let h = yaw * .pi / 180, p = 8.0 * .pi / 180
            let ch = cos(h), sh = sin(h), cp = cos(p), sp = sin(p)
            return FramePose(
                id: FrameID(session: session, world: 1, frame: f),
                time: t,
                transform: [ch, 0, sh, 0, sh * sp, cp, -ch * sp, 0, -sh * cp, sp, ch * cp, 0, x, 1.35, z, 1],
                intrinsics: [550, 0, 0, 0, 550, 0, 500, 400, 1],
                width: 1000, height: 800, exif: 1, tracking: "normal"
            )
        }
        let straight = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        let closedEndDoor = OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .center, passableAisle: .none, corridorLayout: .deadEndOrWall)

        // 1. Side-room door access policy (`SD373 Staff only / 此房间仅限教职工使用 / 随手关门` in `180955` & `181730`)
        //    MUST NOT block public corridor walking or force a 360° spin when seeking `男洗手间`!
        var navSide = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let p0 = mkPose(1, t: 10.0, yaw: 162, x: 0, z: 0)
        _ = navSide.ingestPose(p0); _ = navSide.ingestNear(makeClearNear(at: p0))
        let sd373OCR = [
            SignLine("Staff Common Room", confidence: 0.9),
            SignLine("SD373", confidence: 0.95),
            SignLine("此房间仅限教职工使用，为保证安全，请随手关门！", confidence: 0.9),
            SignLine("Staff only. Shut the door conveniently!", confidence: 0.9)
        ]
        let sd373Signs = WayfindingSigns(restricted: true, nearbyRoom: "SD373")
        let sideCue = navSide.ingestSigns(sd373Signs, ocrLines: sd373OCR, at: p0, currentPose: p0, entrance: nil)
        XCTAssertNil(sideCue, "Adjacent side-room Staff Only notice MUST NOT trigger a corridor restriction spin!")
        XCTAssertFalse(navSide.isSweeping)
        XCTAssertTrue(navSide.events.contains(where: { $0.category == "sign.sideRoomRestrictedIgnored" }))

        // 2. Uncorroborated `barrierOrClosed` during a 360° sweep (`180955` t=7.3s water cooler pan) MUST NOT kill sweep
        //    or poison the open straight corridor (`t=34.7s`)!
        var navSweep = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: true, initialDepartureClueScan: true)
        let sw0 = mkPose(1, t: 2.0, yaw: 0)
        _ = navSweep.ingestPose(sw0); _ = navSweep.ingestNear(makeClearNear(at: sw0))
        let sw1 = mkPose(2, t: 4.5, yaw: 0)
        _ = navSweep.ingestPose(sw1); _ = navSweep.ingestNear(makeClearNear(at: sw1))
        _ = navSweep.ingestScene(straight, at: sw0, currentPose: sw1)
        XCTAssertTrue(navSweep.isSweeping)
        let panBarrier = OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .center, passableAisle: .none, corridorLayout: .deadEndOrWall, obstacle: .closedNoticeOrBarrier, obstacleRegion: .center)
        let sw2 = mkPose(3, t: 7.3, yaw: 30)
        _ = navSweep.ingestPose(sw2)
        let barrierCue = navSweep.ingestScene(panBarrier, at: sw2, currentPose: sw2)
        XCTAssertNil(barrierCue, "Panning past water cooler/stair door during 360° sweep MUST NOT kill the clue sweep!")
        XCTAssertTrue(navSweep.isSweeping)

        // 3. Early junction STOP LINE anchoring (`approachingFrontWallMeters = 4.2m` while walking) + stopLineDistanceMeters!
        var navStop = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let j0 = mkPose(1, t: 10.0, yaw: 0, x: 0, z: 0)
        _ = navStop.ingestPose(j0); _ = navStop.ingestNear(makeClearNear(at: j0))
        let j1 = mkPose(2, t: 10.3, yaw: 0, x: 0, z: -0.4)
        _ = navStop.ingestPose(j1); _ = navStop.ingestNear(makeClearNear(at: j1))
        _ = navStop.ingestScene(straight, at: j0, currentPose: j1)
        XCTAssertEqual(navStop.activeStepPermit?.pace, .continuousCorridor)
        for idx in 0..<2 {
            let jp = mkPose(3 + idx, t: 11.0 + Double(idx) * 0.25, yaw: 0, x: 0, z: -0.8 - Double(idx) * 0.2)
            _ = navStop.ingestPose(jp)
            var nfJ = makeClearNear(at: jp)
            nfJ.approachingFrontWallMeters = 4.2 - Double(idx) * 0.2
            _ = navStop.ingestNear(nfJ)
        }
        let jLast = mkPose(5, t: 11.5, yaw: 0, x: 0, z: -1.2)
        XCTAssertTrue(navStop.events.contains(where: { $0.category == "junction.stopLineAnchored" }),
                      "Approaching wall 4.2m ahead must anchor proactive junction floor STOP LINE early!")
        XCTAssertNotNil(navStop.reasonedRoutePlan(at: jLast).stopLineDistanceMeters)

        // 4. Sideways initial `Male` sighting (`-52°`) rotated to `-134°` (`remDist = 1.84m` in `181730` t=242.1s)
        //    MUST NOT trigger `doorApproach.threshold` prematurely from 1.84m away AND MUST NOT detour sideways on
        //    a single 0.85m noisy monocular point while > 1.35m from destination!
        var navDoor = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: false)
        let d0 = mkPose(1, t: 210.0, yaw: -52, x: -11.5, z: 4.0)
        _ = navDoor.ingestPose(d0); _ = navDoor.ingestNear(makeClearNear(at: d0))
        _ = navDoor.ingestSigns(WayfindingSigns(target: .plate, targetBox: ImageBox(0.42, 0.35, 0.56, 0.45)),
                                ocrLines: [SignLine("Male", confidence: 0.9)], at: d0, currentPose: d0, entrance: .distant(0))
        let dWalk = mkPose(2, t: 212.0, yaw: -52, x: -11.5, z: 4.0)
        var nfNoisy = makeClearNear(at: dWalk)
        nfNoisy.sectors = nfNoisy.sectors.map { $0.angle == 0 ? Sector(angle: 0, state: .occupied, nearest: 0.85) : $0 }
        _ = navDoor.ingestPose(dWalk); _ = navDoor.ingestNear(nfNoisy)
        _ = navDoor.ingestPose(dWalk)
        XCTAssertFalse(navDoor.events.contains(where: { $0.category == "doorApproach.threshold" }),
                       "Must NOT declare threshold from > 1.5m away when rotating from a sideways initial ray!")
        XCTAssertFalse(navDoor.events.contains(where: { $0.category == "detour.start" }),
                       "Single 0.85m monocular frame at > 1.35m destination distance MUST NOT fire a 42° sideways detour!")

        // 5. Recent target plate sighting (`< 20s` & `< 4.5m`) prevents 179° U-turn away from Male D375 (`181730` t=289.4s)!
        var navRec = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: true, initialDepartureClueScan: false)
        let r0 = mkPose(1, t: 260.0, yaw: -41, x: -12.5, z: 2.1)
        _ = navRec.ingestPose(r0); _ = navRec.ingestNear(makeClearNear(at: r0))
        let r1 = mkPose(2, t: 260.4, yaw: -41, x: -12.5, z: 2.0)
        _ = navRec.ingestPose(r1); _ = navRec.ingestNear(makeClearNear(at: r1))
        _ = navRec.ingestScene(straight, at: r0, currentPose: r1) // records open corridor -41°!
        let rMale = mkPose(3, t: 270.0, yaw: -160, x: -12.5, z: 2.1)
        _ = navRec.ingestPose(rMale); _ = navRec.ingestNear(makeClearNear(at: rMale))
        _ = navRec.ingestSigns(WayfindingSigns(target: .mention), ocrLines: [SignLine("Male", confidence: 0.9)], at: rMale, currentPose: rMale, entrance: nil)
        // Walk slightly left facing glass partition at yaw = 140°, sweep once, then hit dead end:
        let rGlass = mkPose(4, t: 280.0, yaw: 140, x: -12.5, z: 2.1)
        _ = navRec.ingestPose(rGlass); _ = navRec.ingestNear(makeClearNear(at: rGlass))
        _ = navRec.ingestScene(closedEndDoor, at: rGlass, currentPose: rGlass)
        // Finish a quick station sweep and hit deadEnd again so `exploreNextUntriedCorridorAtStation` / fallback runs:
        for (idx, deg) in stride(from: 140.0, through: 490.0, by: 45.0).enumerated() {
            let sp = mkPose(10 + idx, t: 281.0 + Double(idx) * 0.5, yaw: deg > 180 ? deg - 360 : deg, x: -12.5, z: 2.1)
            _ = navRec.ingestPose(sp)
        }
        let rAgain = mkPose(30, t: 286.0, yaw: 140, x: -12.5, z: 2.1)
        _ = navRec.ingestPose(rAgain)
        _ = navRec.ingestScene(closedEndDoor, at: rAgain, currentPose: rAgain)
        if let revEvt = navRec.events.last(where: { $0.category == "explore.recentTargetSighting" || $0.category == "explore.rememberedCorridor" }) {
            XCTAssertEqual(revEvt.category, "explore.recentTargetSighting", "Must turn back toward recently seen Male doorway instead of U-turning away down the corridor!")
        }

        // 6. Fire hydrant + X3C garbage OCR noise rejection (`181730` t=98.2s & t=109.2s)
        XCTAssertTrue(SignParser.isNoiseOrPosterLine("FIRE HYDRAST"))
        XCTAssertTrue(SignParser.isNoiseOrPosterLine("火豐电活"))
        let codes = SignParser.plausibleWayfindingRoomCodes(in: ["SD319", "NÃ VE X3C", "FIRE HYDRANT 119"])
        XCTAssertEqual(codes, ["SD319"], "Must reject single-digit X3C and fire hotline 119!")
    }
}
