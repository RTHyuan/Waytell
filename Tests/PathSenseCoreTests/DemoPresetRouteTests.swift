import XCTest
@testable import PathSenseCore

final class DemoPresetRouteTests: XCTestCase {
    private let session = UUID()
    private var frameNo = 0

    private func pose(x: Double, z: Double, heading: Double, time: Double, tracking: String = "normal") -> FramePose {
        frameNo += 1
        let h = heading * .pi / 180.0
        let ch = cos(h), sh = sin(h)
        return FramePose(
            id: FrameID(session: session, world: 1, frame: frameNo),
            time: time,
            transform: [ch, 0, sh, 0, 0, 1, 0, 0, -sh, 0, ch, 0, x, 1.38, z, 1],
            intrinsics: [1000, 0, 0, 0, 1000, 0, 540, 960, 1],
            width: 1080, height: 1920, exif: 6, tracking: tracking
        )
    }

    private func finishTwoBeatTurn(_ ctrl: inout DemoPresetController, x: Double, z: Double, targetHeading: Double, t: inout Double) -> (stopCue: OfflineCue?, walkCue: OfflineCue?) {
        t += 0.6
        let stopCue = ctrl.ingestPose(pose(x: x, z: z, heading: targetHeading, time: t))
        t += 0.8
        let walkCue = ctrl.ingestPose(pose(x: x, z: z, heading: targetHeading, time: t))
        return (stopCue, walkCue)
    }

    func testRestroomModeFullEndToEndWalkWithLandmarkSnappingAndZeroElevatorSpoiler() {
        var ctrl = DemoPresetController(mode: .restroom, destinationText: "男洗手间")
        var t = 0.0
        var x = 0.0
        var z = 0.0
        var h = 0.0

        // 1. Start pose -> triggers initial 360° sweep
        let cStart = ctrl.ingestPose(pose(x: x, z: z, heading: h, time: t))
        XCTAssertNotNil(cStart)
        XCTAssertEqual(ctrl.stage, .initialSweep)

        // 2. Smooth 60Hz-like clockwise sweep (0.5° per 0.017s step = ~30°/s -> must NOT emit false pause nudge!)
        var sawHalfwayPrompt = false
        var sawFalsePauseNudge = false
        for step in 1...700 {
            t += 0.017
            h += 0.5
            let p = pose(x: x, z: z, heading: h, time: t)
            let normH = turnAngle(h)
            if step % 15 == 0 {
                if abs(turnAngle(normH - 41.0)) <= 10.0 {
                    var nf = NearField(pose: p, visible: true, sectors: [], hazards: [])
                    nf.openForwardDepthMeters = 9.5
                    nf.corridorWallHeading = 41.0
                    _ = ctrl.ingestNear(nf)
                } else if abs(turnAngle(normH - 80.0)) <= 12.0 {
                    var nf = NearField(pose: p, visible: true, sectors: [Sector(angle: 0, state: .occupied, nearest: 1.0)], hazards: [])
                    nf.frontBlockingPlaneMeters = 1.0
                    _ = ctrl.ingestNear(nf)
                }
            }
            if let cue = ctrl.ingestPose(p) {
                if cue.text.contains("已转过半圈") { sawHalfwayPrompt = true }
                if cue.text.contains("继续顺时针慢转一圈") { sawFalsePauseNudge = true }
            }
            if ctrl.stage != .initialSweep { break }
        }
        XCTAssertTrue(sawHalfwayPrompt, "360° sweep MUST announce '已转过半圈'!")
        XCTAssertFalse(sawFalsePauseNudge, "Smooth 60Hz turning MUST NOT falsely trigger paused-sweep nudge!")
        XCTAssertEqual(ctrl.stage, .turnToCorridor1)
        XCTAssertEqual(ctrl.pendingTurnDirection, .right)

        // 3. Two-beat guided turn onto +41°
        let (stop1, walk1) = finishTwoBeatTurn(&ctrl, x: x, z: z, targetHeading: 41.0, t: &t)
        XCTAssertEqual(stop1?.text, "到位，停！")
        XCTAssertEqual(stop1?.haptic, "arrival")
        XCTAssertNotNil(walk1)
        XCTAssertEqual(ctrl.stage, .walkCorridor1ToElevator)

        // 4. Walk Corridor 1 (+41°): MUST NOT stop at 15.1m (glass bridge) OR at 22.0m (leading edge of elevator hall)!
        //    Must stop dead-center in the elevator cross-corridor (~23.8..24.5m)!
        let radC1 = 41.0 * .pi / 180.0
        let dxC1 = sin(radC1), dzC1 = -cos(radC1)
        var sawEarlyStopLineAtOpening = false
        var openingSpokenText = ""
        var elevStopDist = 0.0
        for step in 1...38 {
            t += 0.7
            x += dxC1 * 0.75
            z += dzC1 * 0.75
            let dist = Double(step) * 0.75
            let p = pose(x: x, z: z, heading: 41.0, time: t)
            if dist <= 22.5 {
                XCTAssertEqual(ctrl.stage, .walkCorridor1ToElevator, "Must NOT stop early before cross-corridor center (dist=\(dist))!")
            }
            if dist >= 15.0 && dist <= 20.5 {
                var nf = NearField(pose: p, visible: true, sectors: [], hazards: [])
                nf.leftWallMeters = 1.15 // Wood-slat left wall
                _ = ctrl.ingestNear(nf)
            } else if dist >= 21.2 && dist <= 23.0 {
                // Left wall suddenly opens at the leading edge (~21.5m); center of cross-corridor is +2.4m deeper!
                var nf = NearField(pose: p, visible: true, sectors: [], hazards: [])
                nf.leftWallMeters = nil
                _ = ctrl.ingestNear(nf)
            }
            if ctrl.stage == .walkCorridor1ToElevator && ctrl.reasonedRoutePlan(at: p).stopLineDistanceMeters != nil {
                sawEarlyStopLineAtOpening = true
            }
            if let c = ctrl.ingestPose(p) {
                XCTAssertFalse(c.text.contains("电梯"), "Must pretend NOT to know the side opening is an elevator lobby!")
                if ctrl.stage == .elevatorLookLeft {
                    openingSpokenText = c.text
                    elevStopDist = dist
                    break
                }
            }
        }
        XCTAssertTrue(sawEarlyStopLineAtOpening)
        XCTAssertEqual(ctrl.stage, .elevatorLookLeft)
        XCTAssertGreaterThanOrEqual(elevStopDist, 23.2, "Must stop at center of elevator cross-corridor, not leading edge!")
        XCTAssertTrue(openingSpokenText.contains("通道"))
        XCTAssertFalse(openingSpokenText.contains("电梯"))

        // 5. Turn LEFT 90° (-49°), hold natural 1.5s+ observation pause facing elevator lobby -> turn right back
        t += 0.6
        let leftStop = ctrl.ingestPose(pose(x: x, z: z, heading: -49.0, time: t))
        XCTAssertEqual(leftStop?.text, "到位，停！")
        t += 1.4
        XCTAssertNil(ctrl.ingestPose(pose(x: x, z: z, heading: -49.0, time: t)), "Must hold natural 1.5s+ pause facing elevator lobby!")
        t += 0.85
        let backRightCue = ctrl.ingestPose(pose(x: x, z: z, heading: -49.0, time: t))
        XCTAssertNotNil(backRightCue)
        XCTAssertTrue(backRightCue!.text.contains("未发现洗手间线索"))
        XCTAssertEqual(ctrl.stage, .elevatorTurnBackRight)

        // 6. Turn RIGHT back to Corridor 1 (+41°) -> walk toward Chair T-junction center C1∩C2 (~6.5m, wall ~1.3m ahead)!
        _ = finishTwoBeatTurn(&ctrl, x: x, z: z, targetHeading: 41.0, t: &t)
        XCTAssertEqual(ctrl.stage, .walkCorridor1ToChairJunction)

        var chairWalked = 0.0
        for step in 1...14 {
            t += 0.6
            x += dxC1 * 0.65
            z += dzC1 * 0.65
            chairWalked = Double(step) * 0.65
            let p = pose(x: x, z: z, heading: 41.0, time: t)
            _ = ctrl.ingestPose(p)
            // White wall behind chair is ~7.7m from elevator center (~1.25m past C1∩C2)
            let wallAhead = max(1.1, 7.7 - chairWalked)
            if wallAhead <= 5.8 {
                var nf = NearField(pose: p, visible: true, sectors: [], hazards: [])
                nf.approachingFrontWallMeters = wallAhead
                _ = ctrl.ingestNear(nf)
            }
            if chairWalked <= 5.0 {
                XCTAssertEqual(ctrl.stage, .walkCorridor1ToChairJunction, "Must NOT stop early before C1∩C2 center!")
            }
            if ctrl.stage == .junctionChairSweep { break }
        }
        XCTAssertEqual(ctrl.stage, .junctionChairSweep)
        XCTAssertGreaterThanOrEqual(chairWalked, 5.8, "Chair stop must reach C1∩C2 cross-corridor centerline!")

        // 7. Clockwise scan at Chair T-junction: MUST NOT snap instantaneously at -69° (fire-alarm pillar);
        //    must require tight alignment onto -49° + realistic recognition dwell (~0.95s)!
        h = 41.0
        for _ in 1...17 { // spins +255° to -64° (296° -> -64°, 15° off C2)
            t += 0.5
            h += 15.0
            _ = ctrl.ingestPose(pose(x: x, z: z, heading: h, time: t))
            XCTAssertEqual(ctrl.stage, .junctionChairSweep, "Must NOT snap prematurely while still facing the corner pillar!")
        }
        // Align squarely onto Corridor 2 (-49°) and dwell ~1.0s while genuinely reading the overhead sign
        t += 0.5
        _ = ctrl.ingestPose(pose(x: x, z: z, heading: -49.0, time: t))
        XCTAssertEqual(ctrl.stage, .junctionChairSweep, "Must NOT snap on frame 1 without recognition dwell!")
        t += 1.05
        let signCue = ctrl.ingestPose(pose(x: x, z: z, heading: -49.0, time: t))
        XCTAssertNotNil(signCue)
        XCTAssertTrue(signCue!.text.contains("洗手间图标"))
        XCTAssertEqual(ctrl.stage, .walkCorridor2)

        // 8. Walk along Corridor 2 (-49°):
        //    - MUST ignore a single-frame center-sector ghost spike at 34.5m!
        //    - MUST NOT speak approach hint until right under the hanging LEVEL 2 sign (>= 41.5m, minY >= 0.81)!
        //    - MUST stop dead-center at C2∩C3 (~46.8m)!
        let radC2 = -49.0 * .pi / 180.0
        let dxC2 = sin(radC2), dzC2 = -cos(radC2)
        var previewDistC2: Double? = nil
        var femaleStopDist = 0.0
        for step in 1...62 {
            t += 0.7
            x += dxC2 * 0.85
            z += dzC2 * 0.85
            let dist = Double(step) * 0.85
            let p = pose(x: x, z: z, heading: -49.0, time: t)
            if step == 18 {
                let pedCue = ctrl.ingestHumanSighting(midX: 0.32, height: 0.40, pose: p)
                XCTAssertNotNil(pedCue)
                XCTAssertTrue(pedCue!.text.contains("右"))
            }
            // Inject the exact 204220 34.5m transient center-sector spike!
            if abs(dist - 34.85) < 0.5 {
                let ghostNF = NearField(pose: p, visible: true, sectors: [Sector(angle: 0, state: .occupied, nearest: 2.1)], hazards: [])
                _ = ctrl.ingestNear(ghostNF)
            }
            // Far LEVEL 2 read at ~41.6m (minY=0.78) must calibrate target WITHOUT prematurely speaking!
            if abs(dist - 41.65) < 0.5 {
                let farCue = ctrl.ingestOCR([SignLine("LEVEL 2", confidence: 0.85, bounds: CGRect(x: 0.58, y: 0.78, width: 0.06, height: 0.015))], pose: p)
                XCTAssertNil(farCue, "Far LEVEL 2 sign must NOT speak preview before walking underneath it!")
            }
            // Directly under hanging LEVEL 2 sign at ~43.35m (minY=0.83) -> NOW speak approach hint!
            if abs(dist - 43.35) < 0.5 {
                if let underCue = ctrl.ingestOCR([SignLine("LEVEL 2", confidence: 0.90, bounds: CGRect(x: 0.59, y: 0.83, width: 0.08, height: 0.02))], pose: p) {
                    if underCue.text.contains("洗手间图标") { previewDistC2 = dist }
                }
            }
            if dist < 44.5 {
                XCTAssertEqual(ctrl.stage, .walkCorridor2, "Must NOT stop prematurely before Female alcove C2∩C3!")
            }
            if let c = ctrl.ingestPose(p) {
                if c.text.contains("洗手间图标") && previewDistC2 == nil { previewDistC2 = dist }
            }
            if ctrl.stage == .femaleConfirmPause {
                femaleStopDist = dist
                break
            }
        }
        XCTAssertNotNil(previewDistC2)
        XCTAssertGreaterThanOrEqual(previewDistC2 ?? 0, 42.5, "Must wait until under the hanging sign before Female restroom!")
        XCTAssertEqual(ctrl.stage, .femaleConfirmPause)
        XCTAssertGreaterThanOrEqual(femaleStopDist, 45.8, "Must stop at C2∩C3 cross-corridor center (~46.8m)!")

        // Natural 1.5s+ observation pause at Female restroom -> MUST say "未发现男洗手间" (NOT "女洗手间"!) and sweep FULL 360°!
        t += 1.4
        XCTAssertNil(ctrl.ingestPose(pose(x: x, z: z, heading: -49.0, time: t)))
        XCTAssertEqual(ctrl.stage, .femaleConfirmPause)
        t += 1.0
        let femaleConfirmCue = ctrl.ingestPose(pose(x: x, z: z, heading: -49.0, time: t))
        XCTAssertNotNil(femaleConfirmCue)
        XCTAssertTrue(femaleConfirmCue!.text.contains("未发现男洗手间"))
        XCTAssertFalse(femaleConfirmCue!.text.contains("女洗手间"))
        XCTAssertEqual(ctrl.stage, .femaleJunctionSweep)

        // 9. Slight left hand wobble (-0.5°) at Female sweep must still default to 顺时针 (NEVER 逆时针!),
        //    MUST NOT exit early at 90° — must finish FULL 360° scan, then prompt RIGHT turn into Corridor 3!
        t += 0.5
        _ = ctrl.ingestPose(pose(x: x, z: z, heading: -49.5, time: t))
        XCTAssertEqual(ctrl.sweepSpinSign, 1, "Tiny negative wobble must still default sweepSpinSign to clockwise (+1)!")
        h = -49.0
        var c3TurnCue: OfflineCue? = nil
        for step in 1...25 {
            t += 0.5
            h += 15.0
            let cue = ctrl.ingestPose(pose(x: x, z: z, heading: h, time: t))
            if step <= 20 {
                XCTAssertEqual(ctrl.stage, .femaleJunctionSweep, "Must complete FULL 360° scan at Female junction before turning right!")
            }
            if ctrl.stage == .turnToCorridor3 {
                c3TurnCue = cue
                break
            }
        }
        XCTAssertNotNil(c3TurnCue)
        XCTAssertTrue(c3TurnCue!.text.contains("向右转"))
        XCTAssertEqual(ctrl.stage, .turnToCorridor3)
        XCTAssertEqual(ctrl.pendingTurnDirection, .right)

        // Turn right 90° onto Corridor 3 (+41°) -> starts walking to explore
        let (c3Stop, c3Walk) = finishTwoBeatTurn(&ctrl, x: x, z: z, targetHeading: 41.0, t: &t)
        XCTAssertEqual(c3Stop?.text, "到位，停！")
        XCTAssertNotNil(c3Walk)
        XCTAssertEqual(ctrl.stage, .walkCorridor3ToMale)

        // 10. Walk a short distance (~4.2m) down Corridor 3 (+41°) -> spot Male restroom on right -> stop & turn slightly right to confirm!
        var confirmTurnCue: OfflineCue? = nil
        var walkedBeforeConfirm = 0.0
        for step in 1...8 {
            t += 0.7
            x += dxC1 * 0.75
            z += dzC1 * 0.75
            walkedBeforeConfirm = Double(step) * 0.75
            if let c = ctrl.ingestPose(pose(x: x, z: z, heading: 41.0, time: t)), ctrl.stage == .turnToConfirmMale {
                confirmTurnCue = c
                break
            }
        }
        XCTAssertNotNil(confirmTurnCue)
        XCTAssertTrue(confirmTurnCue!.text.contains("发现男洗手间"))
        XCTAssertEqual(ctrl.stage, .turnToConfirmMale)
        XCTAssertEqual(ctrl.pendingTurnDirection, .right)

        // Turn slightly right (~18°, to +59°) to confirm Male restroom -> "到位，停！" -> 1.1s -> walk green-locked to Male doorway!
        t += 0.5
        let confirmStop = ctrl.ingestPose(pose(x: x, z: z, heading: 59.0, time: t))
        XCTAssertEqual(confirmStop?.text, "到位，停！")
        t += 1.15
        let confirmedWalkCue = ctrl.ingestPose(pose(x: x, z: z, heading: 58.0, time: t))
        XCTAssertNotNil(confirmedWalkCue)
        XCTAssertTrue(confirmedWalkCue!.text.contains("男洗手间"))
        XCTAssertEqual(ctrl.stage, .walkCorridor3ToMale)

        // Continue remaining ~9m along Corridor 3 (+41°) -> stops dead-center at open Male FB286 doorway (~13.2m total)!
        var sawGreenMaleLock = false
        var maleStopDist = walkedBeforeConfirm
        for step in 1...16 {
            t += 0.7
            x += dxC1 * 0.75
            z += dzC1 * 0.75
            let totalDist = walkedBeforeConfirm + Double(step) * 0.75
            let p = pose(x: x, z: z, heading: 41.0, time: t)
            if step == 7 {
                _ = ctrl.ingestOCR([SignLine("Male FB286", confidence: 0.9, bounds: CGRect(x: 0.85, y: 0.75, width: 0.04, height: 0.015))], pose: p)
            }
            _ = ctrl.ingestPose(p)
            let whiteWall = max(1.1, 14.5 - totalDist)
            if whiteWall <= 4.2 {
                var nf = NearField(pose: p, visible: true, sectors: [], hazards: [])
                nf.approachingFrontWallMeters = whiteWall
                _ = ctrl.ingestNear(nf)
            }
            if totalDist <= 12.0 {
                XCTAssertEqual(ctrl.stage, .walkCorridor3ToMale, "Must NOT stop early before doorway center!")
            }
            let plan = ctrl.reasonedRoutePlan(at: p)
            if plan.kind == .targetDoorLocked { sawGreenMaleLock = true }
            if ctrl.stage == .turnIntoMaleDoor {
                maleStopDist = totalDist
                break
            }
        }
        XCTAssertTrue(sawGreenMaleLock)
        XCTAssertEqual(ctrl.stage, .turnIntoMaleDoor)
        XCTAssertGreaterThanOrEqual(maleStopDist, 12.6, "Must stop centered in front of the open Male doorway (~13.2m)!")

        // 11. Two-beat right turn (+131°) into Male door -> step ~1.45m inside doorway -> arrived!
        let (doorStop, enterCue) = finishTwoBeatTurn(&ctrl, x: x, z: z, targetHeading: 131.0, t: &t)
        XCTAssertEqual(doorStop?.text, "到位，停！")
        XCTAssertNotNil(enterCue)
        XCTAssertEqual(ctrl.stage, .enterMaleDoor)

        let radIn = 131.0 * .pi / 180.0
        for _ in 0..<4 {
            t += 0.6
            x += sin(radIn) * 0.45
            z += -cos(radIn) * 0.45
            _ = ctrl.ingestPose(pose(x: x, z: z, heading: 131.0, time: t))
            if ctrl.isArrived { break }
        }
        XCTAssertTrue(ctrl.isArrived)
        XCTAssertEqual(ctrl.stage, .arrived)
    }

    func testToFirstFloorModeFullEndToEndWalkWithFireHydrantAnd2FLandmarks() {
        XCTAssertNotNil(Destination(wayfinding: "房间115"))
        var ctrl = DemoPresetController(mode: .toFirstFloor, destinationText: "房间115")
        var t = 0.0
        var x = 0.0
        var z = 0.0
        var h = 0.0

        // Mode 2 MUST wait 1.5s at startup before announcing Floor 2 & starting sweep!
        XCTAssertNil(ctrl.ingestPose(pose(x: x, z: z, heading: h, time: t)), "Room 115 mode must wait 1.5s before speaking!")
        XCTAssertEqual(ctrl.stage, .waitingStartPose)
        t += 1.0
        XCTAssertNil(ctrl.ingestPose(pose(x: x, z: z, heading: h, time: t)), "Still under 1.5s startup wait!")
        XCTAssertEqual(ctrl.stage, .waitingStartPose)
        t += 0.6
        let cStart = ctrl.ingestPose(pose(x: x, z: z, heading: h, time: t))
        XCTAssertNotNil(cStart)
        XCTAssertTrue(cStart!.text.contains("二层"))
        XCTAssertTrue(cStart!.text.contains("电梯"))
        XCTAssertFalse(cStart!.text.contains("FB257"))

        for _ in 1...25 {
            t += 0.5
            h += 15.0
            _ = ctrl.ingestPose(pose(x: x, z: z, heading: h, time: t))
            if ctrl.stage != .initialSweep { break }
        }
        XCTAssertEqual(ctrl.stage, .turnToCorridor1)
        _ = finishTwoBeatTurn(&ctrl, x: x, z: z, targetHeading: 35.0, t: &t)
        XCTAssertEqual(ctrl.stage, .walkCorridor1ToElevator)

        let radC1 = 35.0 * .pi / 180.0
        var elevJunctionDist = 0.0
        for step in 1...38 {
            t += 0.7
            x += sin(radC1) * 0.75
            z += -cos(radC1) * 0.75
            let dist = Double(step) * 0.75
            let p = pose(x: x, z: z, heading: 35.0, time: t)
            _ = ctrl.ingestPose(p)
            // Fire hydrant cabinet OCR on right wall opposite the leading edge (~21.75m -> center at ~23.85m!)
            if step == 29 {
                _ = ctrl.ingestOCR([SignLine("消火栓 HYDRANT", confidence: 0.9, bounds: CGRect(x: 0.85, y: 0.5, width: 0.1, height: 0.1))], pose: p)
            }
            if ctrl.stage == .elevatorLookLeft {
                elevJunctionDist = dist
                break
            }
        }
        XCTAssertEqual(ctrl.stage, .elevatorLookLeft, "Mode 2 must mirror Mode 1: turn left into side channel instead of full 360° spin!")
        XCTAssertEqual(ctrl.pendingTurnDirection, .left)
        XCTAssertGreaterThanOrEqual(elevJunctionDist, 23.2, "Mode 2 must also stop at center of elevator cross-corridor!")

        // Turn left 90° facing the side opening (-55°) -> "到位，停！" -> 1.5s natural observation pause -> discovers 2F elevator lobby!
        t += 0.5
        let lookLeftStop = ctrl.ingestPose(pose(x: x, z: z, heading: -55.0, time: t))
        XCTAssertEqual(lookLeftStop?.text, "到位，停！")
        XCTAssertEqual(lookLeftStop?.haptic, "arrival")
        t += 1.4
        XCTAssertNil(ctrl.ingestPose(pose(x: x, z: z, heading: -55.0, time: t)), "Must hold 1.5s natural pause facing elevator lobby!")
        XCTAssertEqual(ctrl.stage, .elevatorLookLeft)
        t += 0.85
        let cue2F = ctrl.ingestPose(pose(x: x, z: z, heading: -55.0, time: t))
        XCTAssertNotNil(cue2F)
        XCTAssertTrue(cue2F!.text.contains("2F"))
        XCTAssertEqual(ctrl.stage, .walkIntoElevatorLobby)

        let radElev = -55.0 * .pi / 180.0
        for _ in 0..<12 {
            t += 0.6
            x += sin(radElev) * 0.6
            z += -cos(radElev) * 0.6
            let p = pose(x: x, z: z, heading: -55.0, time: t)
            XCTAssertEqual(ctrl.reasonedRoutePlan(at: p).kind, .targetDoorLocked)
            _ = ctrl.ingestPose(p)
            if ctrl.stage == .turnToElevatorPanel { break }
        }
        XCTAssertEqual(ctrl.stage, .turnToElevatorPanel)

        let (panelStop, arrivedCue) = finishTwoBeatTurn(&ctrl, x: x, z: z, targetHeading: 35.0, t: &t)
        XCTAssertEqual(panelStop?.text, "到位，停！")
        XCTAssertEqual(panelStop?.haptic, "arrival")
        XCTAssertNotNil(arrivedCue)
        XCTAssertTrue(arrivedCue!.text.contains("向下键"))
        XCTAssertTrue(ctrl.isArrived)
    }

    func test204220InitialCorridorContinuouslyRealignsStraightAfterDiagonalDoorwayExit() {
        var ctrl = DemoPresetController(mode: .restroom, destinationText: "男洗手间")
        var t = 0.0
        var x = 0.0
        var z = 0.0
        var h = -1.0
        _ = ctrl.ingestPose(pose(x: x, z: z, heading: h, time: t))

        // Finish initial 360° sweep
        for _ in 1...25 {
            t += 0.5
            h += 15.0
            _ = ctrl.ingestPose(pose(x: x, z: z, heading: h, time: t))
            if ctrl.stage != .initialSweep { break }
        }
        XCTAssertEqual(ctrl.stage, .turnToCorridor1)

        // User slightly overshoots right to +39° (just like 204220 t=19s!)
        _ = finishTwoBeatTurn(&ctrl, x: x, z: z, targetHeading: 39.0, t: &t)
        XCTAssertEqual(ctrl.stage, .walkCorridor1ToElevator)

        // First 2.2m: user steps diagonally out of FB257 doorway at +40°
        let radDiag = 40.0 * .pi / 180.0
        for _ in 0..<8 {
            t += 0.35
            x += sin(radDiag) * 0.28
            z += -cos(radDiag) * 0.28
            _ = ctrl.ingestPose(pose(x: x, z: z, heading: 38.0, time: t))
        }

        // Next 9m: user walks straight down Corridor 1 at +32° while standing slightly left of center
        let radTrue = 32.0 * .pi / 180.0
        for _ in 0..<30 {
            t += 0.35
            x += sin(radTrue) * 0.30
            z += -cos(radTrue) * 0.30
            let p = pose(x: x, z: z, heading: 32.0, time: t)
            _ = ctrl.ingestPose(p)
            var nf = NearField(pose: p, visible: true, sectors: [], hazards: [])
            nf.leftWallMeters = 0.65
            nf.rightWallMeters = 1.45
            _ = ctrl.ingestNear(nf)
        }

        let pCheck = pose(x: x, z: z, heading: 32.0, time: t + 0.1)
        let ribbonHeading = ctrl.guidanceHeading(at: pCheck)
        XCTAssertLessThanOrEqual(abs(turnAngle(ribbonHeading - 32.0)), 2.5, "Ribbon MUST continuously straighten onto true +32° corridor axis instead of freezing at +40°! Got \(ribbonHeading)")
        // Verify far end of floor ribbon shifts gently right toward corridor center (not hugging left wall!)
        let plan = ctrl.reasonedRoutePlan(at: pCheck)
        XCTAssertGreaterThanOrEqual(plan.worldPath.count, 2)
        let rC1 = 32.0 * .pi / 180.0
        let rightVec = V3(cos(rC1), 0, sin(rC1))
        let farOffsetRight = (plan.worldPath.last! - V3(x, plan.floorY, z)).dot(rightVec)
        XCTAssertGreaterThan(farOffsetRight, 0.20, "Ribbon should smoothly center between left (0.65m) and right (1.45m) walls!")
    }

    func test185709WobbleSweepNeverTriggersEarlyAndARKitTeleportIsIgnored() {
        var ctrl = DemoPresetController(mode: .restroom, destinationText: "男洗手间")
        var t = 0.0
        _ = ctrl.ingestPose(pose(x: 0, z: 0, heading: -2.0, time: t))

        for hdg in [-10.0, -19.0, -10.0, 0.0, 30.0, 60.0, 90.0, 120.0, 150.0, 180.0, -150.0, -112.0] {
            t += 0.6
            _ = ctrl.ingestPose(pose(x: 0, z: 0, heading: hdg, time: t))
        }
        XCTAssertEqual(ctrl.stage, .initialSweep, "Wobble + 250° clockwise MUST NOT finish 360° sweep early!")

        for hdg in [-80.0, -50.0, -20.0] {
            t += 0.6
            _ = ctrl.ingestPose(pose(x: 0, z: 0, heading: hdg, time: t))
        }
        XCTAssertEqual(ctrl.stage, .turnToCorridor1)
        XCTAssertEqual(ctrl.pendingTurnDirection, .right)

        _ = finishTwoBeatTurn(&ctrl, x: 0, z: 0, targetHeading: 33.0, t: &t)
        XCTAssertEqual(ctrl.stage, .walkCorridor1ToElevator)
        t += 0.5
        _ = ctrl.ingestPose(pose(x: 0.3, z: -0.3, heading: 33.0, time: t))
        // Inject 8m single-frame teleport glitch
        t += 0.4
        _ = ctrl.ingestPose(pose(x: 6.0, z: -6.0, heading: 33.0, time: t))
        XCTAssertEqual(ctrl.stage, .walkCorridor1ToElevator)
        let remAfterGlitch = ctrl.reasonedRoutePlan(at: pose(x: 6.0, z: -6.0, heading: 33.0, time: t + 0.1)).remainingMeters ?? 0
        XCTAssertGreaterThan(remAfterGlitch, 21.0)
    }

    func testTurnOvershootFineAdjustAndCorridor2IntentionalVeerCorrection() {
        var ctrl = DemoPresetController(mode: .restroom, destinationText: "男洗手间")
        var t = 0.0
        var x = 0.0
        var z = 0.0
        var h = 0.0
        _ = ctrl.ingestPose(pose(x: x, z: z, heading: h, time: t))

        // Finish initial 360° sweep -> turnToCorridor1 (+35°)
        for _ in 1...25 {
            t += 0.5
            h += 15.0
            _ = ctrl.ingestPose(pose(x: x, z: z, heading: h, time: t))
            if ctrl.stage != .initialSweep { break }
        }
        XCTAssertEqual(ctrl.stage, .turnToCorridor1)

        // 1. User hits "到位，停！" near +35°, then overshoots momentum to +50° (15° off!)
        t += 0.4
        let stopCue = ctrl.ingestPose(pose(x: x, z: z, heading: 35.0, time: t))
        XCTAssertEqual(stopCue?.text, "到位，停！")
        t += 0.7
        let fineCue = ctrl.ingestPose(pose(x: x, z: z, heading: 50.0, time: t))
        XCTAssertNotNil(fineCue, "Overshooting > 10° MUST prompt pre-walk micro-adjust!")
        XCTAssertTrue(fineCue!.text.contains("微调"))
        XCTAssertTrue(fineCue!.text.contains("左"))
        XCTAssertEqual(ctrl.stage, .turnToCorridor1, "Must NOT start walking while still 15° crooked!")

        // User nudges left to +37° -> "好了，正了！" -> 0.55s -> starts walking straight!
        t += 0.5
        let alignedCue = ctrl.ingestPose(pose(x: x, z: z, heading: 37.0, time: t))
        XCTAssertEqual(alignedCue?.text, "好了，正了！")
        XCTAssertEqual(alignedCue?.haptic, "arrival")
        t += 0.6
        let startWalkCue = ctrl.ingestPose(pose(x: x, z: z, heading: 36.0, time: t))
        XCTAssertNotNil(startWalkCue)
        XCTAssertEqual(ctrl.stage, .walkCorridor1ToElevator)

        // 2. Fast-forward to Corridor 2 (-55°) and test deliberate left veer + wall hug + recovery confirmation!
        let radC1 = 35.0 * .pi / 180.0
        for _ in 1...36 {
            t += 0.7
            x += sin(radC1) * 0.75
            z += -cos(radC1) * 0.75
            _ = ctrl.ingestPose(pose(x: x, z: z, heading: 35.0, time: t))
            if ctrl.stage == .elevatorLookLeft { break }
        }
        XCTAssertEqual(ctrl.stage, .elevatorLookLeft)
        t += 0.5; _ = ctrl.ingestPose(pose(x: x, z: z, heading: -55.0, time: t))
        t += 2.2; _ = ctrl.ingestPose(pose(x: x, z: z, heading: -55.0, time: t))
        _ = finishTwoBeatTurn(&ctrl, x: x, z: z, targetHeading: 35.0, t: &t)
        for _ in 1...12 {
            t += 0.6
            x += sin(radC1) * 0.65
            z += -cos(radC1) * 0.65
            _ = ctrl.ingestPose(pose(x: x, z: z, heading: 35.0, time: t))
            if ctrl.stage == .junctionChairSweep { break }
        }
        XCTAssertEqual(ctrl.stage, .junctionChairSweep)
        h = 35.0
        for _ in 1...18 {
            t += 0.45
            h += 15.0
            _ = ctrl.ingestPose(pose(x: x, z: z, heading: h, time: t))
        }
        t += 1.05
        _ = ctrl.ingestPose(pose(x: x, z: z, heading: -55.0, time: t))
        XCTAssertEqual(ctrl.stage, .walkCorridor2)

        // Walk straight 3m into Corridor 2 (-55°)
        let radC2 = -55.0 * .pi / 180.0
        for _ in 0..<6 {
            t += 0.5
            x += sin(radC2) * 0.55
            z += -cos(radC2) * 0.55
            _ = ctrl.ingestPose(pose(x: x, z: z, heading: -55.0, time: t))
        }

        // Now user INTENTIONALLY veers 18° LEFT (-73°) while walking down Corridor 2!
        let radVeer = -73.0 * .pi / 180.0
        var veerCue: OfflineCue? = nil
        for _ in 0..<5 {
            t += 0.35
            x += sin(radVeer) * 0.30
            z += -cos(radVeer) * 0.30
            if let c = ctrl.ingestPose(pose(x: x, z: z, heading: -73.0, time: t)) {
                veerCue = c
            }
        }
        XCTAssertNotNil(veerCue, "Intentional 18° left veer on Corridor 2 MUST be caught promptly!")
        XCTAssertTrue(veerCue!.text.contains("右"), "Left veer must instruct steering RIGHT: \(veerCue!.text)")
        XCTAssertEqual(veerCue?.haptic, "warning")
        // True Corridor 2 axis MUST stay rock-solid at -55° (must NOT bend toward the user's -73° crooked walk!)
        XCTAssertLessThanOrEqual(abs(turnAngle(ctrl.guidanceHeading(at: pose(x: x, z: z, heading: -73.0, time: t)) - (-55.0))), 2.0)

        // User corrects back straight to -55° -> MUST confirm "方向回正了，继续直行。"
        var recoveredCue: OfflineCue? = nil
        for _ in 0..<3 {
            t += 0.35
            x += sin(radC2) * 0.35
            z += -cos(radC2) * 0.35
            if let c = ctrl.ingestPose(pose(x: x, z: z, heading: -55.0, time: t)) {
                recoveredCue = c
            }
        }
        XCTAssertNotNil(recoveredCue)
        XCTAssertTrue(recoveredCue!.text.contains("回正"), "Correcting back straight must confirm recovery: \(recoveredCue!.text)")

        // Now user hugs the RIGHT wall (0.42m) while keeping phone nearly straight (-53°) -> MUST warn to move LEFT!
        t += 4.0 // clear cooldown
        var wallHugCue: OfflineCue? = nil
        for _ in 0..<4 {
            t += 0.35
            x += sin(radC2) * 0.35
            z += -cos(radC2) * 0.35
            let p = pose(x: x, z: z, heading: -53.0, time: t)
            var nf = NearField(pose: p, visible: true, sectors: [], hazards: [])
            nf.leftWallMeters = 1.55
            nf.rightWallMeters = 0.42
            _ = ctrl.ingestNear(nf)
            if let c = ctrl.ingestPose(p) {
                wallHugCue = c
            }
        }
        XCTAssertNotNil(wallHugCue, "Hugging right wall (0.42m) MUST be caught even with tiny heading error!")
        XCTAssertTrue(wallHugCue!.text.contains("右墙"))
        XCTAssertTrue(wallHugCue!.text.contains("向左"))
    }
}
