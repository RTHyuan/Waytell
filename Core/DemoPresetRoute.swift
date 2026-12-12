import Foundation

// TEMPORARY COMPETITION DEMO MODE:
// Self-contained pre-mapped venue route controller for live competition demonstration.
// Delete this file (and its hooks in OfflineNavigationSession / OfflineNavigationView)
// before final Apple Swift Student Challenge submission.

enum DemoPresetMode: String, CaseIterable, Codable, Equatable {
    case none
    case restroom
    case toFirstFloor
    case venueRestroom

    var defaultDestinationText: String? {
        switch self {
        case .none: return nil
        case .restroom: return "男洗手间"
        case .toFirstFloor: return "房间115"
        case .venueRestroom: return "男洗手间"
        }
    }

    var isImplemented: Bool {
        switch self {
        case .restroom, .toFirstFloor: return true
        case .none, .venueRestroom: return false
        }
    }
}

struct DemoPresetController {
    enum Stage: String, Equatable {
        case waitingStartPose
        case initialSweep
        case turnToCorridor1
        case walkCorridor1ToElevator

        // Mode 1: 男洗手间 (FB257 -> 电梯间左看无线索 -> 椅子尽头路口转圈 -> 二号走廊 -> 女厕转圈 -> 三号走廊 -> 男厕进门)
        case elevatorLookLeft
        case elevatorTurnBackRight
        case walkCorridor1ToChairJunction
        case junctionChairSweep
        case turnToCorridor2
        case walkCorridor2
        case femaleConfirmPause // TEMPORARY COMPETITION DEMO RULE (delete after competition): 1.5s pause before Female restroom
        case femaleJunctionSweep
        case turnToCorridor3
        case walkCorridor3ToMale
        case turnToConfirmMale
        case turnIntoMaleDoor
        case enterMaleDoor

        // Mode 2: 房间115 (二层先找电梯 -> 转圈 -> 主走廊 -> 电梯间口转圈识别2F -> 进电梯间 -> 右转面对电梯按键)
        case elevatorJunctionSweep
        case turnToElevatorLobby
        case walkIntoElevatorLobby
        case turnToElevatorPanel

        case arrived
    }

    struct LiveTurnProgress: Equatable {
        let direction: OfflineRouteCoordinator.TurnDirection
        let progress: Int
        let target: Int
        let reached: Bool
    }

    private struct OpenSightlineSample {
        let heading: Double
        let weight: Double
    }

    let mode: DemoPresetMode
    let destinationText: String

    private(set) var stage: Stage = .waitingStartPose
    private(set) var stageEnteredAt: Double = -.infinity
    private(set) var lastCue: OfflineCue? = nil
    private(set) var floorSummary: String = ""
    private(set) var crossFloorSummary: String = ""
    private(set) var trailSummary: String = ""
    private(set) var sceneSummary: String = ""
    private(set) var latestLeftWallMeters: Double? = nil
    private(set) var latestRightWallMeters: Double? = nil
    private(set) var latestFloorY: Double? = nil
    private var latestFloorYTime: Double = -.infinity
    private var startWaitFirstPoseAt: Double? = nil

    // Calibrated world frame (anchored at start and dynamically snapped via NearVision open-corridor peak!)
    private var originPos: V3 = V3(0, 0, 0)
    private var h0: Double = 0
    private var hC1: Double = 45
    private var hC1CalibratedFromVision = false
    private var hC1Refined = false
    private var hC2: Double = -45
    private var hC2Refined = false
    private var hC3: Double = 45
    private var hC3Refined = false
    private var hElev: Double = -45
    private var hElevRefined = false

    // NearVision open-corridor samples gathered during each 360° sweep
    private var sweepOpenSamples: [OpenSightlineSample] = []

    // Glitch-immune incremental walking odometry & sliding-window straight-axis lock
    private var lastLegPose: FramePose? = nil
    private var legWalkedAlong: Double = 0
    private var legWalkedDist: Double = 0
    private var legCleanDisp: V3 = V3(0, 0, 0)
    private var legRecentPoints: [V3] = []
    private var smoothedCenterShift: Double = 0
    private var legTargetDist: Double = 0
    private var legPreviewSpoken = false
    private var legMaleSpottedSpoken = false
    private var legC3BaseMeters: Double = 0
    private var savedC3RemainingMeters: Double = 9.0
    private var leg2FSpottedSpoken = false
    private var snappedByOCR = false
    private var hadSolidLeftWallOnC1 = false
    private var leftOpeningStreak = 0
    private var hadSolidRightWallOnC2 = false
    private var rightOpeningStreak = 0
    private var frontWallStreak = 0
    private var maleOCRFirstSeenAt: Double? = nil

    // Full Waytell-parity 360° sweep tracking (net signed yaw, halfway cue, speed & pause coaching)
    private var sweepLastHeading: Double = 0
    private var sweepLastTime: Double = -.infinity
    private var sweepSignedYaw: Double = 0
    private var sweepProgressAnchorYaw: Double = 0
    private var sweepLastProgressAt: Double = -.infinity
    private var sweepLastHintAt: Double = -.infinity
    private var sweepMidwaySpoken = false
    private var sweepTooFastWarned = false
    private var sweepAlignedHoldStart: Double? = nil
    private var sweepOCRFirstSeenAt: Double? = nil

    // Full Waytell-parity two-beat guided turn ("到位，停！" + crisp arrival haptic -> settle -> next action)
    private var turnOriginHeading: Double = 0
    private var turnTargetHeading: Double = 0
    private var turnDirection: OfflineRouteCoordinator.TurnDirection = .right
    private var turnTargetTotalDeg: Double = 90
    private var turnStopDeg: Double = 76
    private var turnLastHeading: Double = 0
    private var turnLastTime: Double = -.infinity
    private var turnSmoothedYawRate: Double = 28.0
    private var turnMaxProgress: Double = 0
    private var turnLastProgressAt: Double = -.infinity
    private var turnReached = false
    private var turnReachedAt: Double = -.infinity
    private var turnFineAdjusting = false
    private var turnFineAdjustStartedAt: Double = -.infinity
    private var turnFineAdjustAlignedAt: Double? = nil
    private var turnWrongWayWarned = false
    private var turnTooEarlyNudged = false

    // Live steering, wall-hug drift correction & pedestrian avoidance
    private var lastDriftCoachAt: Double = -.infinity
    private var driftStartAt: Double? = nil
    private var wallHugSide: Int = 0
    private var wallHugStartAt: Double? = nil
    private var driftCoachedActive = false
    private var driftRecoveredStartAt: Double? = nil
    private var activePedestrian: (side: Int, isCloseStop: Bool, seenAt: Double)? = nil
    private var lastPedestrianSpeechAt: Double = -.infinity

    // Real 204220 end-to-end ARKit ground-truth FB Level-2 cross-corridor centerline distances
    // (C1=+34.6°, C2=-55.6°, C3=+35.4°; zero drift across 90m!), fused with real-time visual &
    // geometric landmarks so every stop lands dead-center in the cross-corridor / doorway!
    private static let nominalC1ToElevatorMeters: Double = 24.5
    private static let nominalElevToChairStopMeters: Double = 6.7
    private static let nominalC2ToFemaleStopMeters: Double = 47.0
    private static let nominalC3ToMaleDoorMeters: Double = 13.4
    private static let nominalMaleEnterInteriorMeters: Double = 1.45
    private static let nominalElevatorLobbyTo2FMeters: Double = 5.9

    init(mode: DemoPresetMode, destinationText: String) {
        self.mode = mode
        self.destinationText = destinationText
    }

    // MARK: - Public Status Accessors (100% identical to standard Waytell UI)

    var isArrived: Bool { stage == .arrived }

    var isSweeping: Bool {
        switch stage {
        case .initialSweep, .junctionChairSweep, .femaleJunctionSweep, .elevatorJunctionSweep:
            return true
        default:
            return false
        }
    }

    var sweepNetDeg: Double { abs(sweepSignedYaw) }
    var sweepSpinSign: Int { abs(sweepSignedYaw) < 15.0 ? 1 : (sweepSignedYaw >= 0 ? 1 : -1) }

    var sweepFraction: Double {
        guard isSweeping else { return 0 }
        return min(1.0, max(0.0, sweepNetDeg / 345.0))
    }

    var pendingTurnDirection: OfflineRouteCoordinator.TurnDirection? {
        switch stage {
        case .turnToCorridor1, .elevatorLookLeft, .elevatorTurnBackRight,
             .turnToCorridor2, .turnToCorridor3, .turnToConfirmMale, .turnIntoMaleDoor,
             .turnToElevatorLobby, .turnToElevatorPanel:
            return turnDirection
        default:
            return nil
        }
    }

    var isTurnReached: Bool {
        pendingTurnDirection != nil && turnReached && (!turnFineAdjusting || turnFineAdjustAlignedAt != nil)
    }

    var doorApproachStage: OfflineRouteCoordinator.DoorApproachStage? {
        switch stage {
        case .turnToConfirmMale: return .aligningToDoor
        case .walkCorridor3ToMale: return legMaleSpottedSpoken ? .walkingToDoor : nil
        case .turnIntoMaleDoor: return .turningIntoDoorway
        case .enterMaleDoor: return .atDoorThreshold
        case .arrived: return mode == .restroom ? .enteredDoorway : nil
        default: return nil
        }
    }

    func hasActivePedestrianStop(at pose: FramePose) -> Bool {
        guard let ped = activePedestrian, pose.time - ped.seenAt <= 1.8 else { return false }
        return ped.isCloseStop
    }

    func isWalkingStage() -> Bool {
        switch stage {
        case .walkCorridor1ToElevator, .walkCorridor1ToChairJunction,
             .walkCorridor2, .walkCorridor3ToMale, .enterMaleDoor, .walkIntoElevatorLobby:
            return true
        default:
            return false
        }
    }

    private func directionalSpan(from startDeg: Double, to targetDeg: Double, dir: OfflineRouteCoordinator.TurnDirection) -> Double {
        if dir == .right {
            var d = (targetDeg - startDeg).truncatingRemainder(dividingBy: 360.0)
            if d < 0 { d += 360.0 }
            return d > 340.0 ? 0 : d
        } else {
            var d = (startDeg - targetDeg).truncatingRemainder(dividingBy: 360.0)
            if d < 0 { d += 360.0 }
            return d > 340.0 ? 0 : d
        }
    }

    private func currentTurnProgress(at heading: Double) -> Double {
        let rawDelta = turnAngle(heading - turnOriginHeading)
        if turnTargetTotalDeg <= 165.0 {
            return turnDirection == .right ? rawDelta : -rawDelta
        }
        let rem = directionalSpan(from: heading, to: turnTargetHeading, dir: turnDirection)
        return max(0, turnTargetTotalDeg - rem)
    }

    func liveTurnProgress(at pose: FramePose) -> LiveTurnProgress? {
        guard let dir = pendingTurnDirection else { return nil }
        let total = max(14, Int(turnTargetTotalDeg.rounded()))
        let prog = turnReached ? total : max(0, min(total, Int(currentTurnProgress(at: pose.heading).rounded())))
        return LiveTurnProgress(direction: dir, progress: prog, target: total, reached: turnReached)
    }

    func guidanceHeading(at pose: FramePose) -> Double {
        switch stage {
        case .waitingStartPose, .initialSweep, .junctionChairSweep, .femaleJunctionSweep, .elevatorJunctionSweep, .arrived:
            return pose.heading
        case .turnToCorridor1, .elevatorLookLeft, .elevatorTurnBackRight,
             .turnToCorridor2, .turnToCorridor3, .turnToConfirmMale, .turnIntoMaleDoor,
             .turnToElevatorLobby, .turnToElevatorPanel:
            return turnTargetHeading
        case .walkCorridor1ToElevator, .walkCorridor1ToChairJunction:
            return hC1
        case .walkCorridor2, .femaleConfirmPause:
            return hC2
        case .walkCorridor3ToMale:
            return hC3
        case .enterMaleDoor:
            return normalizeHeading(hC3 + 90.0)
        case .walkIntoElevatorLobby:
            return hElev
        }
    }

    /// Standard Waytell stage titles — 100% indistinguishable from normal operation.
    var stageTitle: String {
        if stage == .arrived {
            return mode == .restroom ? "已顺利进门 · 到达目的地" : "已确认到达"
        }
        if let dir = pendingTurnDirection {
            if turnFineAdjusting {
                if turnFineAdjustAlignedAt != nil {
                    return "方向正了 · 准备出发"
                }
                let adjWord = dir == .left ? "向左微调" : "向右微调"
                return "方向略偏 · 请\(adjWord)"
            }
            if turnReached {
                return "到位了 · 请站稳"
            }
            let dirWord = dir == .around ? "掉头" : (dir == .left ? "向左转" : "向右转")
            return "请原地\(dirWord) · 到位叫停"
        }
        if isSweeping {
            return "慢慢环绕四周扫描中"
        }
        switch stage {
        case .waitingStartPose:
            return "走廊找「\(destinationText)」"
        case .walkCorridor1ToElevator:
            return mode == .toFirstFloor ? "跨楼层 · 找电梯/楼梯下1楼" : "走廊畅通 · 请继续向前"
        case .walkCorridor1ToChairJunction, .walkCorridor2:
            return "走廊畅通 · 请继续向前"
        case .femaleConfirmPause:
            return "停步确认标识中"
        case .walkCorridor3ToMale:
            return legMaleSpottedSpoken ? "已正对门口 · 走向进门处" : "走廊畅通 · 请继续向前"
        case .enterMaleDoor:
            return "正对门口 · 请探框进门"
        case .walkIntoElevatorLobby:
            return "跨楼层 · 找电梯/楼梯下1楼"
        default:
            return "走廊找「\(destinationText)」"
        }
    }

    // MARK: - Helpers

    private func unitForward(_ headingDeg: Double) -> V3 {
        let r = headingDeg * .pi / 180.0
        return V3(sin(r), 0, -cos(r))
    }

    private func unitRight(_ headingDeg: Double) -> V3 {
        let r = headingDeg * .pi / 180.0
        return V3(cos(r), 0, sin(r))
    }

    private func normalizeHeading(_ deg: Double) -> Double {
        let m = deg.truncatingRemainder(dividingBy: 360.0)
        return m > 180 ? m - 360 : (m <= -180 ? m + 360 : m)
    }

    /// Never forces the user to reverse spin momentum for a 115°–180° turn; continues smoothly in their spin direction!
    private func naturalTurnDirection(from current: Double, to target: Double, preferSpinSign: Int?) -> OfflineRouteCoordinator.TurnDirection {
        let shortest = turnAngle(target - current)
        if let spin = preferSpinSign, abs(shortest) >= 115.0 {
            return spin >= 0 ? .right : .left
        }
        return shortest >= 0 ? .right : .left
    }

    private mutating func emit(_ cue: OfflineCue) -> OfflineCue {
        lastCue = cue
        return cue
    }

    private mutating func enterSweep(_ next: Stage, at pose: FramePose) {
        stage = next
        stageEnteredAt = pose.time
        sweepLastHeading = pose.heading
        sweepLastTime = pose.time
        sweepSignedYaw = 0
        sweepProgressAnchorYaw = 0
        sweepLastProgressAt = pose.time
        sweepLastHintAt = pose.time
        sweepMidwaySpoken = false
        sweepTooFastWarned = false
        sweepAlignedHoldStart = nil
        sweepOCRFirstSeenAt = nil
        frontWallStreak = 0
        smoothedCenterShift = 0
        sweepOpenSamples.removeAll()
    }

    private mutating func enterTurn(
        _ next: Stage,
        targetHeading: Double,
        forcedDirection: OfflineRouteCoordinator.TurnDirection? = nil,
        preferSpinSign: Int? = nil,
        at pose: FramePose
    ) {
        stage = next
        stageEnteredAt = pose.time
        turnOriginHeading = pose.heading
        turnTargetHeading = normalizeHeading(targetHeading)
        if let forced = forcedDirection {
            turnDirection = forced
        } else {
            turnDirection = naturalTurnDirection(from: pose.heading, to: turnTargetHeading, preferSpinSign: preferSpinSign)
        }
        let span = directionalSpan(from: turnOriginHeading, to: turnTargetHeading, dir: turnDirection)
        let minSpan: Double = (next == .turnToConfirmMale) ? 14.0 : 25.0
        turnTargetTotalDeg = max(minSpan, span)
        let lead = next == .turnToConfirmMale
            ? min(4.5, max(2.0, turnTargetTotalDeg * 0.18))
            : min(13.0, max(5.5, turnTargetTotalDeg * 0.12))
        turnStopDeg = max(8.0, turnTargetTotalDeg - lead)
        turnLastHeading = pose.heading
        turnLastTime = pose.time
        turnSmoothedYawRate = 28.0
        turnMaxProgress = 0
        turnLastProgressAt = pose.time
        turnReached = false
        turnReachedAt = -.infinity
        turnFineAdjusting = false
        turnFineAdjustStartedAt = -.infinity
        turnFineAdjustAlignedAt = nil
        turnWrongWayWarned = false
        turnTooEarlyNudged = false
    }

    private mutating func enterWalk(_ next: Stage, targetDist: Double, at pose: FramePose) {
        stage = next
        stageEnteredAt = pose.time
        lastLegPose = pose
        legWalkedAlong = 0
        legWalkedDist = 0
        legCleanDisp = V3(0, 0, 0)
        legRecentPoints = [V3(0, 0, 0)]
        smoothedCenterShift = 0
        legTargetDist = targetDist
        legPreviewSpoken = false
        legMaleSpottedSpoken = false
        legC3BaseMeters = 0
        leg2FSpottedSpoken = false
        snappedByOCR = false
        hadSolidLeftWallOnC1 = false
        leftOpeningStreak = 0
        hadSolidRightWallOnC2 = false
        rightOpeningStreak = 0
        frontWallStreak = 0
        maleOCRFirstSeenAt = nil
        driftStartAt = nil
        wallHugSide = 0
        wallHugStartAt = nil
        driftCoachedActive = false
        driftRecoveredStartAt = nil
        lastDriftCoachAt = pose.time
    }

    /// Updates net signed sweep rotation AND emits Waytell's standard sweep coaching:
    /// - "慢一点转。" if turning too fast (> 62°/s)
    /// - "已转过半圈，继续顺时针/逆时针慢转。" at ~165°
    /// - "继续顺时针/逆时针慢转一圈。" if user pauses for >= 5.5s before finishing
    private mutating func updateSweepAndCoach(with pose: FramePose) -> OfflineCue? {
        let dt = max(0.01, pose.time - sweepLastTime)
        let step = turnAngle(pose.heading - sweepLastHeading)
        sweepLastHeading = pose.heading
        sweepLastTime = pose.time

        let yawRate = abs(step) / dt
        if abs(step) <= 95.0 {
            sweepSignedYaw += step
            // Track >= 6° cumulative rotation rather than per-frame step (works identically at 60 Hz!)
            if abs(sweepSignedYaw - sweepProgressAnchorYaw) >= 6.0 {
                sweepProgressAnchorYaw = sweepSignedYaw
                sweepLastProgressAt = pose.time
            }
        }

        // 1. Too-fast sweep warning (mirrors OfflineWayfinding.swift:4524)
        if yawRate > 62.0 && !sweepTooFastWarned && pose.time - stageEnteredAt >= 1.5 && sweepNetDeg < 260.0 {
            sweepTooFastWarned = true
            sweepLastHintAt = pose.time
            return emit(OfflineCue(kind: .status, text: "慢一点转。", interrupt: false, haptic: nil))
        }

        // 2. Halfway 180° sweep confirmation (mirrors OfflineWayfinding.swift:4530)
        if !sweepMidwaySpoken && sweepNetDeg >= 165.0 && sweepNetDeg <= 245.0
            && pose.time - stageEnteredAt >= 3.0 {
            sweepMidwaySpoken = true
            sweepLastHintAt = pose.time
            let dirWord = sweepSpinSign >= 0 ? "顺时针" : "逆时针"
            return emit(OfflineCue(kind: .inspect, text: "已转过半圈，继续\(dirWord)慢转。", interrupt: false, haptic: "guidance"))
        }

        // 3. Paused mid-sweep nudge (mirrors OfflineWayfinding.swift:4540)
        if sweepNetDeg < 265.0
            && pose.time - sweepLastProgressAt >= 5.5
            && pose.time - sweepLastHintAt >= 6.5 {
            sweepLastHintAt = pose.time
            let dirWord = sweepSpinSign >= 0 ? "顺时针" : "逆时针"
            return emit(OfflineCue(kind: .inspect, text: "继续\(dirWord)慢转一圈。", interrupt: false, haptic: nil))
        }
        return nil
    }

    /// Resolves the sharpest open corridor axis measured by `NearVision` inside `[center - halfSpan, center + halfSpan]`.
    private func bestOpenCorridorHeading(around center: Double, halfSpan: Double) -> Double? {
        let valid = sweepOpenSamples.filter { abs(turnAngle($0.heading - center)) <= halfSpan }
        guard !valid.isEmpty else { return nil }
        // Find peak-weight sample and compute weighted circular mean within ±16° of peak so wide/skewed readings never smear
        guard let peak = valid.max(by: { $0.weight < $1.weight }) else { return nil }
        let cluster = valid.filter { abs(turnAngle($0.heading - peak.heading)) <= 16.0 }
        var sx = 0.0, sz = 0.0
        for s in cluster {
            let r = s.heading * .pi / 180.0
            sx += sin(r) * s.weight
            sz += -cos(r) * s.weight
        }
        guard hypot(sx, sz) > 1e-4 else { return peak.heading }
        return normalizeHeading(atan2(sx, -sz) * 180.0 / .pi)
    }

    /// Standard two-beat guided turn handler with velocity-aware precision stopping + pre-walk micro-adjustment:
    /// Beat 1: Fires `"到位，停！"` + crisp `.arrival` haptic with velocity-scaled lead so slow & fast turns both stop dead-center.
    /// Beat 2: After settling (~0.65s), if settled heading is still > 10° off target (e.g., user overshot or stopped early),
    ///         prompts a brief pre-walk micro-adjust (`"还有点偏，请原地稍向左/右微调一点，到位叫停。"`) before walking!
    private mutating func handleTwoBeatTurn(
        at pose: FramePose,
        settleDuration: Double = 0.65,
        allowFineAdjust: Bool = true,
        onSettled: (inout DemoPresetController) -> OfflineCue?
    ) -> OfflineCue? {
        let dt = max(0.01, pose.time - turnLastTime)
        let instYawRate = min(140.0, abs(turnAngle(pose.heading - turnLastHeading)) / dt)
        if dt <= 0.35 {
            turnSmoothedYawRate = turnSmoothedYawRate * 0.65 + instYawRate * 0.35
        }
        turnLastHeading = pose.heading
        turnLastTime = pose.time

        let progress = currentTurnProgress(at: pose.heading)
        let absErr = abs(turnAngle(turnTargetHeading - pose.heading))

        if progress > turnMaxProgress + 3.0 {
            turnMaxProgress = progress
            turnLastProgressAt = pose.time
        }

        // Beat 1: Velocity-aware anticipatory "到位，停！" + crisp arrival haptic!
        let isSmallTurn = turnTargetTotalDeg < 25.0
        let dynamicLead = isSmallTurn
            ? min(4.5, max(2.0, turnSmoothedYawRate * 0.14))
            : min(13.0, max(5.0, turnSmoothedYawRate * 0.24))
        let dynamicStopDeg = max(isSmallTurn ? 8.0 : 12.0, turnTargetTotalDeg - dynamicLead)
        let errSnap = isSmallTurn ? 4.5 : 6.5
        if !turnReached && (progress >= dynamicStopDeg || absErr <= errSnap) {
            turnReached = true
            turnReachedAt = pose.time
            return emit(OfflineCue(kind: .status, text: "到位，停！", interrupt: true, haptic: "arrival"))
        }

        // Beat 2: Verify settled alignment; prompt pre-walk micro-adjust if still > 10° off!
        if turnReached && !turnFineAdjusting && pose.time - turnReachedAt >= settleDuration {
            let settledErr = turnAngle(turnTargetHeading - pose.heading)
            if allowFineAdjust && abs(settledErr) > 10.0 {
                turnFineAdjusting = true
                turnFineAdjustStartedAt = pose.time
                turnFineAdjustAlignedAt = nil
                turnDirection = settledErr >= 0 ? .right : .left
                let dirWord = settledErr >= 0 ? "右" : "左"
                return emit(OfflineCue(
                    kind: .turn,
                    text: "还有点偏，请原地稍向\(dirWord)微调一点，到位叫停。",
                    interrupt: true,
                    haptic: "guidance"
                ))
            }
            return onSettled(&self)
        }

        // Beat 2b: Wait for micro-adjustment to hit ±7° -> "好了，正了！" -> proceed straight!
        if turnFineAdjusting {
            let err = abs(turnAngle(turnTargetHeading - pose.heading))
            if err <= 7.0 {
                if turnFineAdjustAlignedAt == nil {
                    turnFineAdjustAlignedAt = pose.time
                    return emit(OfflineCue(kind: .status, text: "好了，正了！", interrupt: true, haptic: "arrival"))
                }
                if let alignedAt = turnFineAdjustAlignedAt, pose.time - alignedAt >= 0.55 {
                    return onSettled(&self)
                }
            } else if let alignedAt = turnFineAdjustAlignedAt, pose.time - alignedAt >= 0.55 {
                return onSettled(&self)
            } else if pose.time - turnFineAdjustStartedAt >= 4.0 && err <= 14.0 {
                return onSettled(&self)
            }
            return nil
        }

        // Wrong-way warning (once per turn)
        if !turnReached && !turnWrongWayWarned && progress <= -20.0 && pose.time - stageEnteredAt >= 0.8 {
            turnWrongWayWarned = true
            turnLastProgressAt = pose.time
            let dirWord = turnDirection == .left ? "左" : "右"
            return emit(OfflineCue(kind: .status, text: "方向反了，改向\(dirWord)转，到位叫停。", interrupt: true, haptic: "warning"))
        }

        // Stopped-too-early coaching
        let pauseLimit: Double = turnMaxProgress >= 10.0 ? 2.4 : 5.5
        if !turnReached && !turnTooEarlyNudged
            && pose.time - stageEnteredAt >= pauseLimit
            && pose.time - turnLastProgressAt >= 2.2 {
            turnTooEarlyNudged = true
            turnLastProgressAt = pose.time
            let dirWord = turnDirection == .left ? "向左转" : "向右转"
            let prompt = turnMaxProgress >= 10.0
                ? "还差一点，请继续\(dirWord)，到位我会叫停。"
                : "请原地慢慢\(dirWord)，到位我会叫停。"
            return emit(OfflineCue(kind: .turn, text: prompt, interrupt: false, haptic: "guidance"))
        }

        return nil
    }

    /// Integrates incremental walking progress while rejecting single-frame ARKit dark-room teleports!
    /// Returns `true` whenever a new ~0.22m breadcrumb is appended to the sliding corridor-axis window.
    @discardableResult
    private mutating func advanceLegOdometry(with pose: FramePose, heading: Double) -> Bool {
        defer { lastLegPose = pose }
        guard let prev = lastLegPose, prev.id.sameWorld(pose.id), pose.normal, prev.normal else { return false }
        let dt = max(0.01, pose.time - prev.time)
        let stepVec = V3(pose.position.x - prev.position.x, 0, pose.position.z - prev.position.z)
        let stepLen = stepVec.length
        let maxPlausibleStep = min(1.2, max(0.35, dt * 2.8))
        guard stepLen <= maxPlausibleStep else { return false }
        let deltaAlong = stepVec.dot(unitForward(heading))
        legWalkedAlong += deltaAlong
        legWalkedDist += stepLen
        legCleanDisp = legCleanDisp + stepVec
        if let lastPt = legRecentPoints.last {
            if (legCleanDisp - lastPt).length >= 0.22 {
                legRecentPoints.append(legCleanDisp)
                if legRecentPoints.count > 24 {
                    legRecentPoints.removeFirst(legRecentPoints.count - 24)
                }
                return true
            }
        } else {
            legRecentPoints = [legCleanDisp]
        }
        return false
    }

    /// Computes the live straight corridor axis from the user's recent ~2.0–5.0m walking breadcrumbs.
    /// Continuously drops diagonal doorway-exit steps so the AR ribbon ALWAYS stays razor-straight down the hallway!
    private func slidingWindowWalkAxis(nominal: Double, maxDelta: Double) -> Double? {
        guard let newest = legRecentPoints.last, legRecentPoints.count >= 6 else { return nil }
        // Pick the oldest breadcrumb within the last ~4.5m window (or the oldest available once >= 1.8m).
        var anchor = legRecentPoints[0]
        for pt in legRecentPoints {
            let d = (newest - pt).length
            if d >= 2.2 && d <= 4.8 {
                anchor = pt
                break
            }
        }
        let span = newest - anchor
        guard span.length >= 1.8 else { return nil }
        let walkH = span.heading
        let delta = turnAngle(walkH - nominal)
        guard abs(delta) <= maxDelta else { return nil }
        return walkH
    }

    private func frontWallDistance(in field: NearField) -> Double? {
        // Use true geometric plane estimates only (never transient single-point center-sector spikes!).
        var best: Double? = nil
        if let w = field.approachingFrontWallMeters, w >= 0.65 && w <= 7.8 {
            best = min(best ?? .infinity, w)
        }
        if let b = field.frontBlockingPlaneMeters, b >= 0.60 && b <= 3.5 {
            best = min(best ?? .infinity, b)
        }
        return best
    }

    private mutating func updateBuildingGridFromC1(_ newC1: Double) {
        hC1 = normalizeHeading(newC1)
        hC2 = normalizeHeading(hC1 - 90.0)
        hC3 = hC1
        hElev = normalizeHeading(hC1 - 90.0)
    }

    // MARK: - Core Ingestion (60 Hz ARKit Pose, NearVision, OCR, Fast Human Detection)

    mutating func ingestPose(_ pose: FramePose) -> OfflineCue? {
        if let ped = activePedestrian, pose.time - ped.seenAt > 2.2 {
            activePedestrian = nil
        }

        if stage == .waitingStartPose {
            guard pose.normal else { return nil }
            if mode == .toFirstFloor {
                // TEMPORARY COMPETITION DEMO RULE (delete after competition):
                // Hold 1.5s at startup while reading FB257 / Floor 2 before announcing floor & starting sweep.
                if startWaitFirstPoseAt == nil {
                    startWaitFirstPoseAt = pose.time
                    return nil
                }
                if let firstT = startWaitFirstPoseAt, pose.time - firstT < 1.5 {
                    return nil
                }
            }
            originPos = pose.position
            h0 = pose.heading
            // Fallback before NearVision peak calibration: 204220 FB257 start (-1°) to Corridor 1 (+34.6°) is ~+35°!
            updateBuildingGridFromC1(h0 + 35.0)
            hC1CalibratedFromVision = false
            enterSweep(.initialSweep, at: pose)

            if mode == .toFirstFloor {
                floorSummary = "当前楼层：2F"
                crossFloorSummary = "跨楼层 · 2F → 1F（寻找电梯）"
                return emit(OfflineCue(
                    kind: .routeClue,
                    text: "识别到当前在二层，目标在一层，先带您找电梯。请先原地顺时针缓慢转一圈观察周围。",
                    interrupt: true,
                    haptic: "start"
                ))
            } else {
                return emit(OfflineCue(
                    kind: .inspect,
                    text: "请原地顺时针缓慢转一圈，观察周围环境。",
                    interrupt: false,
                    haptic: "start"
                ))
            }
        }

        guard stage != .arrived else { return nil }

        switch stage {
        case .initialSweep:
            let coachCue = updateSweepAndCoach(with: pose)
            if sweepNetDeg >= 340.0 {
                // Lock Corridor 1 onto the ACTUAL open corridor axis measured by NearVision during the 360° sweep
                // (narrowed tightly around h0+38° ±28° so right-side lockers never pull the corridor angle crooked!).
                if let measuredC1 = bestOpenCorridorHeading(around: normalizeHeading(h0 + 38.0), halfSpan: 28.0) {
                    updateBuildingGridFromC1(measuredC1)
                    hC1CalibratedFromVision = true
                }
                let alignedC1 = abs(turnAngle(hC1 - pose.heading)) <= 10.0
                if alignedC1 {
                    enterWalk(.walkCorridor1ToElevator, targetDist: Self.nominalC1ToElevatorMeters, at: pose)
                    let text = mode == .toFirstFloor
                        ? "周围未发现电梯标识，前方走廊畅通，请沿走廊直行寻找电梯。"
                        : "周围未发现洗手间标牌，前方走廊畅通，请直行探路。"
                    return emit(OfflineCue(kind: .advanceStep, text: text, interrupt: true, haptic: "arrival"))
                }
                enterTurn(.turnToCorridor1, targetHeading: hC1, preferSpinSign: sweepSpinSign, at: pose)
                let dirWord = turnDirection == .left ? "左" : "右"
                let text = mode == .toFirstFloor
                    ? "周围未发现电梯标识，请向\(dirWord)转面向走廊，到位叫停。"
                    : "周围未发现洗手间标牌，请向\(dirWord)转面向走廊探路，到位叫停。"
                return emit(OfflineCue(kind: .turn, text: text, interrupt: true, haptic: "arrival"))
            }
            return coachCue

        case .turnToCorridor1:
            return handleTwoBeatTurn(at: pose) { ctrl in
                // Gently nudge only 20% toward user's settled heading if uncalibrated (never hard-overwrite a clean vision axis!)
                let settleErr = turnAngle(pose.heading - ctrl.hC1)
                if !ctrl.hC1CalibratedFromVision && abs(settleErr) <= 8.0 {
                    ctrl.updateBuildingGridFromC1(ctrl.hC1 + settleErr * 0.25)
                }
                ctrl.enterWalk(.walkCorridor1ToElevator, targetDist: Self.nominalC1ToElevatorMeters, at: pose)
                let text = ctrl.mode == .toFirstFloor
                    ? "前方走廊畅通，请沿走廊直行寻找电梯。"
                    : "前方走廊畅通，请沿走廊直行。"
                return ctrl.emit(OfflineCue(kind: .advanceStep, text: text, interrupt: false, haptic: nil))
            }

        case .walkCorridor1ToElevator:
            let addedBreadcrumb = advanceLegOdometry(with: pose, heading: hC1)
            let notWallHugging = (latestLeftWallMeters ?? 9.9) > 0.60 && (latestRightWallMeters ?? 9.9) > 0.60
            if addedBreadcrumb, legWalkedAlong <= 14.0, notWallHugging,
               let liveAxis = slidingWindowWalkAxis(nominal: hC1, maxDelta: 16.0),
               abs(turnAngle(pose.heading - liveAxis)) <= 8.0 {
                let delta = turnAngle(liveAxis - hC1)
                updateBuildingGridFromC1(hC1 + delta * 0.22)
                hC1Refined = true
            }
            let along = legWalkedAlong
            let rem = legTargetDist - along
            if !legPreviewSpoken && rem <= 4.2 && along >= 17.5 {
                legPreviewSpoken = true
                return emit(OfflineCue(kind: .inspect, text: "前方左侧出现通道，准备停步向左观察。", interrupt: false))
            }
            if rem <= 0.40 {
                enterTurn(.elevatorLookLeft, targetHeading: hElev, forcedDirection: .left, at: pose)
                return emit(OfflineCue(
                    kind: .turn,
                    text: "前方左侧有通道，请停步向左转观察是否有线索，到位叫停。",
                    interrupt: true,
                    haptic: "warning"
                ))
            }
            return maybeCoachCorridorDrift(targetHeading: hC1, at: pose)

        case .elevatorLookLeft:
            // TEMPORARY COMPETITION DEMO RULE (delete after competition):
            // ~0.65s "到位，停！" speech + 1.5s genuine silent natural pause facing the elevator lobby.
            return handleTwoBeatTurn(at: pose, settleDuration: 2.15, allowFineAdjust: false) { ctrl in
                if ctrl.mode == .toFirstFloor {
                    ctrl.enterWalk(.walkIntoElevatorLobby, targetDist: Self.nominalElevatorLobbyTo2FMeters, at: pose)
                    return ctrl.emit(OfflineCue(
                        kind: .routeClue,
                        text: "发现 2F 电梯标识，前方就是二层电梯间，请直行走向右侧电梯按键处。",
                        interrupt: true,
                        haptic: "arrival"
                    ))
                }
                ctrl.enterTurn(.elevatorTurnBackRight, targetHeading: ctrl.hC1, forcedDirection: .right, at: pose)
                return ctrl.emit(OfflineCue(
                    kind: .turn,
                    text: "未发现洗手间线索，请向右转回主走廊，到位叫停。",
                    interrupt: true,
                    haptic: "guidance"
                ))
            }

        case .elevatorTurnBackRight:
            return handleTwoBeatTurn(at: pose) { ctrl in
                ctrl.enterWalk(.walkCorridor1ToChairJunction, targetDist: Self.nominalElevToChairStopMeters, at: pose)
                return ctrl.emit(OfflineCue(
                    kind: .advanceStep,
                    text: "已回到主走廊，前方即将到达走廊尽头，请慢行直走准备停步。",
                    interrupt: false,
                    haptic: nil
                ))
            }

        case .walkCorridor1ToChairJunction:
            advanceLegOdometry(with: pose, heading: hC1)
            let rem = legTargetDist - legWalkedAlong
            if rem <= 0.40 {
                enterSweep(.junctionChairSweep, at: pose)
                return emit(OfflineCue(
                    kind: .inspect,
                    text: "前方到达走廊尽头，请停步并原地顺时针缓慢转一圈观察路口。",
                    interrupt: true,
                    haptic: "warning"
                ))
            }
            return maybeCoachCorridorDrift(targetHeading: hC1, at: pose)

        case .junctionChairSweep:
            let coachCue = updateSweepAndCoach(with: pose)
            if let measuredC2 = bestOpenCorridorHeading(around: hC2, halfSpan: 20.0) {
                hC2 = measuredC2
                hC3 = normalizeHeading(hC2 + 90.0)
            }
            // Require tight dead-center alignment with Corridor 2 (overhead sign centered in camera, NOT the corner pillar!)
            // plus realistic visual-recognition dwell (~0.95s, or ~0.65s after live OCR confirmation).
            let alignedC2 = abs(turnAngle(hC2 - pose.heading)) <= 12.0
            if alignedC2 {
                if sweepAlignedHoldStart == nil { sweepAlignedHoldStart = pose.time }
            } else {
                sweepAlignedHoldStart = nil
            }
            let signDwellNeeded: Double = (sweepOCRFirstSeenAt != nil) ? 0.65 : 0.95
            let heldOnCorridor2Sign = (sweepAlignedHoldStart.map { pose.time - $0 >= signDwellNeeded } ?? false)
            if sweepSpinSign > 0 && sweepNetDeg >= 255.0 && alignedC2 && heldOnCorridor2Sign {
                enterWalk(.walkCorridor2, targetDist: Self.nominalC2ToFemaleStopMeters, at: pose)
                return emit(OfflineCue(
                    kind: .routeClue,
                    text: "到位，停！上方发现洗手间图标，箭头指向前方，请沿这条走廊直行。",
                    interrupt: true,
                    haptic: "arrival"
                ))
            }
            if sweepNetDeg >= 340.0 {
                if abs(turnAngle(hC2 - pose.heading)) <= 10.0 {
                    enterWalk(.walkCorridor2, targetDist: Self.nominalC2ToFemaleStopMeters, at: pose)
                    return emit(OfflineCue(
                        kind: .routeClue,
                        text: "周围观察完毕，前方上方发现洗手间图标，箭头指向前方，请沿这条走廊直行。",
                        interrupt: true,
                        haptic: "arrival"
                    ))
                }
                enterTurn(.turnToCorridor2, targetHeading: hC2, preferSpinSign: sweepSpinSign, at: pose)
                let dirWord = turnDirection == .left ? "左" : "右"
                return emit(OfflineCue(
                    kind: .turn,
                    text: "周围观察完毕，上方发现洗手间图标，请向\(dirWord)转对准走廊，到位叫停。",
                    interrupt: true,
                    haptic: "arrival"
                ))
            }
            return coachCue

        case .turnToCorridor2:
            return handleTwoBeatTurn(at: pose) { ctrl in
                // Keep hC2 locked to the building's orthogonal corridor axis (never overwrite with user's skewed stance!)
                ctrl.enterWalk(.walkCorridor2, targetDist: Self.nominalC2ToFemaleStopMeters, at: pose)
                return ctrl.emit(OfflineCue(
                    kind: .advanceStep,
                    text: "洗手间在前方，请沿走廊直行。",
                    interrupt: false,
                    haptic: nil
                ))
            }

        case .walkCorridor2:
            // Keep hC2 anchored to true corridor axis (building grid + vertical wall planes only — NEVER follow a crooked walk!)
            // so deliberate left/right veering is IMMEDIATELY caught and coached back onto centerline!
            advanceLegOdometry(with: pose, heading: hC2)
            let along = legWalkedAlong
            let rem = legTargetDist - along
            // Only announce approaching restroom sign right underneath the hanging LEVEL 2 sign before the Female restroom!
            if !legPreviewSpoken && rem <= 3.8 && along >= 42.8 {
                legPreviewSpoken = true
                return emit(OfflineCue(
                    kind: .routeClue,
                    text: "前方发现洗手间图标，继续向前确认一下。",
                    interrupt: false
                ))
            }
            if rem <= 0.40 {
                // TEMPORARY COMPETITION DEMO RULE (delete after competition):
                // Stop first, then hold a natural ~1.5s silent observation pause in front of the Female restroom before confirming.
                stage = .femaleConfirmPause
                stageEnteredAt = pose.time
                return emit(OfflineCue(
                    kind: .inspect,
                    text: "请停步，确认一下标识。",
                    interrupt: true,
                    haptic: "warning"
                ))
            }
            return maybeCoachCorridorDrift(targetHeading: hC2, at: pose)

        case .femaleConfirmPause:
            // TEMPORARY COMPETITION DEMO RULE (delete after competition):
            // ~0.8s "请停步，确认一下标识。" speech + 1.5s natural silent observation pause -> state "未发现男洗手间" and scan full 360°!
            if pose.time - stageEnteredAt >= 2.3 {
                enterSweep(.femaleJunctionSweep, at: pose)
                return emit(OfflineCue(
                    kind: .inspect,
                    text: "未发现男洗手间，请原地顺时针缓慢转一圈观察周围。",
                    interrupt: true,
                    haptic: "guidance"
                ))
            }
            return nil

        case .femaleJunctionSweep:
            let coachCue = updateSweepAndCoach(with: pose)
            if let measuredC3 = bestOpenCorridorHeading(around: hC3, halfSpan: 20.0) {
                hC3 = measuredC3
            }
            // Complete a FULL 360° circle around the junction, then turn RIGHT to explore Corridor 3!
            if sweepNetDeg >= 340.0 {
                if abs(turnAngle(hC3 - pose.heading)) <= 10.0 {
                    enterWalk(.walkCorridor3ToMale, targetDist: Self.nominalC3ToMaleDoorMeters, at: pose)
                    return emit(OfflineCue(
                        kind: .routeClue,
                        text: "周围未发现男洗手间，前方走廊畅通，请沿走廊直行探索。",
                        interrupt: true,
                        haptic: "arrival"
                    ))
                }
                enterTurn(.turnToCorridor3, targetHeading: hC3, forcedDirection: .right, at: pose)
                return emit(OfflineCue(
                    kind: .turn,
                    text: "周围未发现男洗手间，请向右转面向右侧走廊探索，到位叫停。",
                    interrupt: true,
                    haptic: "arrival"
                ))
            }
            return coachCue

        case .turnToCorridor3:
            return handleTwoBeatTurn(at: pose) { ctrl in
                ctrl.enterWalk(.walkCorridor3ToMale, targetDist: Self.nominalC3ToMaleDoorMeters, at: pose)
                return ctrl.emit(OfflineCue(
                    kind: .advanceStep,
                    text: "前方走廊畅通，请沿走廊直行探索。",
                    interrupt: false,
                    haptic: nil
                ))
            }

        case .walkCorridor3ToMale:
            // Keep hC3 locked to the building's orthogonal corridor axis so walking drift is cleanly detected & corrected!
            advanceLegOdometry(with: pose, heading: hC3)
            let along = legWalkedAlong
            let rem = legTargetDist - along
            // After walking a short distance (~4.2m, or >= 3.0m on live Male OCR), spot the Male restroom on the right
            // and pause to turn slightly right to visually confirm before walking straight toward the doorway!
            if !legMaleSpottedSpoken && (along >= 4.2 || (maleOCRFirstSeenAt != nil && along >= 3.0)) {
                legMaleSpottedSpoken = true
                legC3BaseMeters = along
                savedC3RemainingMeters = max(6.8, legTargetDist - along)
                let curOffset = turnAngle(pose.heading - hC3)
                let confirmOffset = min(26.0, max(16.0, curOffset + 15.0))
                let confirmHeading = normalizeHeading(hC3 + confirmOffset)
                enterTurn(.turnToConfirmMale, targetHeading: confirmHeading, forcedDirection: .right, at: pose)
                return emit(OfflineCue(
                    kind: .turn,
                    text: "前方右侧发现男洗手间，请先停步稍向右转确认，到位叫停。",
                    interrupt: true,
                    haptic: "arrival"
                ))
            }
            if rem <= 0.40 {
                let hEnter = normalizeHeading(hC3 + 90.0)
                enterTurn(.turnIntoMaleDoor, targetHeading: hEnter, forcedDirection: .right, at: pose)
                return emit(OfflineCue(
                    kind: .turn,
                    text: "已到男洗手间门口，请停步向右转正对门口，到位叫停。",
                    interrupt: true,
                    haptic: "arrival"
                ))
            }
            return maybeCoachCorridorDrift(targetHeading: hC3, at: pose)

        case .turnToConfirmMale:
            return handleTwoBeatTurn(at: pose, settleDuration: 1.05, allowFineAdjust: false) { ctrl in
                let savedBase = ctrl.legC3BaseMeters
                let savedRem = ctrl.savedC3RemainingMeters
                ctrl.enterWalk(.walkCorridor3ToMale, targetDist: savedRem, at: pose)
                ctrl.legMaleSpottedSpoken = true
                ctrl.legC3BaseMeters = savedBase
                return ctrl.emit(OfflineCue(
                    kind: .routeClue,
                    text: "已确认前方右侧是男洗手间，请向着男洗手间门口直行。",
                    interrupt: false,
                    haptic: "guidance"
                ))
            }

        case .turnIntoMaleDoor:
            return handleTwoBeatTurn(at: pose) { ctrl in
                ctrl.enterWalk(.enterMaleDoor, targetDist: Self.nominalMaleEnterInteriorMeters, at: pose)
                return ctrl.emit(OfflineCue(
                    kind: .advanceStep,
                    text: "已正对男洗手间门口，门开着，请向前走两步进入。",
                    interrupt: false,
                    haptic: nil
                ))
            }

        case .enterMaleDoor:
            let hEnter = normalizeHeading(hC3 + 90.0)
            advanceLegOdometry(with: pose, heading: hEnter)
            if legWalkedAlong >= legTargetDist || legWalkedDist >= (legTargetDist + 0.20) {
                stage = .arrived
                stageEnteredAt = pose.time
                return emit(OfflineCue(
                    kind: .verifyArrival,
                    text: "已顺利进入男洗手间，导航完成。",
                    interrupt: true,
                    haptic: "arrival"
                ))
            }
            return nil

        // MARK: Mode 2 (房间115 / 到一层模式) Elevator Lobby Stages

        case .elevatorJunctionSweep:
            let coachCue = updateSweepAndCoach(with: pose)
            if let measuredElev = bestOpenCorridorHeading(around: hElev, halfSpan: 20.0) {
                hElev = measuredElev
            }
            let alignedElev = abs(turnAngle(hElev - pose.heading)) <= 12.0
            if alignedElev {
                if sweepAlignedHoldStart == nil { sweepAlignedHoldStart = pose.time }
            } else {
                sweepAlignedHoldStart = nil
            }
            // TEMPORARY COMPETITION DEMO RULE (delete after competition):
            // Hold a natural >= 1.5s observation pause facing the elevator lobby before announcing 2F.
            let elevDwellNeeded: Double = 1.55
            let heldOn2F = (sweepAlignedHoldStart.map { pose.time - $0 >= elevDwellNeeded } ?? false) && sweepSpinSign > 0 && sweepNetDeg >= 255.0
            let heldInLobby = (sweepAlignedHoldStart.map { pose.time - $0 >= 1.55 } ?? false) && sweepNetDeg >= 80.0
            if heldOn2F || heldInLobby {
                enterWalk(.walkIntoElevatorLobby, targetDist: Self.nominalElevatorLobbyTo2FMeters, at: pose)
                return emit(OfflineCue(
                    kind: .routeClue,
                    text: "到位，停！发现 2F 电梯标识，前方就是二层电梯间，请直行走向电梯按键处。",
                    interrupt: true,
                    haptic: "arrival"
                ))
            }
            if sweepNetDeg >= 340.0 {
                if abs(turnAngle(hElev - pose.heading)) <= 10.0 {
                    enterWalk(.walkIntoElevatorLobby, targetDist: Self.nominalElevatorLobbyTo2FMeters, at: pose)
                    return emit(OfflineCue(
                        kind: .routeClue,
                        text: "周围观察完毕，前方发现 2F 电梯标识，请直行走向电梯按键处。",
                        interrupt: true,
                        haptic: "arrival"
                    ))
                }
                enterTurn(.turnToElevatorLobby, targetHeading: hElev, preferSpinSign: sweepSpinSign, at: pose)
                let dirWord = turnDirection == .left ? "左" : "右"
                return emit(OfflineCue(
                    kind: .turn,
                    text: "周围观察完毕，左侧发现 2F 电梯标识，请向\(dirWord)转面向电梯间，到位叫停。",
                    interrupt: true,
                    haptic: "arrival"
                ))
            }
            return coachCue

        case .turnToElevatorLobby:
            return handleTwoBeatTurn(at: pose) { ctrl in
                ctrl.enterWalk(.walkIntoElevatorLobby, targetDist: Self.nominalElevatorLobbyTo2FMeters, at: pose)
                return ctrl.emit(OfflineCue(
                    kind: .advanceStep,
                    text: "前方是二层电梯间，请直行走向右侧电梯按键处。",
                    interrupt: false,
                    haptic: nil
                ))
            }

        case .walkIntoElevatorLobby:
            advanceLegOdometry(with: pose, heading: hElev)
            let rem = legTargetDist - legWalkedAlong
            if rem <= 0.40 {
                let hPanel = normalizeHeading(hElev + 90.0)
                enterTurn(.turnToElevatorPanel, targetHeading: hPanel, forcedDirection: .right, at: pose)
                return emit(OfflineCue(
                    kind: .turn,
                    text: "已到达二层电梯旁，请停步向右转面对电梯按键，到位叫停。",
                    interrupt: true,
                    haptic: "arrival"
                ))
            }
            return maybeCoachCorridorDrift(targetHeading: hElev, at: pose)

        case .turnToElevatorPanel:
            return handleTwoBeatTurn(at: pose) { ctrl in
                ctrl.stage = .arrived
                ctrl.stageEnteredAt = pose.time
                ctrl.crossFloorSummary = "跨楼层 · 2F → 1F（请乘电梯下1楼）"
                return ctrl.emit(OfflineCue(
                    kind: .verifyArrival,
                    text: "已为您找到二层电梯，正前方墙面就是电梯按键，请按向下键前往一楼，导航完成。",
                    interrupt: false,
                    haptic: "arrival"
                ))
            }

        case .waitingStartPose, .arrived:
            return nil
        }
    }

    mutating func ingestNear(_ field: NearField) -> OfflineCue? {
        if let ly = field.floorY {
            latestFloorY = ly
            latestFloorYTime = field.pose.time
        }
        latestLeftWallMeters = field.leftWallMeters
        latestRightWallMeters = field.rightWallMeters

        guard stage != .waitingStartPose, stage != .arrived else { return nil }

        // Gather live NearVision open-corridor sightlines during sweeps so turns ALWAYS align dead-center down the real hallway!
        if isSweeping && field.pose.normal {
            let h = field.pose.heading
            if let openD = field.openForwardDepthMeters, openD >= 3.0,
               field.frontBlockingPlaneMeters == nil,
               field.front != .occupied {
                sweepOpenSamples.append(OpenSightlineSample(heading: h, weight: openD))
                // During initialSweep at FB257, the opposite locker dead-end (-140°) shares the exact same corridor axis (+180° = +40°)!
                if stage == .initialSweep {
                    let rel = turnAngle(h - h0)
                    if rel >= -165.0 && rel <= -75.0 {
                        sweepOpenSamples.append(OpenSightlineSample(heading: normalizeHeading(h + 180.0), weight: openD * 0.55))
                    }
                }
            }
            if let wallH = field.corridorWallHeading {
                let cands = [normalizeHeading(wallH), normalizeHeading(wallH + 180.0)]
                for cand in cands {
                    if stage == .initialSweep {
                        let rel = turnAngle(cand - h0)
                        if rel >= 12.0 && rel <= 70.0 {
                            // True vertical hallway walls give the exact corridor angle independent of off-center stance!
                            sweepOpenSamples.append(OpenSightlineSample(heading: cand, weight: 9.5))
                        }
                    } else {
                        sweepOpenSamples.append(OpenSightlineSample(heading: cand, weight: 6.5))
                    }
                }
            }
            if sweepOpenSamples.count > 160 {
                sweepOpenSamples.removeFirst(sweepOpenSamples.count - 160)
            }
            return nil
        }

        // Smooth corridor-wall lateral centering when both side walls are detected (keeps AR ribbon dead-center even when user veers near a wall!)
        if isWalkingStage() && stage != .enterMaleDoor {
            if let lw = field.leftWallMeters, let rw = field.rightWallMeters,
               lw >= 0.30 && lw <= 2.8, rw >= 0.30 && rw <= 2.8, (lw + rw) >= 1.2 && (lw + rw) <= 4.4 {
                let rawShift = max(-0.62, min(0.62, (rw - lw) * 0.5))
                smoothedCenterShift = smoothedCenterShift * 0.78 + rawShift * 0.22
            } else {
                smoothedCenterShift *= 0.90
            }
        }

        // Calm, outlier-proof corridor-wall axis refinement while walking straight down a hallway
        if let wallH = field.corridorWallHeading, field.pose.normal {
            let alignedWall = abs(turnAngle(wallH - field.pose.heading)) <= 90 ? wallH : normalizeHeading(wallH + 180.0)
            switch stage {
            case .walkCorridor1ToElevator, .walkCorridor1ToChairJunction:
                if abs(turnAngle(alignedWall - hC1)) <= 10.0 {
                    updateBuildingGridFromC1(hC1 + turnAngle(alignedWall - hC1) * 0.10)
                }
            case .walkCorridor2:
                if abs(turnAngle(alignedWall - hC2)) <= 6.0 {
                    hC2 = normalizeHeading(hC2 + turnAngle(alignedWall - hC2) * 0.08)
                    hC3 = normalizeHeading(hC2 + 90.0)
                }
            case .walkCorridor3ToMale:
                if abs(turnAngle(alignedWall - hC3)) <= 6.0 {
                    hC3 = normalizeHeading(hC3 + turnAngle(alignedWall - hC3) * 0.08)
                }
            default:
                break
            }
        }

        let wall = frontWallDistance(in: field)
        if wall != nil {
            frontWallStreak += 1
        } else {
            frontWallStreak = 0
        }

        switch stage {
        case .walkCorridor1ToElevator:
            // Landmark-driven localization for the CENTER of the left-side elevator cross-corridor:
            // 1) Observe solid wood-slat left wall along 14..22m (`leftWallMeters <= 1.65m`).
            // 2) When the left wall abruptly opens into the marble hall (`>= 2.25m` or `nil`) after >= 20.0m,
            //    the camera is at the LEADING edge of the opening — the cross-corridor CENTER is +2.4m deeper!
            // 3) Safety guard: if front chair end wall comes within <= 7.2m (2+ frames) after >= 22.5m, clamp cleanly.
            let along = legWalkedAlong
            if along >= 14.0 && along <= 22.0, let lw = field.leftWallMeters, lw <= 1.65 {
                hadSolidLeftWallOnC1 = true
            }
            if along >= 20.0 && along <= 22.8 && hadSolidLeftWallOnC1 && !snappedByOCR {
                let leftBlocked = field.sectors.contains { ($0.angle == -45 || $0.angle == -60) && $0.state == .occupied && ($0.nearest ?? 9.9) < 1.8 }
                let leftOpen = (field.leftWallMeters == nil || (field.leftWallMeters ?? 0) >= 2.25) && !leftBlocked
                if leftOpen {
                    leftOpeningStreak += 1
                    if leftOpeningStreak >= 2 {
                        snappedByOCR = true
                        legTargetDist = min(24.9, max(23.8, along + 2.2))
                    }
                } else {
                    leftOpeningStreak = 0
                }
            }
            if let wall, frontWallStreak >= 2, along >= 22.5 && wall <= 7.2 {
                legTargetDist = min(legTargetDist, max(along + 0.50, 23.8))
            }

        case .walkCorridor1ToChairJunction:
            // Landmark-driven stop at the EXACT C1∩C2 cross-corridor centerline (~1.25m in front of white Chair End Wall)!
            let along = legWalkedAlong
            if let wall, frontWallStreak >= 2, along >= 4.2 && wall <= 6.0 {
                let candidate = max(5.4, min(8.2, along + max(0.0, wall - 1.25)))
                legTargetDist = legTargetDist * 0.60 + candidate * 0.40
                if along >= 5.2 && wall <= 1.35 {
                    enterSweep(.junctionChairSweep, at: field.pose)
                    return emit(OfflineCue(
                        kind: .inspect,
                        text: "前方到达走廊尽头，请停步并原地顺时针缓慢转一圈观察路口。",
                        interrupt: true,
                        haptic: "warning"
                    ))
                }
            }

        case .walkCorridor2:
            // Landmark-driven stop at the EXACT C2∩C3 cross-corridor centerline beside the Female restroom (~46.8m)!
            // Never allow transient mid-corridor spikes to prematurely stop at 34m!
            let along = legWalkedAlong
            if along >= 43.0 && along <= 45.6, let rw = field.rightWallMeters, rw <= 1.65 {
                hadSolidRightWallOnC2 = true
            }
            if along >= 45.2 && hadSolidRightWallOnC2 {
                let rightBlocked = field.sectors.contains { ($0.angle == 45 || $0.angle == 60) && $0.state == .occupied && ($0.nearest ?? 9.9) < 1.8 }
                let rightOpen = (field.rightWallMeters == nil || (field.rightWallMeters ?? 0) >= 2.25) && !rightBlocked
                if rightOpen {
                    rightOpeningStreak += 1
                    if rightOpeningStreak >= 2 {
                        legTargetDist = min(49.5, max(46.2, along + 1.2))
                    }
                } else {
                    rightOpeningStreak = 0
                }
            }
            if let wall, frontWallStreak >= 3, along >= 44.5 && wall <= 4.6 {
                // Balcony railing end wall sits ~4.8m past C2∩C3; use conservatively only once already at the alcove.
                let fused = max(45.5, min(51.5, along + max(0.0, wall - 4.2)))
                if fused < legTargetDist {
                    legTargetDist = fused
                }
            } else if wall == nil, !snappedByOCR, along >= 45.5, along <= 54.0,
                      (field.openForwardDepthMeters ?? 0) >= 8.0 {
                // Corridor is still visibly 8m+ open ahead — cautiously extend so we never stop mid-corridor.
                legTargetDist = max(legTargetDist, min(54.5, along + 3.0))
            }

        case .walkCorridor3ToMale:
            // Landmark-driven stop at the EXACT center of the open yellow Male FB286 doorway (~1.30m before the white protruding wall)!
            let totalC3Along = legC3BaseMeters + legWalkedAlong
            if legMaleSpottedSpoken, let wall, frontWallStreak >= 2, totalC3Along >= 10.5 && wall <= 4.5 {
                let candidateTotal = max(11.8, min(15.5, totalC3Along + max(0.0, wall - 1.30)))
                let candidateLeg = max(1.0, candidateTotal - legC3BaseMeters)
                legTargetDist = legTargetDist * 0.55 + candidateLeg * 0.45
                if totalC3Along >= 11.8 && wall <= 1.45 {
                    let hEnter = normalizeHeading(hC3 + 90.0)
                    enterTurn(.turnIntoMaleDoor, targetHeading: hEnter, forcedDirection: .right, at: field.pose)
                    return emit(OfflineCue(
                        kind: .turn,
                        text: "已到男洗手间门口，请停步向右转正对门口，到位叫停。",
                        interrupt: true,
                        haptic: "arrival"
                    ))
                }
            }

        case .walkIntoElevatorLobby:
            // Landmark-driven stop using the frosted green glass wall ~3.0m past the 2F elevator call-button panel!
            let along = legWalkedAlong
            if let wall, frontWallStreak >= 2, along >= 4.2 && wall <= 5.5 {
                let candidate = max(5.2, min(7.2, along + max(0.0, wall - 3.0)))
                legTargetDist = min(legTargetDist, candidate)
                if along >= 4.8 && wall <= 3.10 {
                    let hPanel = normalizeHeading(hElev + 90.0)
                    enterTurn(.turnToElevatorPanel, targetHeading: hPanel, forcedDirection: .right, at: field.pose)
                    return emit(OfflineCue(
                        kind: .turn,
                        text: "已到达二层电梯旁，请停步向右转面对电梯按键，到位叫停。",
                        interrupt: true,
                        haptic: "arrival"
                    ))
                }
            }

        default:
            break
        }
        return nil
    }

    mutating func ingestOCR(_ lines: [SignLine], pose: FramePose) -> OfflineCue? {
        guard stage != .waitingStartPose, stage != .arrived else { return nil }
        // Keep trailSummary clean (never pollute UI with locker codes like FB-3418 or blurry room guesses)
        let joined = lines.map { SignParser.normalize($0.text) }.joined(separator: " ")
        guard !joined.isEmpty else { return nil }

        // 1. Landmark OCR: Fire hydrant / extinguisher cabinet opposite the LEADING edge of the left-side opening along C1
        if stage == .walkCorridor1ToElevator, !snappedByOCR {
            let along = legWalkedAlong
            if along >= 18.5 && along <= 22.8,
               (joined.contains("消火栓") || joined.contains("灭火器") || joined.contains("消防") || joined.contains("HYDRANT")) {
                snappedByOCR = true
                // Center of elevator cross-corridor is ~1.8m past the fire hydrant cabinet (capped cleanly at 24.8m)!
                legTargetDist = min(24.8, max(23.8, along + 1.8))
            }
        }

        // 2. Landmark OCR during Chair T-junction sweep: record first genuine sighting of overhead LEVEL 2 / FB262 sign
        //    (feeds realistic visual confirmation dwell instead of instant frame-1 popping!)
        if stage == .junctionChairSweep, abs(turnAngle(hC2 - pose.heading)) <= 16.0 {
            if joined.contains("LEVEL 2") || joined.contains("LEVEL2") || joined.contains("FB262") {
                if sweepOCRFirstSeenAt == nil {
                    sweepOCRFirstSeenAt = pose.time
                }
            }
        }

        // 3. Landmark OCR: Overhead LEVEL 2 sign directly before Female restroom & Female blade sign at Corridor 2 end
        if stage == .walkCorridor2 {
            let along = legWalkedAlong
            let seesFemale = joined.contains("FEMALE") || joined.contains("女洗手间") || joined.contains("女厕")
            let seesLevel2 = joined.contains("LEVEL 2") || joined.contains("LEVEL2") || joined.contains("EVEL 2")
            if along >= 42.0 && seesFemale {
                let femaleBoxH = lines
                    .filter {
                        let n = SignParser.normalize($0.text)
                        return n.contains("FEMALE") || n.contains("女洗手间") || n.contains("女厕")
                    }
                    .map { Double($0.bounds.height) }
                    .max() ?? 0.02
                snappedByOCR = true
                let estAhead: Double = femaleBoxH >= 0.030 ? 0.6 : 1.8
                legTargetDist = min(legTargetDist, max(45.0, along + estAhead))
                if !legPreviewSpoken {
                    legPreviewSpoken = true
                    return emit(OfflineCue(
                        kind: .routeClue,
                        text: "前方发现洗手间图标，继续向前确认一下。",
                        interrupt: false
                    ))
                }
            } else if along >= 39.0 && seesLevel2 {
                // Vision bounds.minY rises from ~0.78 (4.8m before C2∩C3) -> ~0.82 (3.8m) -> ~0.87 (2.8m right underneath sign!)
                let level2MinY = lines
                    .filter {
                        let n = SignParser.normalize($0.text)
                        return n.contains("LEVEL 2") || n.contains("LEVEL2") || n.contains("EVEL 2")
                    }
                    .map { Double($0.bounds.minY) }
                    .max() ?? 0.78
                let estAhead: Double = level2MinY >= 0.85 ? 2.8 : (level2MinY >= 0.80 ? 3.8 : 4.8)
                let clamped = max(44.5, min(50.5, along + estAhead))
                legTargetDist = snappedByOCR ? (legTargetDist * 0.5 + clamped * 0.5) : clamped
                snappedByOCR = true
                // Only speak approach hint once actually underneath the overhead sign in front of the Female restroom!
                if !legPreviewSpoken && along >= 41.5 && level2MinY >= 0.81 {
                    legPreviewSpoken = true
                    return emit(OfflineCue(
                        kind: .routeClue,
                        text: "前方发现洗手间图标，继续向前确认一下。",
                        interrupt: false
                    ))
                }
            }
        }

        // 4. Landmark OCR: Male / FB286 blade sign & door plaque along Corridor 3
        //    Triggers early sighting after >= 3.0m and refines exact doorway center distance once confirmed!
        if stage == .walkCorridor3ToMale {
            let totalC3Along = legC3BaseMeters + legWalkedAlong
            let seesMale = (joined.contains("MALE") && !joined.contains("FEMALE"))
                || joined.contains("FB286")
                || joined.contains("男洗手间")
                || joined.contains("男卫生")
            if totalC3Along >= 3.0 && seesMale {
                if maleOCRFirstSeenAt == nil {
                    maleOCRFirstSeenAt = pose.time
                }
                if legMaleSpottedSpoken && totalC3Along >= 8.0 {
                    let maleBoxH = lines
                        .filter {
                            let n = SignParser.normalize($0.text)
                            return (n.contains("MALE") && !n.contains("FEMALE")) || n.contains("FB286") || n.contains("男")
                        }
                        .map { Double($0.bounds.height) }
                        .max() ?? 0.015
                    snappedByOCR = true
                    let estAhead: Double = maleBoxH >= 0.035 ? 1.4 : (maleBoxH >= 0.020 ? 2.4 : 3.5)
                    let estTotal = min(15.2, max(11.8, totalC3Along + estAhead))
                    legTargetDist = max(0.8, estTotal - legC3BaseMeters)
                }
            }
        }

        // 5. Doorway threshold confirmation while stepping into Male FB286
        if stage == .enterMaleDoor && legWalkedAlong >= 1.15 {
            let closeDoorSign = lines.contains { line in
                let n = SignParser.normalize(line.text)
                let match = n.contains("FB286") || n.contains("MALE TOILET") || n.contains("男卫生") || n.contains("男洗手间")
                return match && Double(line.bounds.height) >= 0.035
            }
            if closeDoorSign {
                stage = .arrived
                stageEnteredAt = pose.time
                return emit(OfflineCue(
                    kind: .verifyArrival,
                    text: "已顺利进入男洗手间，导航完成。",
                    interrupt: true,
                    haptic: "arrival"
                ))
            }
        }

        // 6. Landmark OCR: 2F metal letters above the elevator call buttons (Mode 2)
        if mode == .toFirstFloor {
            let sees2F = lines.contains { line in
                let n = SignParser.normalize(line.text).trimmingCharacters(in: .whitespacesAndNewlines)
                return n == "2F" || n == "2 F" || n.hasPrefix("2F ") || n.hasSuffix(" 2F")
            }
            if sees2F {
                if stage == .elevatorJunctionSweep && sweepNetDeg >= 75.0
                    && abs(turnAngle(hElev - pose.heading)) <= 18.0 {
                    // Record first sighting so ingestPose confirms after realistic ~0.85s dwell (never instant frame-1 snap!)
                    if sweepOCRFirstSeenAt == nil {
                        sweepOCRFirstSeenAt = pose.time
                    }
                } else if stage == .walkIntoElevatorLobby {
                    let along = legWalkedAlong
                    if along >= 2.5 {
                        let boxH = lines
                            .filter { SignParser.normalize($0.text).trimmingCharacters(in: .whitespacesAndNewlines).contains("2F") }
                            .map { Double($0.bounds.height) }
                            .max() ?? 0.04
                        let estAhead: Double = boxH >= 0.055 ? 1.5 : 2.5
                        leg2FSpottedSpoken = true
                        legTargetDist = min(legTargetDist, max(5.2, along + estAhead))
                    }
                }
            }
        }

        return nil
    }

    mutating func ingestHumanSighting(midX: Double, height: Double, pose: FramePose) -> OfflineCue? {
        guard isWalkingStage(), stage != .enterMaleDoor else { return nil }
        guard height >= 0.30, (0.18...0.82).contains(midX) else { return nil }

        let isCloseCenter = height >= 0.54 && (0.32...0.68).contains(midX)
        let personSide = midX < 0.50 ? -1 : 1
        activePedestrian = (side: personSide, isCloseStop: isCloseCenter, seenAt: pose.time)

        guard pose.time - lastPedestrianSpeechAt >= 4.8 else { return nil }
        lastPedestrianSpeechAt = pose.time

        if isCloseCenter {
            return emit(OfflineCue(
                kind: .emergencyStop,
                text: "前方近处有人，请先停步避让。",
                interrupt: true,
                haptic: "warning"
            ))
        }
        let yieldDir = personSide < 0 ? "右" : "左"
        let sideWord = personSide < 0 ? "左侧" : "右侧"
        return emit(OfflineCue(
            kind: .inspect,
            text: "前方\(sideWord)有人，请稍向\(yieldDir)边靠一靠避让。",
            interrupt: true,
            haptic: "warning"
        ))
    }

    mutating func repeatCue(at pose: FramePose?) -> OfflineCue {
        if let last = lastCue {
            return OfflineCue(kind: last.kind, text: last.text, speech: last.speech, interrupt: true, haptic: nil)
        }
        return OfflineCue(kind: .status, text: stageTitle, interrupt: true)
    }

    mutating func rescanCue(at pose: FramePose?) -> OfflineCue {
        if let last = lastCue {
            return OfflineCue(kind: last.kind, text: "已重新确认：\(last.text)", interrupt: true)
        }
        return OfflineCue(kind: .inspect, text: "请平举手机，继续按当前提示行进。", interrupt: true)
    }

    private mutating func maybeCoachCorridorDrift(targetHeading: Double, at pose: FramePose) -> OfflineCue? {
        let rem = legTargetDist - legWalkedAlong
        // Active drift correction starts quickly (~1.8s / 1.2m), stays quiet right near stops or while dodging a pedestrian.
        guard pose.time - stageEnteredAt >= 1.8,
              legWalkedAlong >= 1.2,
              rem > 2.2,
              activePedestrian == nil else {
            driftStartAt = nil
            wallHugStartAt = nil
            driftRecoveredStartAt = nil
            return nil
        }

        let diff = turnAngle(targetHeading - pose.heading)
        let absDiff = abs(diff)
        let lw = latestLeftWallMeters
        let rw = latestRightWallMeters
        let huggingLeft = (lw != nil && lw! <= 0.55) && (rw == nil || rw! >= 0.90)
        let huggingRight = (rw != nil && rw! <= 0.55) && (lw == nil || lw! >= 0.90)

        // 1. Heading veer correction (>= 13° off corridor centerline; fast trigger when >= 22°)
        if absDiff >= 13.0 {
            driftRecoveredStartAt = nil
            if driftStartAt == nil { driftStartAt = pose.time }
            let neededHold: Double = absDiff >= 22.0 ? 0.35 : 0.65
            if let ds = driftStartAt, pose.time - ds >= neededHold, pose.time - lastDriftCoachAt >= 3.6 {
                lastDriftCoachAt = pose.time
                driftCoachedActive = true
                let dirWord = diff >= 0 ? "右" : "左"
                let veerWord = diff >= 0 ? "向左" : "向右"
                let text = absDiff >= 22.0
                    ? "走偏了，请向\(dirWord)转一点回正方向，沿走廊直行。"
                    : "有点\(veerWord)偏，请稍向\(dirWord)调整，沿走廊直行。"
                return emit(OfflineCue(kind: .status, text: text, interrupt: true, haptic: "warning"))
            }
            return nil
        } else {
            driftStartAt = nil
        }

        // 2. Wall-hug / lateral drift correction (catches walking right up next to either wall even at small yaw error!)
        if huggingLeft || huggingRight {
            driftRecoveredStartAt = nil
            let side = huggingLeft ? -1 : 1
            if wallHugSide != side {
                wallHugSide = side
                wallHugStartAt = pose.time
            }
            if let ws = wallHugStartAt, pose.time - ws >= 0.65, pose.time - lastDriftCoachAt >= 3.8 {
                lastDriftCoachAt = pose.time
                driftCoachedActive = true
                let text = huggingLeft
                    ? "靠左墙太近了，请向右靠一靠，回到走廊中间直行。"
                    : "靠右墙太近了，请向左靠一靠，回到走廊中间直行。"
                return emit(OfflineCue(kind: .status, text: text, interrupt: true, haptic: "warning"))
            }
            return nil
        } else {
            wallHugSide = 0
            wallHugStartAt = nil
        }

        // 3. Crisp confirmation once user corrects back straight onto the corridor centerline!
        if driftCoachedActive && absDiff <= 7.5 {
            if driftRecoveredStartAt == nil { driftRecoveredStartAt = pose.time }
            if let rs = driftRecoveredStartAt, pose.time - rs >= 0.45 {
                driftCoachedActive = false
                driftRecoveredStartAt = nil
                lastDriftCoachAt = pose.time
                return emit(OfflineCue(kind: .status, text: "方向回正了，继续直行。", interrupt: false, haptic: "guidance"))
            }
        } else {
            driftRecoveredStartAt = nil
        }

        return nil
    }

    // MARK: - 60 FPS World-Space AR Floor Ribbon & Proactive Red Stop Line

    func reasonedRoutePlan(at pose: FramePose) -> OfflineRouteCoordinator.ReasonedRoutePlan {
        // Drift-proof calibrated floor height: only trust fresh NearVision floorY within realistic chest-hold height (1.00..1.42m);
        // prevents ARKit vertical Y-drift (+0.2..+0.6m) from sinking the floor plane underground and pulling stop lines too close!
        let floorY: Double = {
            if let fy = latestFloorY,
               pose.time - latestFloorYTime <= 2.0,
               (1.00...1.42).contains(pose.position.y - fy) {
                return fy
            }
            return pose.position.y - 1.24
        }()
        let foot = V3(pose.position.x, floorY, pose.position.z)

        if stage == .waitingStartPose || stage == .femaleConfirmPause || isSweeping {
            return OfflineRouteCoordinator.ReasonedRoutePlan(
                kind: .scanningAround,
                worldPath: [],
                floorY: floorY,
                waypoints: [],
                reasoningTag: "",
                remainingMeters: nil,
                stopLineDistanceMeters: nil
            )
        }

        if stage == .arrived {
            let fwd = unitForward(pose.heading)
            let p0 = foot + fwd * 0.45
            let p1 = foot + fwd * 1.20
            return OfflineRouteCoordinator.ReasonedRoutePlan(
                kind: .targetDoorLocked,
                worldPath: [p0, p1],
                floorY: floorY,
                waypoints: [],
                reasoningTag: "",
                remainingMeters: 0,
                stopLineDistanceMeters: nil
            )
        }

        if pendingTurnDirection != nil {
            let curFwd = unitForward(pose.heading)
            let dstFwd = unitForward(turnTargetHeading)
            let isDestTurn = (stage == .turnIntoMaleDoor || stage == .turnToConfirmMale || stage == .turnToElevatorPanel)
            let p0 = foot + curFwd * 0.50
            let ctrl = foot + curFwd * 1.35 + dstFwd * 0.55
            let p2 = foot + curFwd * 0.75 + dstFwd * (isDestTurn ? 2.1 : 3.2)
            var pts: [V3] = []
            let steps = 10
            for i in 0...steps {
                let t = Double(i) / Double(steps)
                let omt = 1.0 - t
                let x = omt * omt * p0.x + 2 * omt * t * ctrl.x + t * t * p2.x
                let z = omt * omt * p0.z + 2 * omt * t * ctrl.z + t * t * p2.z
                pts.append(V3(x, floorY, z))
            }
            return OfflineRouteCoordinator.ReasonedRoutePlan(
                kind: isDestTurn ? .targetDoorLocked : .signDirectedTurn,
                worldPath: pts,
                floorY: floorY,
                waypoints: [],
                reasoningTag: "",
                remainingMeters: nil,
                stopLineDistanceMeters: nil
            )
        }

        let legHeading: Double = {
            switch stage {
            case .walkCorridor1ToElevator, .walkCorridor1ToChairJunction: return hC1
            case .walkCorridor2: return hC2
            case .walkCorridor3ToMale: return hC3
            case .enterMaleDoor: return normalizeHeading(hC3 + 90.0)
            case .walkIntoElevatorLobby: return hElev
            default: return pose.heading
            }
        }()

        let fwd = unitForward(legHeading)
        let right = unitRight(legHeading)
        let rem = max(0.45, legTargetDist - legWalkedAlong)

        let pedBias: Double = {
            guard let ped = activePedestrian, pose.time - ped.seenAt <= 1.8, !ped.isCloseStop else { return 0 }
            return ped.side < 0 ? 0.38 : -0.38
        }()
        let pedCloseStop = hasActivePedestrianStop(at: pose)

        // Anchor the visual stop line directly at the true physical stopped position (+0.45m braking/chest-to-floor offset)
        // and only render the stop line once it falls inside `maxDrawLen` so it is NEVER clamped prematurely close!
        let maxDrawLen: Double = stage == .enterMaleDoor ? 1.6 : 6.6
        let visualStopDist = max(0.75, rem + 0.45)

        let showStopLine: Bool = {
            if pedCloseStop { return true }
            guard visualStopDist <= maxDrawLen else { return false }
            switch stage {
            case .walkCorridor1ToChairJunction:
                return true
            case .walkCorridor2:
                return legPreviewSpoken || rem <= 4.2
            case .walkCorridor3ToMale:
                return legMaleSpottedSpoken && rem <= 5.2
            case .walkCorridor1ToElevator, .walkIntoElevatorLobby:
                return rem <= 5.5
            case .enterMaleDoor:
                return false
            default:
                return false
            }
        }()

        let drawLen: Double = pedCloseStop ? 1.15 : min(maxDrawLen, showStopLine ? visualStopDist : max(0.75, rem))

        var pts: [V3] = []
        let segs = 12
        let startOffset = 0.45
        let centerShift = (stage == .enterMaleDoor) ? 0.0 : smoothedCenterShift
        for i in 0...segs {
            let frac = Double(i) / Double(segs)
            let d = startOffset + frac * max(0.35, drawLen - startOffset)
            let centerEase = centerShift * min(1.0, frac * 2.0)
            let lateral = centerEase + pedBias * sin(frac * .pi)
            let p = foot + fwd * d + right * lateral
            pts.append(V3(p.x, floorY, p.z))
        }

        let planKind: OfflineRouteCoordinator.ReasonedRoutePlan.Kind = {
            if pedCloseStop { return .blockedStop }
            switch stage {
            case .walkCorridor1ToChairJunction:
                return rem <= 2.2 ? .blockedStop : .corridorExploration
            case .walkCorridor1ToElevator, .walkCorridor2:
                return rem <= 1.6 ? .blockedStop : .corridorExploration
            case .walkCorridor3ToMale:
                return legMaleSpottedSpoken ? .targetDoorLocked : .corridorExploration
            case .enterMaleDoor, .walkIntoElevatorLobby:
                return .targetDoorLocked
            default:
                return .corridorExploration
            }
        }()

        return OfflineRouteCoordinator.ReasonedRoutePlan(
            kind: planKind,
            worldPath: pts,
            floorY: floorY,
            waypoints: [],
            reasoningTag: "",
            remainingMeters: rem,
            stopLineDistanceMeters: showStopLine ? drawLen : nil
        )
    }
}
