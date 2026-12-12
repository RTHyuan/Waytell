import XCTest
@testable import PathSenseCore

/// Dedicated end-to-end real-time speech arbitration & responsiveness test suite.
/// Verifies BOTH timely preemption (fresh actions NEVER wait behind stale filler!) AND
/// strict safety-alert protection (Tier 4 stops/warnings are NEVER chopped by lower-tier chatter!).
final class SpeechArbiterTests: XCTestCase {

    /// Realistic Mandarin TTS playback simulator modeling `Feedback`'s single speaking slot + single `pending` slot.
    private struct SimulatedFeedback {
        struct UtteranceRecord {
            let text: String
            let kind: OfflineCue.Kind
            let tier: Int
            let queuedAt: Double
            let startedAt: Double
            var endedAt: Double
            var chopped: Bool
            var interruptedByTier: Int?
        }

        private(set) var active: UtteranceRecord?
        private(set) var pending: (cue: OfflineCue, tier: Int, queuedAt: Double)?
        private(set) var history: [UtteranceRecord] = []
        private(set) var stopSpeakingCalls: Int = 0

        func isBusy(at now: Double) -> Bool {
            if let a = active, now < a.endedAt { return true }
            return false
        }

        static func duration(for text: String) -> Double {
            max(0.85, Double(text.count) * 0.19 + 0.25)
        }

        mutating func advance(to now: Double) {
            while let cur = active, now >= cur.endedAt {
                history.append(cur)
                active = nil
                if let next = pending {
                    pending = nil
                    let start = cur.endedAt
                    let dur = Self.duration(for: next.cue.text)
                    active = UtteranceRecord(
                        text: next.cue.text, kind: next.cue.kind, tier: next.tier,
                        queuedAt: next.queuedAt, startedAt: start, endedAt: start + dur,
                        chopped: false, interruptedByTier: nil
                    )
                }
            }
        }

        mutating func deliver(_ cue: OfflineCue, tier: Int, interrupt: Bool, at now: Double) {
            advance(to: now)
            if interrupt {
                if var cur = active {
                    stopSpeakingCalls += 1
                    cur.endedAt = now
                    cur.chopped = true
                    cur.interruptedByTier = tier
                    history.append(cur)
                    active = nil
                }
                pending = nil
            }
            if !interrupt, active != nil {
                pending = (cue, tier, now)
                return
            }
            let dur = Self.duration(for: cue.text)
            active = UtteranceRecord(
                text: cue.text, kind: cue.kind, tier: tier,
                queuedAt: now, startedAt: now, endedAt: now + dur,
                chopped: false, interruptedByTier: nil
            )
        }

        mutating func flush() {
            if let a = active {
                advance(to: a.endedAt + 20.0)
            }
        }
    }

    func testFreshTurnImmediatelyPreemptsStaleSweepPromptSoDirectionIsNeverLate() {
        var arbiter = OfflineSpeechArbiter()
        var speaker = SimulatedFeedback()

        let still = OfflineCue(kind: .inspect, text: "继续顺时针慢转一圈。", interrupt: false)
        let turnNow = OfflineCue(kind: .turn, text: "向右转对准走廊，已扫完一圈，到位叫停。", interrupt: false, haptic: nil)

        guard case .speak(let intr1, let tier1) = arbiter.decide(for: still, at: 20.0, isBusy: speaker.isBusy(at: 20.0)) else {
            return XCTFail("Expected sweep reminder to speak")
        }
        XCTAssertFalse(intr1, "Idle speech must NEVER trigger interrupt/cancelSpeech")
        speaker.deliver(still, tier: tier1, interrupt: intr1, at: 20.0)

        // 0.8s later a real corridor turn arrives: MUST interrupt stale sweep reminder IMMEDIATELY (0ms lag)!
        guard case .speak(let intr2, let tier2) = arbiter.decide(for: turnNow, at: 20.8, isBusy: speaker.isBusy(at: 20.8)) else {
            return XCTFail("Expected turn cue to speak")
        }
        XCTAssertTrue(intr2, "Fresh Tier 3 turn MUST immediately preempt stale sweep chatter so guidance is timely!")
        speaker.deliver(turnNow, tier: tier2, interrupt: intr2, at: 20.8)
        speaker.flush()

        let turnRec = speaker.history.last
        XCTAssertEqual(turnRec?.startedAt, 20.8, "Turn instruction must start with 0ms delay!")
    }

    func testAlignedStraightImmediatelyPreemptsOldSteeringButDriftNeverChopsAdvanceStep() {
        var arbiter = OfflineSpeechArbiter()
        var speaker = SimulatedFeedback()

        let walk = OfflineCue(kind: .advanceStep, text: "向前走，前方走廊畅通。", interrupt: false, haptic: nil)
        let drift = OfflineCue(kind: .status, text: "向左微调。", interrupt: false, haptic: nil)
        let aligned = OfflineCue(kind: .status, text: "正了，直走！", interrupt: false, haptic: "arrival")

        guard case .speak(let intrWalk, let tierWalk) = arbiter.decide(for: walk, at: 10.0, isBusy: speaker.isBusy(at: 10.0)) else {
            return XCTFail("Expected walk cue to speak")
        }
        speaker.deliver(walk, tier: tierWalk, interrupt: intrWalk, at: 10.0)

        // 0.8s later while walk cue is speaking, Tier 1 drift must NOT chop Tier 2 walk cue!
        let d1 = arbiter.decide(for: drift, at: 10.8, isBusy: speaker.isBusy(at: 10.8))
        if case .speak(let intrDrift, _) = d1 {
            XCTAssertFalse(intrDrift, "Tier 1 drift must NEVER chop active Tier 2 advanceStep!")
        }

        // Once walk finishes, drift speaks, and 0.4s later user straightens -> "正了，直走！" preempts stale drift immediately!
        speaker.advance(to: 14.5)
        guard case .speak(let intrD2, let tierD2) = arbiter.decide(for: drift, at: 14.5, isBusy: speaker.isBusy(at: 14.5)) else {
            return XCTFail("Expected drift cue to speak once idle")
        }
        XCTAssertFalse(intrD2)
        speaker.deliver(drift, tier: tierD2, interrupt: intrD2, at: 14.5)

        guard case .speak(let intrAligned, let tierAligned) = arbiter.decide(for: aligned, at: 14.9, isBusy: speaker.isBusy(at: 14.9)) else {
            return XCTFail("Expected aligned confirmation to speak immediately")
        }
        XCTAssertTrue(intrAligned, "'正了，直走！' MUST immediately supersede stale '向左微调' so feedback is real-time!")
        speaker.deliver(aligned, tier: tierAligned, interrupt: intrAligned, at: 14.9)
        speaker.flush()

        let alignedRec = speaker.history.last
        XCTAssertEqual(alignedRec?.startedAt, 14.9, "'正了，直走！' must play with 0ms delay!")
    }

    func testGlassDoorEmergencyPreemptsWalkAndIsNotChoppedByHalfwayStatus() {
        var arbiter = OfflineSpeechArbiter()
        var speaker = SimulatedFeedback()

        let walk = OfflineCue(kind: .advanceStep, text: "向前靠近「男洗手间」。", interrupt: false, haptic: nil)
        let glass = OfflineCue(kind: .emergencyStop, text: "停！前方玻璃门，门后是「男洗手间」，轻探推开。", interrupt: true, haptic: "warning")
        let halfway = OfflineCue(kind: .status, text: "还有一小步到门口，请放慢脚步。", interrupt: false, haptic: nil)

        if case .speak(let i, let t) = arbiter.decide(for: walk, at: 312.48, isBusy: speaker.isBusy(at: 312.48)) {
            speaker.deliver(walk, tier: t, interrupt: i, at: 312.48)
        }

        guard case .speak(let intrGlass, let tierGlass) = arbiter.decide(for: glass, at: 313.31, isBusy: speaker.isBusy(at: 313.31)) else {
            return XCTFail("Emergency glass door stop must NEVER be dropped!")
        }
        XCTAssertEqual(tierGlass, 4)
        XCTAssertTrue(intrGlass, "Emergency glass door stop MUST interrupt active walk immediately!")
        speaker.deliver(glass, tier: tierGlass, interrupt: intrGlass, at: 313.31)

        // 1.37s later while glass door warning is STILL speaking, Tier 1 status must be dropped!
        let dHalfway = arbiter.decide(for: halfway, at: 314.68, isBusy: speaker.isBusy(at: 314.68))
        XCTAssertEqual(dHalfway, .drop(reason: "busyHigherTier"))
        speaker.flush()

        let glassRec = speaker.history.first { $0.text.contains("玻璃门") }
        XCTAssertNotNil(glassRec)
        XCTAssertFalse(glassRec?.chopped ?? true, "Glass door emergency warning must finish completely unchopped!")
    }

    func testStairsWarningNotChoppedByTurn06SecondsLater() {
        var arbiter = OfflineSpeechArbiter()
        var speaker = SimulatedFeedback()

        let stairs = OfflineCue(kind: .inspect, text: "小心台阶，慢走用白杖探边。", interrupt: true, haptic: "warning")
        let turn = OfflineCue(kind: .turn, text: "掉头向后转对准走廊，已扫完一圈，到位叫停。", interrupt: false, haptic: nil)

        if case .speak(let i, let t) = arbiter.decide(for: stairs, at: 105.70, isBusy: speaker.isBusy(at: 105.70)) {
            speaker.deliver(stairs, tier: t, interrupt: i, at: 105.70)
        }
        guard case .speak(let intrTurn, let tierTurn) = arbiter.decide(for: turn, at: 106.31, isBusy: speaker.isBusy(at: 106.31)) else {
            return XCTFail("Turn cue should queue behind stairs warning")
        }
        XCTAssertFalse(intrTurn, "Tier 3 turn 0.61s after Tier 4 stairs warning must NOT chop the warning!")
        speaker.deliver(turn, tier: tierTurn, interrupt: intrTurn, at: 106.31)
        speaker.flush()

        XCTAssertEqual(speaker.history.count, 2)
        XCTAssertFalse(speaker.history[0].chopped, "Stairs warning must finish cleanly before turn cue plays!")
    }

    func testGentleCoachingRateLimitedAcrossRapidBursts() {
        var arbiter = OfflineSpeechArbiter()
        let c1 = OfflineCue(kind: .status, text: "向左微调。", interrupt: false, haptic: nil)
        let c2 = OfflineCue(kind: .status, text: "向右靠，左墙近。", interrupt: false, haptic: nil)
        let c3 = OfflineCue(kind: .status, text: "向左靠，右墙近。", interrupt: false, haptic: nil)

        guard case .speak(let i1, _) = arbiter.decide(for: c1, at: 1.0, isBusy: false) else {
            return XCTFail("First gentle nudge should speak")
        }
        XCTAssertFalse(i1)
        XCTAssertEqual(arbiter.decide(for: c2, at: 2.0, isBusy: false), .drop(reason: "gentleCooldown"))
        XCTAssertEqual(arbiter.decide(for: c3, at: 3.0, isBusy: false), .drop(reason: "gentleCooldown"))
        guard case .speak(let i4, _) = arbiter.decide(for: c3, at: 3.5, isBusy: false) else {
            return XCTFail("Gentle nudge after >= 2.2s cooldown should speak")
        }
        XCTAssertFalse(i4)
    }
}
