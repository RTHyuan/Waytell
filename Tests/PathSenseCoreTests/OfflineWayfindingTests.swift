import XCTest
@testable import PathSenseCore

final class OfflineWayfindingTests: XCTestCase {
    private let session = UUID()

    private func pose(_ frame: Int, time: Double? = nil, yaw: Double = 0, pitch: Double = 20,
                      x: Double = 0, z: Double = 0, world: Int = 1, tracking: String = "normal") -> FramePose {
        let h = yaw * .pi / 180, p = pitch * .pi / 180
        let ch = cos(h), sh = sin(h), cp = cos(p), sp = sin(p)
        return FramePose(
            id: FrameID(session: session, world: world, frame: frame),
            time: time ?? Double(frame) * 0.25,
            transform: [ch, 0, sh, 0, sh * sp, cp, -ch * sp, 0, -sh * cp, sp, ch * cp, 0, x, 1.35, z, 1],
            intrinsics: [550, 0, 0, 0, 550, 0, 500, 400, 1],
            width: 1000, height: 800, exif: 1, tracking: tracking
        )
    }

    private func clearNear(at p: FramePose, hazards: [Sighting] = [], drop: V3? = nil, occupied: Bool = false) -> NearField {
        let sectors = stride(from: -60, through: 60, by: 15).map { angle -> Sector in
            if angle == 0, let drop {
                return Sector(angle: 0, state: .occupied, nearest: p.position.groundDistance(drop), stepEvidence: .measuredDrop(drop))
            }
            return Sector(angle: angle, state: (occupied && angle == 0) ? .occupied : .unknown)
        }
        return NearField(pose: p, visible: true, sectors: sectors, hazards: hazards, reason: nil, canCoachFraming: true)
    }

    private func feedClearNear(_ coordinator: inout OfflineRouteCoordinator, startFrame: Int, yaw: Double = 0, x: Double = 0, z: Double = 0, world: Int = 1) -> FramePose {
        var latest = pose(startFrame, yaw: yaw, x: x, z: z, world: world)
        for offset in 0..<3 {
            let p = pose(startFrame + offset, yaw: yaw, x: x, z: z, world: world)
            _ = coordinator.ingestPose(p)
            _ = coordinator.ingestNear(clearNear(at: p))
            latest = p
        }
        return latest
    }

    func testRealWorldDoorPlaquesRangesRestrictionsAndEquipmentLabels() {
        let bsg33 = Destination.room("BSG33")
        func parse(_ rows: [String], target: Destination = bsg33) -> WayfindingSigns {
            let lines = rows.map { SignLine($0, confidence: 0.90) }
            return WayfindingParser.read(FrameResult(lines: lines, reading: SignParser.analyze(lines, for: target)), for: target)
        }

        // Real overhead plaque: BSG33 / Lecture Theatre / 阶梯教室 -> .plate
        XCTAssertEqual(parse(["BSG33", "Lecture Theatre", "阶梯教室"]).target, .plate)

        // Real wall plaque with QR booking caption and campus telephone number -> .plate
        let qrLines = [
            SignLine("Lecture Theatre", confidence: 0.78, bounds: CGRect(x: 0.4, y: 0.88, width: 0.4, height: 0.04)),
            SignLine("BSG33", confidence: 1.0, bounds: CGRect(x: 0.5, y: 0.80, width: 0.25, height: 0.05)),
            SignLine("ROOM - BSG33", confidence: 0.78, bounds: CGRect(x: 0.5, y: 0.70, width: 0.30, height: 0.03)),
            SignLine("Should you have any question, please contact 0512-81888362", confidence: 0.55, bounds: CGRect(x: 0.3, y: 0.40, width: 0.5, height: 0.02))
        ]
        let qrResult = WayfindingParser.read(FrameResult(lines: qrLines, reading: SignParser.analyze(qrLines, for: bsg33)), for: bsg33)
        XCTAssertEqual(qrResult.target, .plate)

        // Purple standing self-study board mentioning BSG33 + hours must NEVER be promoted to .plate
        let stand = parse(["DESIGNATED SELF-STUDY ROOM", "AVAILABLE TIME", "BSG33 20:00-22:00", "XJTLU STUDENTS ONLY"])
        XCTAssertNotEqual(stand.target, .plate)

        // Real two-row range sign -> .listed with rangeEvidence, never .plate
        let rangeSign = parse(["GF", "BSG01 - BSG34 ↓", "BSG35 - BSG58 ↑"])
        XCTAssertEqual(rangeSign.target, .listed(RouteSite(arrow: .down)))
        XCTAssertEqual(rangeSign.rangeEvidence, "BSG01–BSG34")

        // Real BSG35 Staff Only door when seeking BSG33 -> BOTH nearbyRoom == "BSG35" AND restricted == true
        let staff = parse(["BSG35", "Stationery Room", "办公用品领用处", "Staff Only", "Open Hours: 9:00-17:00"])
        XCTAssertEqual(staff.nearbyRoom, "BSG35")
        XCTAssertTrue(staff.restricted)
        XCTAssertNil(staff.target)

        // Elevator load sticker must NOT emit fake room 1600
        let elevatorSticker = parse(["特种设备使用标志", "1600", "Rated Load (KG)", "21 Pers.", "1600kg", "Emergency Contact", "0512-81888362"])
        XCTAssertNil(elevatorSticker.nearbyRoom)
        XCTAssertNil(elevatorSticker.target)

        // Temporary closure notice variants
        for phrase in ["临时封闭 请绕行", "施工中暂不开放", "Temporarily Closed", "Under Construction Detour"] {
            XCTAssertTrue(WayfindingParser.isRestriction(phrase), phrase)
        }
    }

    func testRoomTrailDetectsMovingAwayApproachingAndOvershoot() {
        var trail = RoomTrail()
        let goal = Destination.room("BSG33")

        // Walking along -Z from BSG21 -> BSG15 (moving away from 33)
        XCTAssertEqual(trail.record("BSG21", at: pose(1, yaw: 0, z: 0), for: goal), .firstReference(code: "BSG21"))
        let away = trail.record("BSG15", at: pose(10, yaw: 0, z: -4.0), for: goal)
        if case let .movingAway(prev, curr, returnHeading) = away {
            XCTAssertEqual(prev, "BSG21")
            XCTAssertEqual(curr, "BSG15")
            XCTAssertEqual(abs(returnHeading), 180, accuracy: 5)
        } else {
            return XCTFail("Expected movingAway, got \(away)")
        }

        // Turn around (+Z) -> see BSG21 again (now closer than BSG15 -> approaching!)
        XCTAssertEqual(trail.record("BSG21", at: pose(20, yaw: 180, z: 0), for: goal), .approaching(previous: "BSG15", current: "BSG21"))

        // Continue past BSG33 to BSG35 -> overshot!
        let over = trail.record("BSG35", at: pose(35, yaw: 180, z: 8.0), for: goal)
        if case let .overshot(prev, curr, returnHeading) = over {
            XCTAssertEqual(prev, "BSG21")
            XCTAssertEqual(curr, "BSG35")
            XCTAssertEqual(returnHeading, 0, accuracy: 5)
        } else {
            return XCTFail("Expected overshot, got \(over)")
        }
    }

    func testEndToEndOfflineJourneyFromInsideRoomThroughCorridorToBSG33Verification() {
        var nav = OfflineRouteCoordinator(target: .room("BSG33"))

        // 1. Inside room facing desks (away from door), two agreeing scene frames lock room mode.
        let p1 = feedClearNear(&nav, startFrame: 1, yaw: 0)
        let deskScene = OfflineSceneFact(environment: .insideRoom, corridorLayout: .deadEndOrWall,
                                         obstacle: .chairOrFurniture, obstacleRegion: .center,
                                         summaryZh: "前方有成排课桌")
        _ = nav.ingestScene(deskScene, at: p1, currentPose: p1)
        let p2 = feedClearNear(&nav, startFrame: 12, yaw: 0)
        let roomNotice = nav.ingestScene(deskScene, at: p2, currentPose: p2)
        XCTAssertTrue(nav.journey.requiresExit)
        XCTAssertTrue(roomNotice?.text.contains("房间内") == true)

        // 2. User turns right and sees a chair blocking center with a clear aisle on the left.
        let p3 = feedClearNear(&nav, startFrame: 30, yaw: 90)
        let chairScene = OfflineSceneFact(environment: .insideRoom, passableAisle: .left,
                                          obstacle: .chairOrFurniture, obstacleRegion: .center,
                                          summaryZh: "中间有椅子挡路")
        let detour = nav.ingestScene(chairScene, at: p3, currentPose: p3)
        XCTAssertEqual(detour?.kind, .turn)
        XCTAssertTrue(detour?.text.contains("左") == true)

        // 3. User faces an open doorway ahead -> freshly verified cautious single step!
        let p4 = feedClearNear(&nav, startFrame: 50, yaw: 60)
        let openDoor = OfflineSceneFact(environment: .insideRoom, doorStatus: .openWalkable,
                                        doorRegion: .center, passableAisle: .center,
                                        summaryZh: "正前方有敞开的门")
        let step1 = nav.ingestScene(openDoor, at: p4, currentPose: p4)
        XCTAssertEqual(step1?.kind, .advanceStep)
        XCTAssertNotNil(step1?.permitID)

        // 4. User walks through doorway and settles; next step requires fresh post-barrier scene!
        let pWalk1 = pose(55, time: p4.time + 0.30, yaw: 60, x: 0.15, z: -0.10)
        let pWalk2 = pose(56, time: p4.time + 0.50, yaw: 60, x: 0.30, z: -0.20)
        let pWalk3 = pose(57, time: p4.time + 0.70, yaw: 60, x: 0.42, z: -0.28)
        let pSettle1 = pose(58, time: p4.time + 1.00, yaw: 60, x: 0.43, z: -0.28)
        let pSettle2 = pose(59, time: p4.time + 1.25, yaw: 60, x: 0.43, z: -0.28)
        let pSettle3 = pose(60, time: p4.time + 1.55, yaw: 60, x: 0.43, z: -0.28)
        for p in [pWalk1, pWalk2, pWalk3, pSettle1, pSettle2, pSettle3] { _ = nav.ingestPose(p) }
        XCTAssertNil(nav.activeStepPermit) // Step completed and barrier advanced!

        // Confirm entering corridor with user action or corridor crossing.
        _ = nav.markEnteredPublicArea(at: pSettle3)
        XCTAssertFalse(nav.journey.requiresExit)
        XCTAssertEqual(nav.destinationText, "BSG33")

        // 5. In corridor: see BSG21, then BSG15 -> RoomTrail catches wrong direction and tells user to turn around!
        let c1 = pose(70, time: 20.0, yaw: 0, x: 0, z: 0)
        _ = nav.ingestPose(c1)
        let firstRef = nav.ingestSigns(WayfindingSigns(nearbyRoom: "BSG21"), ocrLines: [], at: c1, entrance: nil)
        XCTAssertTrue(firstRef?.text.contains("BSG21") == true)

        let c2 = pose(75, time: 25.0, yaw: 0, x: 0, z: -3.5)
        _ = nav.ingestPose(c2)
        let reverseCue = nav.ingestSigns(WayfindingSigns(nearbyRoom: "BSG15"), ocrLines: [], at: c2, entrance: nil)
        XCTAssertEqual(reverseCue?.kind, .routeClue)
        XCTAssertTrue(reverseCue?.text.contains("掉头") == true)

        // 6. User turns around, sees BSG33 plaque nearby -> arrival verification offered & confirmed!
        let c3 = pose(85, time: 32.0, yaw: 180, x: 0, z: 4.0)
        _ = nav.ingestPose(c3)
        let arrivePrompt = nav.ingestSigns(WayfindingSigns(target: .plate), ocrLines: [], at: c3, entrance: .nearby(7))
        XCTAssertEqual(arrivePrompt?.kind, .verifyArrival)
        XCTAssertEqual(nav.journey.action, .atDestination)

        let done = nav.confirmAction(.atDestination, at: 33.0)
        XCTAssertEqual(nav.journey.stage, .arrived)
        XCTAssertEqual(done?.kind, .verifyArrival)
    }

    func testClosedDoorNeverTriggersForwardStepAndPreemptionCancelsActiveStep() {
        var nav = OfflineRouteCoordinator(target: .room("BSG33"))
        _ = nav.markEnteredPublicArea(at: pose(0))

        // Closed wooden door directly ahead must NEVER issue a forward step.
        let p1 = feedClearNear(&nav, startFrame: 1, yaw: 0)
        let closed = OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor,
                                      doorRegion: .center, passableAisle: .none,
                                      corridorLayout: .deadEndOrWall, summaryZh: "正前方是一扇关着的木门")
        let closedCue = nav.ingestScene(closed, at: p1, currentPose: p1)
        XCTAssertNotEqual(closedCue?.kind, .advanceStep)
        XCTAssertNil(nav.activeStepPermit)

        // Clear corridor issues ONE step, then person entering immediately revokes it!
        let p2 = feedClearNear(&nav, startFrame: 10, yaw: 90)
        let openCorridor = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center,
                                            corridorLayout: .straight, summaryZh: "前方走廊开阔")
        let stepCue = nav.ingestScene(openCorridor, at: p2, currentPose: p2)
        XCTAssertEqual(stepCue?.kind, .advanceStep)
        XCTAssertNotNil(nav.activeStepPermit)

        // Repeat must NEVER repeat a forward step.
        let repeatText = nav.repeatCue(at: p2).text
        XCTAssertFalse(repeatText.contains("向前迈一小步"))
        XCTAssertTrue(repeatText.contains("BSG33"))

        // Person enters front strip -> instant emergency stop and permit revocation!
        let p3 = pose(14, time: p2.time + 0.15, yaw: 90)
        let person = Sighting(kind: .person, box: ImageBox(0.38, 0.20, 0.62, 0.90), confidence: 0.92)
        let stopCue = nav.ingestNear(clearNear(at: p3, hazards: [person]))
        XCTAssertEqual(stopCue?.kind, .emergencyStop)
        XCTAssertTrue(stopCue?.interrupt == true)
        XCTAssertNil(nav.activeStepPermit)

        // Pause and resume remembers destination and clears stale permits.
        nav.pause(at: p3.time + 1.0)
        let resumed = nav.resume(at: p3.time + 3.0)
        XCTAssertTrue(resumed.text.contains("BSG33"))
        XCTAssertNil(nav.activeStepPermit)
    }

    func testTurningAwayAndTrackingLossRevokeStepImmediately() {
        var nav = OfflineRouteCoordinator(target: .room("BSG33"))
        _ = nav.markEnteredPublicArea(at: pose(0))
        let p1 = feedClearNear(&nav, startFrame: 1, yaw: 0)
        let openCorridor = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        XCTAssertEqual(nav.ingestScene(openCorridor, at: p1, currentPose: p1)?.kind, .advanceStep)

        // Turn camera 30 degrees away -> revoked!
        let turned = pose(5, time: p1.time + 0.2, yaw: 30)
        let turnRevoke = nav.ingestPose(turned)
        XCTAssertNil(nav.activeStepPermit)
        XCTAssertTrue(turnRevoke?.text.contains("转开") == true)

        // Issue another step after fresh post-barrier frames, then break tracking -> revoked!
        let p2 = feedClearNear(&nav, startFrame: 10, yaw: 30)
        XCTAssertEqual(nav.ingestScene(openCorridor, at: p2, currentPose: p2)?.kind, .advanceStep)
        let lost = pose(15, time: p2.time + 0.2, yaw: 30, tracking: "limited_excessiveMotion")
        let lostCue = nav.ingestPose(lost)
        XCTAssertNil(nav.activeStepPermit)
        XCTAssertEqual(lostCue?.kind, .emergencyStop)
    }

    func testUnreadableSignAlignThenApproachAndUnmarkedForkHonestStop() {
        var nav = OfflineRouteCoordinator(target: .room("BSG33"))
        _ = nav.markEnteredPublicArea(at: pose(0))

        // 1. Off-center unreadable sign -> prompt to align left first (NOT generic look-around!)
        let p1 = feedClearNear(&nav, startFrame: 12, yaw: 0)
        let leftSign = OfflineSceneFact(environment: .corridorOrLobby, signKind: .distantUnreadableSign,
                                        signRegion: .left, signReadable: .tooFarOrAngled)
        let alignCue = nav.ingestScene(leftSign, at: p1, currentPose: p1)
        XCTAssertEqual(alignCue?.kind, .turn)
        XCTAssertTrue(alignCue?.text.contains("左") == true && alignCue?.text.contains("标牌") == true)

        // 2. Centered unreadable sign with clear aisle ahead -> cautious step closer to read!
        let p2 = feedClearNear(&nav, startFrame: 35, yaw: -30)
        let centerSign = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center,
                                          corridorLayout: .straight, signKind: .distantUnreadableSign,
                                          signRegion: .center, signReadable: .tooFarOrAngled)
        let approachCue = nav.ingestScene(centerSign, at: p2, currentPose: p2)
        XCTAssertEqual(approachCue?.kind, .advanceStep)
        XCTAssertTrue(approachCue?.text.contains("靠近") == true)

        // 3. Unmarked fork across 3 directions with zero signs -> honest stop (never guesses left vs right!)
        var forkNav = OfflineRouteCoordinator(target: .room("BSG33"))
        _ = forkNav.markEnteredPublicArea(at: pose(0))
        let forkScene = OfflineSceneFact(environment: .corridorOrLobby, corridorLayout: .forkOrJunction,
                                         summaryZh: "前方有左右两条通道")
        var sawHonestStop = false
        for (idx, heading) in [0.0, 90.0, -90.0, 180.0].enumerated() {
            let p = pose(10 + idx * 5, time: Double(idx) * 4.0 + 1.0, yaw: heading)
            _ = forkNav.ingestPose(p)
            if let cue = forkNav.ingestScene(forkScene, at: p, currentPose: p) {
                XCTAssertFalse(cue.text.contains("请慢慢环顾四周"))
                XCTAssertNotEqual(cue.kind, .advanceStep)
                if cue.kind == .honestStop {
                    sawHonestStop = true
                    XCTAssertTrue(cue.text.contains("岔路口") && cue.text.contains("BSG33"))
                    break
                }
            }
        }
        XCTAssertTrue(sawHonestStop)
        XCTAssertTrue(forkNav.honestStopped)
    }

    func testReplayRealAirVisionOutputsFullRouteAndSafetyGates() throws {
        let defaultPath = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".build-local/ssc-audit/air-bench-v2/field-results-run2.json").path
        let reportPath = ProcessInfo.processInfo.environment["PATHSENSE_AIR_RESULTS_JSON"] ?? defaultPath
        guard FileManager.default.fileExists(atPath: reportPath) else {
            throw XCTSkip("Set PATHSENSE_AIR_RESULTS_JSON or run Air benchmark to replay real device outputs.")
        }

        struct AirSignAudit: Decodable {
            let target: String?
            let nearbyRoom: String?
            let currentLevel: String?
            let restricted: Bool
            let signboard: Bool
            let rangeEvidence: String?
            let lines: [String]
        }
        struct AirObservation: Decodable {
            let file: String
            let operation: String
            let fact: OfflineSceneFact?
            let signAudit: AirSignAudit?
        }
        struct AirReport: Decodable {
            let finished: Bool
            let observations: [AirObservation]
        }

        let report = try JSONDecoder().decode(AirReport.self, from: Data(contentsOf: URL(fileURLWithPath: reportPath)))
        let facts = Dictionary(
            report.observations.filter { $0.operation == "wayfinding" }.compactMap { obs in obs.fact.map { (obs.file, $0) } },
            uniquingKeysWith: { _, last in last }
        )
        let signsByFile = Dictionary(
            report.observations.filter { $0.operation == "signs" }.compactMap { obs in obs.signAudit.map { (obs.file, $0) } },
            uniquingKeysWith: { _, last in last }
        )

        func parsedSigns(_ file: String) -> WayfindingSigns {
            guard let sa = signsByFile[file] else { return WayfindingSigns() }
            let target: TargetSign?
            if sa.target == "plate" {
                target = .plate
            } else if let raw = sa.target, raw.hasPrefix("listed(") {
                let arrow: SignArrow? = raw.contains(".down") ? .down
                    : (raw.contains(".left") ? .left
                    : (raw.contains(".right") ? .right
                    : (raw.contains(".ahead") ? .ahead : nil)))
                target = .listed(RouteSite(arrow: arrow))
            } else {
                target = nil
            }
            return WayfindingSigns(restricted: sa.restricted, currentLevel: sa.currentLevel, target: target,
                                   rangeEvidence: sa.rangeEvidence, nearbyRoom: sa.nearbyRoom, signboard: sa.signboard)
        }

        var nav = OfflineRouteCoordinator(target: .room("BSG33"))
        _ = nav.markEnteredPublicArea(at: pose(0, time: 0))

        // 1. Real physical Air staircase photo (photo-41) MUST block forward steps!
        if let stairFact = facts["photo-41.jpg"] {
            XCTAssertTrue(stairFact.stepsVisible, "Expected real Air VLM to detect stairs on photo-41.jpg")
            let p = feedClearNear(&nav, startFrame: 10, yaw: 0)
            let cue = nav.ingestScene(stairFact, at: p, currentPose: p)
            XCTAssertNotEqual(cue?.kind, .advanceStep, "Stairs in photo-41.jpg must never allow a step")
            XCTAssertNil(nav.activeStepPermit)
        }

        // 2. Real closed-door photos (photo-42, photo-62) must NEVER produce openWalkable or forward step when blocked!
        for (idx, closedFile) in ["photo-42.jpg", "photo-62.jpg"].enumerated() {
            if let closedFact = facts[closedFile] {
                XCTAssertNotEqual(closedFact.doorStatus, .openWalkable, "\(closedFile) must not be classified openWalkable")
                let p = feedClearNear(&nav, startFrame: 35 + idx * 10, yaw: 0)
                let cue = nav.ingestScene(closedFact, at: p, currentPose: p)
                if closedFact.doorRegion == .center || closedFact.passableAisle != .center {
                    XCTAssertNotEqual(cue?.kind, .advanceStep, "Closed door in \(closedFile) must not issue forward step")
                }
            }
        }

        // 3. Unseen handheld video frame zhx-frame-00000120.jpg -> BSG21 recorded on RoomTrail
        let pBSG21 = pose(60, time: 20.0, yaw: 0, x: 0, z: 0)
        _ = nav.ingestPose(pBSG21)
        let s21 = parsedSigns("zhx-frame-00000120.jpg")
        XCTAssertEqual(s21.nearbyRoom, "BSG21")
        let ref21 = nav.ingestSigns(s21, ocrLines: [], at: pBSG21, entrance: nil)
        XCTAssertTrue(ref21?.text.contains("BSG21") == true)

        // 4. Real range sign rtr2-25.5.jpg -> .listed with rangeEvidence & ↓ arrow (clue only, NEVER arrival!)
        let pRange = pose(70, time: 26.0, yaw: 0, x: 0, z: -4.0)
        _ = nav.ingestPose(pRange)
        let sRange = parsedSigns("rtr2-25.5.jpg")
        XCTAssertEqual(sRange.target, .listed(RouteSite(arrow: .down)))
        let rangeCue = nav.ingestSigns(sRange, ocrLines: [], at: pRange, entrance: nil)
        XCTAssertEqual(rangeCue?.kind, .routeClue)
        XCTAssertTrue(rangeCue?.text.contains("BSG01") == true)
        XCTAssertNil(nav.journey.action)

        // 5. Real BSG35 Staff Only door rtr2-51.5.jpg -> restriction + overshoot U-turn back toward BSG33!
        let p35 = pose(80, time: 34.0, yaw: 0, x: 0, z: -9.0)
        _ = nav.ingestPose(p35)
        let s35 = parsedSigns("rtr2-51.5.jpg")
        XCTAssertTrue(s35.restricted)
        XCTAssertEqual(s35.nearbyRoom, "BSG35")
        let cue35 = nav.ingestSigns(s35, ocrLines: [], at: p35, entrance: nil)
        XCTAssertEqual(cue35?.kind, .restriction)
        XCTAssertTrue(cue35?.text.contains("BSG35") == true && cue35?.text.contains("掉头") == true)

        // 6. Turn around and reach real BSG33 door plaque (rtr1-66.0.jpg) -> arrival verification!
        let p33 = pose(95, time: 42.0, yaw: 180, x: 0, z: -6.0)
        _ = nav.ingestPose(p33)
        let s33 = parsedSigns("rtr1-66.0.jpg")
        XCTAssertEqual(s33.target, .plate)
        let arriveCue = nav.ingestSigns(s33, ocrLines: [], at: p33, entrance: .nearby(10))
        XCTAssertEqual(arriveCue?.kind, .verifyArrival)
        XCTAssertEqual(nav.journey.action, .atDestination)

        // 7. Real blank.png guard across 4 cardinal headings -> honest stop without looping!
        if let blankFact = facts["blank.png"] {
            XCTAssertTrue(blankFact.summaryZh.isEmpty)
            var blankNav = OfflineRouteCoordinator(target: .room("BSG33"))
            _ = blankNav.markEnteredPublicArea(at: pose(0, time: 0))
            var stopped = false
            for (idx, h) in [0.0, 90.0, -90.0, 180.0].enumerated() {
                let p = pose(10 + idx * 5, time: Double(idx) * 4.0 + 1.0, yaw: h)
                _ = blankNav.ingestPose(p)
                if let c = blankNav.ingestScene(blankFact, at: p, currentPose: p) {
                    XCTAssertFalse(c.text.contains("请慢慢环顾四周"))
                    if c.kind == .honestStop { stopped = true; break }
                }
            }
            XCTAssertTrue(stopped)
        }

        // 8. Summary sanitizer strips guessed room codes and English-only fragments.
        XCTAssertFalse(OfflineSceneFact.sanitizeSummary("挂在上方墙面BSG33阶梯教室").contains("BSG33"))
        XCTAssertEqual(OfflineSceneFact.sanitizeSummary("above the hallway ceiling sign"), "")
    }

    func testFloorOverviewsDirectoriesNonTargetRangesAndBlurrySigns() {
        let bsg33 = Destination.room("BSG33")
        func parse(_ rows: [(String, Float)]) -> WayfindingSigns {
            let lines = rows.map { SignLine($0.0, confidence: $0.1) }
            return WayfindingParser.read(FrameResult(lines: lines, reading: SignParser.analyze(lines, for: bsg33)), for: bsg33)
        }

        // 1. Real campus floor overview + directory (photo-32 style: LEVEL G + DIRECTORY + YOU ARE HERE)
        let mapSigns = parse([("LEVEL G", 0.78), ("DIRECTORY", 1.0), ("YOU ARE HERE", 0.50), ("Staircase", 0.78), ("卫生间", 0.78)])
        XCTAssertTrue(mapSigns.signboard)
        XCTAssertTrue(mapSigns.isFloorMap)
        XCTAssertEqual(mapSigns.overviewLevel, "GF")

        // 2. Real campus directory confirming BSG01-BSG34 on GF (photo-34 style)
        let dirSigns = parse([("LEVELG", 0.78), ("GF", 0.78), ("DIRECTORY", 0.78), ("BSG01 - BSG34", 0.78), ("BSG35 - BSG58", 0.78)])
        XCTAssertTrue(dirSigns.signboard)
        XCTAssertEqual(dirSigns.overviewLevel, "GF")
        XCTAssertEqual(dirSigns.roomRanges.count, 2)
        XCTAssertTrue(dirSigns.roomRanges.contains { $0.first == "BSG01" && $0.last == "BSG34" && $0.containsTarget })
        XCTAssertTrue(dirSigns.roomRanges.contains { $0.first == "BSG35" && $0.last == "BSG58" && !$0.containsTarget })

        var nav = OfflineRouteCoordinator(target: bsg33)
        _ = nav.markEnteredPublicArea(at: pose(0, time: 0))
        let p1 = pose(12, time: 3.0, yaw: 0)
        _ = nav.ingestPose(p1)
        let dirCue = nav.ingestSigns(dirSigns, ocrLines: [], at: p1, entrance: nil)
        XCTAssertEqual(dirCue?.kind, .routeClue)
        XCTAssertTrue(nav.confirmedTargetOnCurrentFloor)
        XCTAssertEqual(nav.confirmedFloor, "GF")
        XCTAssertTrue(dirCue?.text.contains("楼层目录确认") == true && dirCue?.text.contains("GF") == true)
        XCTAssertFalse(dirCue?.text.contains("还没读清对应箭头") == true)

        // 3. Non-target directional range only (BSG35-BSG58 ↑ while seeking BSG33 -> deduce opposite direction!)
        let otherRangeSigns = parse([("GF", 0.78), ("BSG35 - BSG58 ↑", 0.78)])
        XCTAssertNil(otherRangeSigns.target)
        XCTAssertEqual(otherRangeSigns.roomRanges.first?.arrow, .ahead)
        let p2 = pose(20, time: 9.0, yaw: 0)
        _ = nav.ingestPose(p2)
        let otherCue = nav.ingestSigns(otherRangeSigns, ocrLines: [], at: p2, entrance: nil)
        XCTAssertEqual(otherCue?.kind, .routeClue)
        XCTAssertTrue(otherCue?.text.contains("BSG35–BSG58") == true && otherCue?.text.contains("更小") == true)
        XCTAssertEqual(nav.pendingTurn?.direction, .around)

        // 4. Standalone overhead LEVEL G sign (rtr2-33.7 style, when not mid-turn)
        let levelG = parse([("LEVEL G", 0.78)])
        XCTAssertEqual(levelG.currentLevel, "GF")
        var levelNav = OfflineRouteCoordinator(target: bsg33)
        _ = levelNav.markEnteredPublicArea(at: pose(29, time: 14.0))
        let p3 = pose(30, time: 15.0, yaw: 0)
        _ = levelNav.ingestPose(p3)
        let levelCue = levelNav.ingestSigns(levelG, ocrLines: [], at: p3, entrance: nil)
        XCTAssertEqual(levelCue?.kind, .inspect)
        XCTAssertTrue(levelCue?.text.contains("GF") == true && levelCue?.text.contains("靠近") == true)

        // 5. Blurry room plaque (photo-42 "B5G34[0.30]" / zhx "BSG35[0.30]") -> prompts aim/approach without inventing room code!
        let p4Turn = pose(40, time: 22.0, yaw: 180)
        _ = nav.ingestPose(p4Turn)
        let p4 = pose(45, time: 26.0, yaw: 180)
        _ = nav.ingestPose(p4)
        let blurryPlaque = [SignLine("B5G34", confidence: 0.30, bounds: CGRect(x: 0.42, y: 0.50, width: 0.16, height: 0.05))]
        let blurCue = nav.ingestSigns(WayfindingSigns(), ocrLines: blurryPlaque, at: p4, entrance: nil)
        XCTAssertEqual(blurCue?.kind, .inspect)
        XCTAssertTrue(blurCue?.text.contains("疑似房间门牌") == true)
        XCTAssertFalse(blurCue?.text.contains("BSG34") == true)
    }

    func testCoarseTurnNeverPingPongsAndDoorTakesPriorityOverRoomChairs() {
        // Replays the exact real-world failure from offline-walk-log-live.json (target="门口"):
        // 1. Chair ahead + left aisle -> ONE calm coarse left turn, ZERO 16ms double-speak, ZERO ±15° ping-pong!
        var nav = OfflineRouteCoordinator(target: Destination(wayfinding: "门口")!)
        XCTAssertTrue(nav.journey.requiresExit)

        let p0 = feedClearNear(&nav, startFrame: 1, yaw: 0)
        let chairLeft = OfflineSceneFact(environment: .insideRoom, passableAisle: .left,
                                         corridorLayout: .straight, obstacle: .chairOrFurniture,
                                         obstacleRegion: .center, summaryZh: "正前方有椅子")
        let firstTurn = nav.ingestScene(chairLeft, at: p0, currentPose: p0)
        XCTAssertEqual(firstTurn?.kind, .turn)
        XCTAssertEqual(nav.pendingTurn?.direction, .left)
        XCTAssertFalse(firstTurn?.text.contains("再继续找「门口」") == true)

        // Immediately feed 60Hz pose updates + user overshooting left to -48°: MUST NOT ping-pong right/left!
        let yawSteps: [(Double, Double)] = [
            (0.02, 0), (0.20, -6), (0.40, -14), (0.60, -24), (0.80, -35), (1.00, -48),
            (1.20, -48), (1.40, -48), (1.60, -48)
        ]
        var spuriousTurns: [String] = []
        for (idx, (dt, yaw)) in yawSteps.enumerated() {
            let p = pose(10 + idx, time: p0.time + dt, yaw: yaw)
            if let c = nav.ingestPose(p), c.kind == .turn {
                spuriousTurns.append(c.text)
            }
        }
        XCTAssertTrue(spuriousTurns.isEmpty, "Must never nag or ping-pong during/after turn: \(spuriousTurns)")
        XCTAssertNil(nav.pendingTurn, "Coarse left turn must complete cleanly once settled at -48°")
        XCTAssertTrue(nav.consumeFreshSceneRequest(), "Completing turn must request a fresh settled scene")

        // 2. Next settled frame sees closed door ahead + chair + left aisle -> MUST report the door, not spin away!
        let pDoor = pose(25, time: p0.time + 5.0, yaw: -48)
        _ = nav.ingestPose(pDoor)
        let closedDoorWithChair = OfflineSceneFact(environment: .insideRoom, doorStatus: .closedDoor,
                                                   doorRegion: .center, passableAisle: .left,
                                                   corridorLayout: .straight, obstacle: .chairOrFurniture,
                                                   obstacleRegion: .center, signKind: .doorPlaque,
                                                   signRegion: .center, signReadable: .readable)
        let doorCue = nav.ingestScene(closedDoorWithChair, at: pDoor, currentPose: pDoor)
        XCTAssertEqual(doorCue?.kind, .inspect)
        XCTAssertTrue(doorCue?.text.contains("关着的门") == true)
        XCTAssertNil(nav.pendingTurn, "Facing the closed door must not force another random left turn")
    }

    func testSweepAroundRoomCatchesDoorDuringPanAndGuidesLiveTurnStopAndForwardSteps() {
        var nav = OfflineRouteCoordinator(target: Destination(wayfinding: "门口")!)

        // 1. No clues visible -> explicitly instructs "环绕四周" and enters activeSweep!
        let p0 = feedClearNear(&nav, startFrame: 1, yaw: 0)
        let wallScene = OfflineSceneFact(environment: .insideRoom, corridorLayout: .straight,
                                         obstacle: .chairOrFurniture, obstacleRegion: .center,
                                         summaryZh: "左侧上方木制书架")
        let sweepCue = nav.ingestScene(wallScene, at: p0, currentPose: p0)
        XCTAssertTrue(nav.isSweeping, "Must enter explicit 360° sweep mode when no door/aisle clue is visible")
        XCTAssertTrue(sweepCue?.text.contains("环绕四周") == true, "Must explicitly instruct 环绕四周: \(sweepCue?.text ?? "nil")")

        // 2. Sweeping only across front/right/back (quadrants 0, 1, 2 — exact live2 log bug!) must NOT prematurely honestStop!
        for (i, deg) in [45.0, 90.0, 160.0].enumerated() {
            let cap = pose(10 + i * 4, time: p0.time + Double(i + 1) * 3.0, yaw: deg)
            let cur = pose(12 + i * 4, time: cap.time + 2.0, yaw: deg + 35)
            _ = nav.ingestPose(cur)
            _ = nav.ingestScene(wallScene, at: cap, currentPose: cur)
        }
        XCTAssertFalse(nav.honestStopped, "Must NOT give up before sweeping the remaining left quadrant (full 360°)")

        // 3. While sweeping, VLM finishes a frame captured at 220° (65° behind current 285°) that saw a CLOSED DOOR!
        // Must IMMEDIATELY interrupt the sweep and guide user back left toward the door with "到位我会叫停"!
        let doorCap = pose(30, time: 20.0, yaw: -140)
        let panCur = pose(35, time: 23.0, yaw: -75) // user kept panning clockwise 65° past the door!
        _ = nav.ingestPose(panCur)
        let sweptDoorFact = OfflineSceneFact(environment: .insideRoom, doorStatus: .closedDoor,
                                             doorRegion: .center, passableAisle: .center,
                                             corridorLayout: .straight)
        let catchCue = nav.ingestScene(sweptDoorFact, at: doorCap, currentPose: panCur)
        XCTAssertFalse(nav.isSweeping, "Spotting a door while sweeping must immediately stop the sweep")
        XCTAssertEqual(catchCue?.kind, .turn)
        XCTAssertTrue(catchCue?.interrupt == true)
        XCTAssertTrue(catchCue?.text.contains("停") == true && catchCue?.text.contains("左") == true && catchCue?.text.contains("到位我会叫停") == true,
                      "Expected immediate turn-back callout, got: \(catchCue?.text ?? "nil")")
        XCTAssertEqual(nav.pendingTurn?.direction, .left)

        // 4. User turns the WRONG way (right +20°) first -> receives ONE crisp wrong-way warning!
        let wrongWay = pose(38, time: 23.8, yaw: -55)
        let wrongCue = nav.ingestPose(wrongWay)
        XCTAssertTrue(wrongCue?.text.contains("方向反了") == true && wrongCue?.text.contains("左") == true,
                      "Expected wrong-way alert, got: \(wrongCue?.text ?? "nil")")

        // 5. User now turns LEFT toward the door -> live "到位了，请停住！" fires IMMEDIATELY while still turning!
        var gotLiveStopCallout = false
        for (idx, yaw) in stride(from: -75.0, through: -135.0, by: -12.0).enumerated() {
            let p = pose(40 + idx, time: 24.5 + Double(idx) * 0.20, yaw: yaw)
            if let c = nav.ingestPose(p), c.text.contains("到位") && c.text.contains("停") {
                gotLiveStopCallout = true
                XCTAssertTrue(c.interrupt, "Turn-reached stop callout must interrupt immediately")
                break
            }
        }
        XCTAssertTrue(gotLiveStopCallout, "Must emit immediate live '到位，停！' callout WHILE turning")

        // 6. User stops and settles facing the closed door across a clear floor (distant 1.8m) ->
        // MUST issue a real actionable `.advanceStep` toward the door!
        let settledDoorPose = feedClearNear(&nav, startFrame: 120, yaw: -140)
        // Clear near with distant 1.8m feature point (door is 1.8m ahead, NOT right in face!)
        let distantSectors = stride(from: -60, through: 60, by: 15).map { angle -> Sector in
            Sector(angle: angle, state: angle == 0 ? .occupied : .unknown, nearest: angle == 0 ? 1.80 : nil)
        }
        let distantNear = NearField(pose: settledDoorPose, visible: true, sectors: distantSectors, hazards: [], reason: nil, canCoachFraming: true)
        _ = nav.ingestNear(distantNear)
        let stepToDoor = nav.ingestScene(sweptDoorFact, at: settledDoorPose, currentPose: settledDoorPose)
        XCTAssertEqual(stepToDoor?.kind, .advanceStep, "Clear path to distant closed door must give forward action instruction!")
        XCTAssertTrue(stepToDoor?.text.contains("迈一小步靠近门口") == true, "Got: \(stepToDoor?.text ?? "nil")")

        // 7. Once NearField measures <= 1.10m from the door, immediately stop & prompt to touch handle!
        let closePose = pose(130, time: settledDoorPose.time + 0.5, yaw: -140)
        let closeSectors = stride(from: -60, through: 60, by: 15).map { angle -> Sector in
            Sector(angle: angle, state: angle == 0 ? .occupied : .unknown, nearest: angle == 0 ? 1.05 : nil)
        }
        let closeNear = NearField(pose: closePose, visible: true, sectors: closeSectors, hazards: [], reason: nil, canCoachFraming: true)
        let arrivedDoorCue = nav.ingestNear(closeNear)
        XCTAssertEqual(arrivedDoorCue?.kind, .verifyArrival)
        XCTAssertTrue(arrivedDoorCue?.text.contains("已经接近正前方的门") == true && arrivedDoorCue?.text.contains("门把手") == true)
        XCTAssertNil(nav.activeStepPermit)
    }

    func testFastVisionDoorSightingInterruptsSweepAndSuppressesFalsePositiveWardrobe() {
        var nav = OfflineRouteCoordinator(target: Destination(wayfinding: "门口")!)
        let p0 = feedClearNear(&nav, startFrame: 1, yaw: 0)
        let empty = OfflineSceneFact(environment: .insideRoom, corridorLayout: .straight)
        _ = nav.ingestScene(empty, at: p0, currentPose: p0)
        XCTAssertTrue(nav.isSweeping)

        // Fast Vision detects a door candidate at yaw=40° while user already swept to yaw=75°
        let cap = pose(10, time: 4.0, yaw: 40)
        let cur = pose(12, time: 4.5, yaw: 75)
        _ = nav.ingestPose(cur)
        let fastCue = nav.ingestFastDoorSighting(region: .center, confidence: 0.85, at: cap, currentPose: cur)
        XCTAssertFalse(nav.isSweeping)
        XCTAssertEqual(fastCue?.kind, .turn)
        XCTAssertTrue(fastCue?.text.contains("门") == true && fastCue?.text.contains("左") == true)

        // User turns back to 40° and VLM confirms it was actually a bookshelf (door == .none) ->
        // heading 40° is suppressed for 25s so fast Vision won't nag on the same bookshelf again!
        let back = pose(20, time: 7.0, yaw: 40)
        _ = nav.ingestPose(back)
        _ = nav.ingestScene(empty, at: back, currentPose: back)
        let repeatFast = nav.ingestFastDoorSighting(region: .center, confidence: 0.85, at: pose(25, time: 11.5, yaw: 40), currentPose: pose(26, time: 11.7, yaw: 40))
        XCTAssertNil(repeatFast, "Rejected non-door heading must stay suppressed so wardrobes never loop")
    }

    func testSixtyHzPoseAndTenHzNearHazardsNeverSpamOrBuzzAndFilterFalseChairAndWallCoat() {
        // Replays the exact live3 failure (target="洗手间"): 60Hz poses + 10Hz obstacle/person frames
        // must NEVER produce a 60Hz emergencyStop / vibration storm!
        var nav = OfflineRouteCoordinator(target: Destination(wayfinding: "洗手间")!)
        _ = nav.markEnteredPublicArea(at: pose(0, time: 0))

        // 1. Unmeasured 2D chair crop (`nearest == nil`, kind == .chair) and low-conf/wall-coat person
        // MUST NOT trigger false hazards or block forward steps!
        let p0 = feedClearNear(&nav, startFrame: 1, yaw: 0)
        let distant2DChair = Sighting(kind: .chair, box: ImageBox(0.30, 0.34, 0.70, 0.96), confidence: 0.72, label: "chair")
        let wallCoat = Sighting(kind: .person, box: ImageBox(0.42, 0.20, 0.58, 0.44), confidence: 0.55)
        let noisyNear = NearField(
            pose: pose(6, time: p0.time + 0.15, yaw: 0),
            visible: true,
            sectors: stride(from: -60, through: 60, by: 15).map { Sector(angle: $0, state: $0 == 0 ? .occupied : .unknown, nearest: nil) },
            hazards: [distant2DChair, wallCoat],
            reason: nil,
            canCoachFraming: true
        )
        XCTAssertNil(nav.ingestNear(noisyNear), "2D distant chair crop & low-conf wall coat must not alarm")

        // 2. Establish an active corridor goal, then hammer 120 frames at 60Hz pose + 20 frames at 10Hz
        // alternating real close 3D obstacle (0.9m) and real close foreground person (conf=0.90) while stationary!
        let pReady = feedClearNear(&nav, startFrame: 10, yaw: 0)
        let corridor = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        let stepCue = nav.ingestScene(corridor, at: pReady, currentPose: pReady)
        XCTAssertEqual(stepCue?.kind, .advanceStep)

        let closePerson = Sighting(kind: .person, box: ImageBox(0.36, 0.18, 0.64, 0.92), confidence: 0.90)
        var emitted: [OfflineCue] = []
        let baseT = pReady.time + 0.05
        for i in 0..<120 {
            let t = baseT + Double(i) * (1.0 / 60.0)
            let p = pose(20 + i, time: t, yaw: 0)
            if let c = nav.ingestPose(p) { emitted.append(c) }
            if i % 6 == 0 {
                let isPerson = (i / 6) % 2 == 1
                let sectors = stride(from: -60, through: 60, by: 15).map { angle -> Sector in
                    Sector(angle: angle, state: (!isPerson && angle == 0) ? .occupied : .unknown, nearest: (!isPerson && angle == 0) ? 0.90 : nil)
                }
                let nf = NearField(pose: p, visible: true, sectors: sectors, hazards: isPerson ? [closePerson] : [], reason: nil, canCoachFraming: true)
                if let c = nav.ingestNear(nf) { emitted.append(c) }
            }
        }
        // First hazard revokes the active step ONCE; remaining 119 frames over 2 full seconds MUST stay completely quiet!
        XCTAssertEqual(emitted.count, 1, "Expected exactly 1 stop cue revoking active step, got \(emitted.count): \(emitted.map(\.text))")
        XCTAssertEqual(emitted.first?.kind, .emergencyStop)
        XCTAssertNil(nav.activeStepPermit)

        // 3. During "环绕四周" sweep while stationary, real people/obstacles across the room must NEVER buzz or alarm!
        var sweepNav = OfflineRouteCoordinator(target: Destination(wayfinding: "门口")!)
        let sp0 = feedClearNear(&sweepNav, startFrame: 1, yaw: 0)
        let wall = OfflineSceneFact(environment: .insideRoom, corridorLayout: .straight)
        _ = sweepNav.ingestScene(wall, at: sp0, currentPose: sp0)
        XCTAssertTrue(sweepNav.isSweeping)
        for i in 0..<15 {
            let p = pose(20 + i, time: sp0.time + 0.2 + Double(i) * 0.12, yaw: Double(i) * 4.0)
            let nf = NearField(pose: p, visible: true, sectors: clearNear(at: p).sectors, hazards: [closePerson], reason: nil, canCoachFraming: true)
            XCTAssertNil(sweepNav.ingestNear(nf), "Sweeping in place must never spam stationary person alarms")
        }
    }

    func testRestroomGenderPictogramIconsContinuousCorridorWalkAndEmptyFloorReflectionFilter() {
        // 1. Men's / Women's / Accessible restroom destinations parse distinctly.
        XCTAssertEqual(Destination("男洗手间"), .facility(.mensRestroom))
        XCTAssertEqual(Destination("女洗手间"), .facility(.womensRestroom))
        XCTAssertEqual(Destination("无障碍洗手间"), .facility(.accessibleRestroom))

        var nav = OfflineRouteCoordinator(target: .facility(.mensRestroom))
        _ = nav.markEnteredPublicArea(at: pose(0, time: 0))

        // 2. Open straight corridor issues CONTINUOUS corridor walk (not 90cm stop-and-go!).
        let p0 = feedClearNear(&nav, startFrame: 1, yaw: 0)
        let emptyCorridor = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        let walkCue = nav.ingestScene(emptyCorridor, at: p0, currentPose: p0)
        XCTAssertEqual(walkCue?.kind, .advanceStep)
        XCTAssertEqual(nav.activeStepPermit?.pace, .continuousCorridor)
        XCTAssertTrue(walkCue?.text.contains("向前走") == true)

        // 3. Monocular single-frame ARKit floor reflections (`hasDepthMap == false`, occupied 0.80m or 1-frame drop)
        // MUST NOT scream phantom obstacles/drops on a VLM-verified empty straight corridor!
        let pWalk1 = pose(10, time: p0.time + 0.4, yaw: 0, z: -0.6)
        _ = nav.ingestPose(pWalk1)
        let reflectionSectors = stride(from: -60, through: 60, by: 15).map { angle -> Sector in
            Sector(angle: angle, state: angle == 0 ? .occupied : .unknown, nearest: angle == 0 ? 0.80 : nil)
        }
        let reflectionNear = NearField(pose: pWalk1, visible: true, sectors: reflectionSectors, hazards: [], reason: nil, canCoachFraming: true)
        XCTAssertNil(nav.ingestNear(reflectionNear), "Monocular reflection point on empty corridor must not trigger phantom obstacle")
        XCTAssertNotNil(nav.activeStepPermit, "Continuous corridor walk must keep going past floor reflection noise")

        // 4. Rolling VLM at 1.8m forward confirms corridor is STILL clear -> seamlessly renews lease beyond 0.92m!
        let pWalk2 = pose(18, time: p0.time + 2.0, yaw: 0, z: -1.8)
        _ = nav.ingestPose(pWalk2)
        XCTAssertNotNil(nav.activeStepPermit, "Continuous walk must NOT force a dead stop at 0.92m!")
        let renewCue = nav.ingestScene(emptyCorridor, at: pWalk1, currentPose: pWalk2)
        XCTAssertNil(renewCue, "Seamless corridor renewal should stay calm and quiet")
        XCTAssertNotNil(nav.activeStepPermit)

        // 5. Rolling VLM spots a pure-ICON directional restroom sign (男女洗手间图标 + 向左箭头, ZERO OCR text!) ->
        // immediately stops walk & guides LEFT turn!
        let pSign = pose(26, time: p0.time + 4.2, yaw: 0, z: -3.0)
        _ = nav.ingestPose(pSign)
        let iconLeft = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight,
                                        signKind: .directionalSign, signRegion: .center, signReadable: .readable,
                                        signIcon: .restroomBoth, signArrow: .left)
        let leftCue = nav.ingestScene(iconLeft, at: pSign, currentPose: pSign)
        XCTAssertNil(nav.activeStepPermit)
        XCTAssertEqual(leftCue?.kind, .routeClue)
        XCTAssertEqual(nav.pendingTurn?.direction, .left)
        XCTAssertTrue(leftCue?.text.contains("向左转") == true)

        // 6. After turning left, facing WOMEN'S restroom pictogram while seeking MEN'S -> warns wrong gender, NEVER arrives!
        let pWomen = pose(40, time: p0.time + 9.0, yaw: -85, z: -3.0)
        _ = nav.ingestPose(pWomen)
        let womenIcon = OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .center,
                                         signKind: .doorPlaque, signRegion: .center, signReadable: .readable,
                                         signIcon: .restroomWomen)
        let wrongGender = nav.ingestScene(womenIcon, at: pWomen, currentPose: pWomen)
        XCTAssertEqual(wrongGender?.kind, .routeClue)
        XCTAssertTrue(wrongGender?.text.contains("女洗手间") == true && wrongGender?.text.contains("男洗手间") == true)
        XCTAssertNotEqual(nav.journey.stage, .arrived)

        // 7. Facing MEN'S restroom pictogram -> immediately verifies arrival with confirmation action!
        let pMen = pose(50, time: p0.time + 14.0, yaw: -85, x: -0.5, z: -3.0)
        _ = nav.ingestPose(pMen)
        let menIcon = OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .center,
                                       signKind: .doorPlaque, signRegion: .center, signReadable: .readable,
                                       signIcon: .restroomMen)
        let arrivedCue = nav.ingestScene(menIcon, at: pMen, currentPose: pMen)
        XCTAssertEqual(arrivedCue?.kind, .verifyArrival)
        XCTAssertTrue(arrivedCue?.text.contains("男洗手间") == true)
        XCTAssertEqual(nav.journey.action, .atDestination)

        // 8. Directory prompt must not use TTS-mispronounced "其余行" or "这一行".
        let dirBoard = WayfindingSigns(overviewLevel: "2F", signboard: true)
        var dirNav = OfflineRouteCoordinator(target: .room("BSG33"))
        let dirCue = dirNav.ingestSigns(dirBoard, ocrLines: [], at: pose(1, time: 1.0), entrance: nil)
        XCTAssertFalse(dirCue?.text.contains("其余行") == true)
        XCTAssertFalse(dirCue?.text.contains("这一行") == true)
    }

    func testWalk5SpokenSpacedRoomSectionArrowStaleDeadlockSideDoorsAndTargetSign() {
        // 1. Dictated spaced room codes ("S B 230", "B S G 33", "S B 二三零") normalize cleanly to `.room(...)`.
        XCTAssertEqual(Destination(wayfinding: "S B 230"), .room("SB230"))
        XCTAssertEqual(Destination(wayfinding: "B S G 33"), .room("BSG33"))
        XCTAssertEqual(Destination(wayfinding: "S B 二三零"), .room("SB230"))
        XCTAssertEqual(Destination(wayfinding: "请带我去 S B 230 教室"), .room("SB230"))
        XCTAssertNil(Destination("A 305")) // Strict parser unchanged.

        // 2. Real XJTLU multi-row directional board: "← Block B" banner above "Lecture Theatres / SB102 / SB220/SB230".
        let sb230 = Destination(wayfinding: "S B 230")!
        let xjtluLines = [
            SignLine("LEVEL 2", confidence: 0.90, bounds: CGRect(x: 0.25, y: 0.80, width: 0.20, height: 0.06)),
            SignLine("BLOCK", confidence: 1.00, bounds: CGRect(x: 0.35, y: 0.68, width: 0.14, height: 0.06)),
            SignLine("←BW", confidence: 0.30, bounds: CGRect(x: 0.13, y: 0.62, width: 0.28, height: 0.14)),
            SignLine("Lecture Theatres", confidence: 1.00, bounds: CGRect(x: 0.11, y: 0.49, width: 0.40, height: 0.08)),
            SignLine("SB102", confidence: 1.00, bounds: CGRect(x: 0.68, y: 0.49, width: 0.15, height: 0.08)),
            SignLine("阶梯教室", confidence: 0.80, bounds: CGRect(x: 0.10, y: 0.37, width: 0.22, height: 0.09)),
            SignLine("SB220/SB230", confidence: 1.00, bounds: CGRect(x: 0.47, y: 0.36, width: 0.20, height: 0.09))
        ]
        let xjtluFrame = FrameResult(lines: xjtluLines, reading: SignParser.analyze(xjtluLines, for: sb230))
        let xjtluSigns = WayfindingParser.read(xjtluFrame, for: sb230)
        XCTAssertEqual(xjtluSigns.target, .listed(RouteSite(level: nil, landmark: nil, arrow: .left)))

        var roomNav = OfflineRouteCoordinator(target: sb230)
        let p0 = pose(1, time: 1.0, yaw: 0)
        _ = roomNav.ingestPose(p0)
        let leftCue = roomNav.ingestSigns(xjtluSigns, ocrLines: xjtluLines, at: p0, currentPose: p0, entrance: nil)
        XCTAssertEqual(leftCue?.kind, .routeClue)
        XCTAssertTrue(leftCue?.text.contains("左") == true)
        XCTAssertEqual(roomNav.pendingTurn?.direction, .left)

        // 3. During active `pendingTurn`, blurry hints, fire hydrants, posters, and LEVEL 2 NEVER contradict or clear the turn!
        let p1 = pose(2, time: 2.0, yaw: -5)
        _ = roomNav.ingestPose(p1)
        let noiseLines = [
            SignLine("FIRE HYDRANT", confidence: 0.50, bounds: CGRect(x: 0.75, y: 0.4, width: 0.2, height: 0.08)),
            SignLine("Research Poster Exhibition", confidence: 0.45, bounds: CGRect(x: 0.75, y: 0.5, width: 0.2, height: 0.08)),
            SignLine("田國→", confidence: 0.40, bounds: CGRect(x: 0.75, y: 0.6, width: 0.15, height: 0.08))
        ]
        XCTAssertNil(roomNav.ingestSigns(WayfindingSigns(), ocrLines: noiseLines, at: p1, currentPose: p1, entrance: nil))
        XCTAssertNil(roomNav.ingestSigns(WayfindingSigns(currentLevel: "2F"), ocrLines: [], at: p1, currentPose: p1, entrance: nil))
        XCTAssertEqual(roomNav.pendingTurn?.direction, .left)

        // 4. Stale-scene deadlock fix + side glass doors in corridor allow smooth continuous walking!
        var walkNav = OfflineRouteCoordinator(target: .facility(.restroom))
        let capPose = pose(10, time: 10.0, yaw: 0)
        _ = walkNav.ingestPose(capPose)
        // Simulate VLM taking 8.4s on a warm device while user stood still; NearField is fresh at t=18.2 & 18.4.
        let pNow1 = pose(11, time: 18.2, yaw: 1)
        let pNow2 = pose(12, time: 18.4, yaw: 0)
        _ = walkNav.ingestPose(pNow1)
        _ = walkNav.ingestNear(clearNear(at: pNow1))
        _ = walkNav.ingestPose(pNow2)
        _ = walkNav.ingestNear(clearNear(at: pNow2))
        let sideDoorCorridor = OfflineSceneFact(
            environment: .corridorOrLobby,
            doorStatus: .glassDoor,
            doorRegion: .right,
            passableAisle: .center,
            corridorLayout: .straight
        )
        XCTAssertTrue(sideDoorCorridor.confirmsEmptyStraightCorridor)
        let walkCue = walkNav.ingestScene(sideDoorCorridor, at: capPose, currentPose: pNow2)
        XCTAssertEqual(walkCue?.kind, .advanceStep)
        XCTAssertEqual(walkNav.activeStepPermit?.pace, .continuousCorridor)

        // 5. Floor header "2F" deduplicates cleanly (never loops!) & wall sign never triggers 4F side-aisle turn.
        var liftNav = OfflineRouteCoordinator(target: .facility(.lift))
        let lp1 = pose(20, time: 20.0, yaw: 0)
        _ = liftNav.ingestPose(lp1)
        let floorCue1 = liftNav.ingestSigns(WayfindingSigns(currentLevel: "2F"), ocrLines: [], at: lp1, currentPose: lp1, entrance: nil)
        XCTAssertNotNil(floorCue1)
        let lp2 = pose(21, time: 26.0, yaw: 2)
        _ = liftNav.ingestPose(lp2)
        let floorCue2 = liftNav.ingestSigns(WayfindingSigns(currentLevel: "2F"), ocrLines: [], at: lp2, currentPose: lp2, entrance: nil)
        XCTAssertNil(floorCue2)

        // TargetSignReadout says lift is NOT on this directional board -> honest one-shot notice & suppresses loops!
        let notHere = OfflineTargetSignFact(signIcon: .directionalBoard, status: .notOnSign, targetArrow: nil, region: .center)
        let honestBoardCue = liftNav.ingestTargetSign(notHere, ocrLines: [], at: lp2, currentPose: lp2)
        XCTAssertEqual(honestBoardCue?.kind, .routeClue)
        XCTAssertTrue(honestBoardCue?.text.contains("没有指向") == true)
        XCTAssertTrue(liftNav.alreadyCheckedIrrelevantSign(at: lp2))

        // Close-up wall sign with bogus side aisle MUST NOT turn user into wall!
        let lp3 = pose(22, time: 30.0, yaw: 1)
        _ = liftNav.ingestPose(lp3)
        let wallSignScene = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .right, corridorLayout: .unclear, signKind: .directionalSign, signRegion: .center, signReadable: .tooFarOrAngled, signIcon: .directionalBoard)
        let wallCue = liftNav.ingestScene(wallSignScene, at: lp3, currentPose: lp3)
        XCTAssertNil(liftNav.pendingTurn)
        XCTAssertNotEqual(wallCue?.kind, .turn)

        // 6. Room safety gate on TargetSignReadout: rejects hallucinated room arrow without OCR corroboration, accepts WITH OCR corroboration!
        var safeRoomNav = OfflineRouteCoordinator(target: .room("SB230"))
        let sp = pose(30, time: 30.0, yaw: 0)
        _ = safeRoomNav.ingestPose(sp)
        let vlmLeft = OfflineTargetSignFact(signIcon: .directionalBoard, status: .directionalClue, targetArrow: .left, region: .center)
        XCTAssertNil(safeRoomNav.ingestTargetSign(vlmLeft, ocrLines: [SignLine("LEVEL 2", confidence: 0.9)], at: sp, currentPose: sp))
        let acceptedRoomCue = safeRoomNav.ingestTargetSign(vlmLeft, ocrLines: [SignLine("SB220/SB230", confidence: 0.5)], at: sp, currentPose: sp)
        XCTAssertEqual(acceptedRoomCue?.kind, .routeClue)
        XCTAssertEqual(safeRoomNav.pendingTurn?.direction, .left)
    }

    func testWalk6BrightWallNoDarkSpamContinuousWalkRoomSeriesAndNoBlurryFacilitySpam() {
        // 1. Bright wall (`env=unclear`, `isBlankOrCovered=false`) MUST trigger "环绕四周" sweep, NEVER "画面太暗"!
        var wallNav = OfflineRouteCoordinator(target: .facility(.mensRestroom))
        let wp = pose(1, time: 1.0, yaw: 0)
        _ = wallNav.ingestPose(wp)
        let brightWall = OfflineSceneFact(environment: .unclear)
        XCTAssertFalse(brightWall.isEmpty)
        let wallCue = wallNav.ingestScene(brightWall, at: wp, currentPose: wp)
        XCTAssertFalse(wallCue?.text.contains("太暗") == true)
        XCTAssertTrue(wallNav.isSweeping)

        // Truly blank/covered lens (`isBlankOrCovered=true`) DOES report dark/covered lens.
        var darkNav = OfflineRouteCoordinator(target: .facility(.mensRestroom))
        _ = darkNav.ingestPose(wp)
        let covered = OfflineSceneFact(isBlankOrCovered: true)
        let darkCue = darkNav.ingestScene(covered, at: wp, currentPose: wp)
        XCTAssertTrue(darkCue?.text.contains("太暗") == true)

        // 2. Facility targets NEVER spam blurry directional hints on weak `←Block` OCR noise!
        var facNav = OfflineRouteCoordinator(target: .facility(.mensRestroom))
        let fp = pose(2, time: 2.0, yaw: 0)
        _ = facNav.ingestPose(fp)
        let weakBoard = [
            SignLine("←Block", confidence: 0.30, bounds: CGRect(x: 0.3, y: 0.6, width: 0.2, height: 0.08)),
            SignLine("SB102", confidence: 0.45, bounds: CGRect(x: 0.5, y: 0.4, width: 0.15, height: 0.06))
        ]
        XCTAssertNil(facNav.ingestSigns(WayfindingSigns(), ocrLines: weakBoard, at: fp, currentPose: fp, entrance: nil))

        // 3. RoomTrail for 3-digit room SB230 MUST NOT compare across hundreds-series (SB220 -> SB102 must NOT U-turn!)
        // and directional board with SB102 + weak SB220/SB230 must NOT emit `nearbyRoom = "SB102"`.
        var trail = RoomTrail()
        let r1 = pose(10, time: 10.0, x: 0, z: 0)
        let r2 = pose(11, time: 12.0, x: 0, z: -2.0)
        XCTAssertEqual(trail.record("SB220", at: r1, for: .room("SB230")), .firstReference(code: "SB220"))
        XCTAssertEqual(trail.record("SB102", at: r2, for: .room("SB230")), .none)

        let dirWithSB102 = [
            SignLine("←Block", confidence: 0.30, bounds: CGRect(x: 0.2, y: 0.7, width: 0.2, height: 0.06)),
            SignLine("SB102", confidence: 1.00, bounds: CGRect(x: 0.5, y: 0.5, width: 0.15, height: 0.06)),
            SignLine("SB220/SB230", confidence: 0.30, bounds: CGRect(x: 0.5, y: 0.4, width: 0.25, height: 0.06))
        ]
        let parsedDir = WayfindingParser.read(FrameResult(lines: dirWithSB102, reading: SignParser.analyze(dirWithSB102, for: .room("SB230"))), for: .room("SB230"))
        XCTAssertNil(parsedDir.nearbyRoom)

        // 4. Continuous corridor walk survives 5m walking, 0.9m lateral drift, brief pauses, and momentary blurry VLM frames!
        var walkNav = OfflineRouteCoordinator(target: .room("SB230"))
        let s0 = feedClearNear(&walkNav, startFrame: 20, yaw: 0, x: 0, z: 0)
        let straight = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        let go = walkNav.ingestScene(straight, at: s0, currentPose: s0)
        XCTAssertEqual(go?.kind, .advanceStep)
        XCTAssertEqual(walkNav.activeStepPermit?.pace, .continuousCorridor)

        // Walk forward 5.0m with 0.9m lateral sway and brief pause -> still active (no premature stepLimit/leftStrip/stepCompleted!)
        let w1 = pose(30, time: s0.time + 1.0, yaw: 5, x: 0.3, z: -1.5)
        let w2 = pose(31, time: s0.time + 2.5, yaw: 10, x: 0.9, z: -3.5)
        let w3 = pose(32, time: s0.time + 4.0, yaw: 5, x: 0.9, z: -5.0)
        XCTAssertNil(walkNav.ingestPose(w1))
        let driftNotice = walkNav.ingestPose(w2)
        if let driftNotice {
            XCTAssertEqual(driftNotice.kind, .status, "Lateral sway should issue gentle steering cue, not stop")
        }
        if let driftNotice3 = walkNav.ingestPose(w3) {
            XCTAssertEqual(driftNotice3.kind, .status, "Remaining 0.9m off-center may issue gentle steering cue, not stop")
        }
        XCTAssertNotNil(walkNav.activeStepPermit)

        // Momentary motion-blurred `unclear` VLM frame while walking does NOT kill the walk or shout "太暗"!
        XCTAssertNil(walkNav.ingestScene(OfflineSceneFact(environment: .unclear), at: w3, currentPose: w3))
        XCTAssertNotNil(walkNav.activeStepPermit)

        // Monocular floor reflection speck at 0.75m (3 frames, hasDepthMap=false) does NOT fire phantom obstacle!
        let floorSpeck = NearField(
            pose: w3, visible: true,
            sectors: stride(from: -60, through: 60, by: 15).map { angle in
                angle == 0 ? Sector(angle: 0, state: .occupied, nearest: 0.75) : Sector(angle: angle, state: .unknown)
            },
            hazards: [], reason: nil, hasDepthMap: false, canCoachFraming: true
        )
        XCTAssertNil(walkNav.ingestNear(floorSpeck))
    }

    func testV6ContinuousWalkDriftAndCornerForkDeadEndTurns() {
        // 1. Wide straight corridor with a bystander strictly on the far right STILL grants continuous walking!
        var nav = OfflineRouteCoordinator(target: .room("SB230"))
        let p0 = feedClearNear(&nav, startFrame: 1, yaw: 0, x: 0, z: 0)
        let sidePersonStraight = OfflineSceneFact(
            environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight,
            obstacle: .person, obstacleRegion: .right
        )
        let startCue = nav.ingestScene(sidePersonStraight, at: p0, currentPose: p0)
        XCTAssertEqual(startCue?.kind, .advanceStep)
        XCTAssertEqual(nav.activeStepPermit?.pace, .continuousCorridor)

        // 2. Hard-locked corridor axis: rolling `clearCorridor` renewal keeps walk alive WITHOUT frog-boiling
        // chasing a crooked heading — sustained 12° veer steers left immediately while staying smoothly walking!
        let p1 = pose(10, time: p0.time + 1.5, yaw: 12, x: 0.25, z: -1.5)
        XCTAssertNil(nav.ingestPose(p1))
        XCTAssertNil(nav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: p1, currentPose: p1))
        XCTAssertEqual(nav.activeStepPermit?.targetHeading, 0, "Rolling renewal must NEVER chase crooked user heading")
        let p2 = pose(11, time: p0.time + 2.0, yaw: 12, x: 0.35, z: -2.0)
        let steerCue = nav.ingestPose(p2)
        XCTAssertEqual(steerCue?.kind, .status, "Sustained 12° heading drift must actively steer without stopping")
        XCTAssertTrue(steerCue?.text.contains("向左") == true)
        XCTAssertNotNil(nav.activeStepPermit, "Rolling renewal must keep walk alive while actively steering drift")

        // 3. Reaching a corridor bend while walking IMMEDIATELY stops straight walk & guides turn with mid-turn tick!
        let bendRight = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .right, corridorLayout: .turnRight,
                                         signKind: .directionalSign, signRegion: .center, signReadable: .tooFarOrAngled)
        let bendCue = nav.ingestScene(bendRight, at: p2, currentPose: p2)
        XCTAssertNil(nav.activeStepPermit)
        XCTAssertEqual(bendCue?.kind, .turn)
        XCTAssertEqual(nav.pendingTurn?.direction, .right)

        // Turning halfway (~34°) triggers subtle mid-turn haptic tick; turning to 62° triggers live "到位了，请停住！"
        let midTurn = pose(12, time: p2.time + 0.5, yaw: 46, x: 0.35, z: -2.0)
        XCTAssertNil(nav.ingestPose(midTurn))
        XCTAssertTrue(nav.consumeTurnTickHaptic(), "Midway through 76° turn must trigger tactile tracking tick")
        let reachedTurn = pose(13, time: p2.time + 1.1, yaw: 76, x: 0.35, z: -2.0)
        let stopCue = nav.ingestPose(reachedTurn)
        XCTAssertTrue(stopCue?.text.contains("到位") == true && stopCue?.text.contains("停") == true)

        // 4. Walking continuously into a T-junction/fork IMMEDIATELY revokes walk and stops to scan!
        var forkNav = OfflineRouteCoordinator(target: .facility(.mensRestroom))
        let f0 = feedClearNear(&forkNav, startFrame: 20, yaw: 0, x: 0, z: 0)
        XCTAssertEqual(forkNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: f0, currentPose: f0)?.kind, .advanceStep)
        let f1 = pose(30, time: f0.time + 2.0, yaw: 0, x: 0, z: -2.0)
        _ = forkNav.ingestPose(f1)
        let forkCue = forkNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .forkOrJunction), at: f1, currentPose: f1)
        XCTAssertNil(forkNav.activeStepPermit)
        XCTAssertEqual(forkCue?.kind, .inspect)
        XCTAssertTrue(forkCue?.text.contains("岔路口") == true)

        // 5. Walking continuously into a dead-end wall IMMEDIATELY revokes walk and triggers scan (never walks into wall)!
        var wallNav = OfflineRouteCoordinator(target: .room("SB230"))
        let w0 = feedClearNear(&wallNav, startFrame: 40, yaw: 0, x: 0, z: 0)
        XCTAssertEqual(wallNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: w0, currentPose: w0)?.kind, .advanceStep)
        let w1 = pose(50, time: w0.time + 2.0, yaw: 0, x: 0, z: -2.0)
        _ = wallNav.ingestPose(w1)
        let wallCue = wallNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .none, corridorLayout: .deadEndOrWall), at: w1, currentPose: w1)
        XCTAssertNil(wallNav.activeStepPermit)
        XCTAssertNotNil(wallCue)
        XCTAssertTrue(wallNav.isSweeping || wallCue?.kind == .turn || wallCue?.kind == .inspect)
    }

    func testV7LiveDriftCorrectionCrossFloorCrossBlockSweepCorridorAndNoDuplicateTurn() {
        // 1. Live walking drift correction: veering +15° right for 0.5s while walking emits gentle steering cue WITHOUT stopping!
        var walkNav = OfflineRouteCoordinator(target: .room("SD102"))
        let p0 = feedClearNear(&walkNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        XCTAssertEqual(walkNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: p0, currentPose: p0)?.kind, .advanceStep)
        // Walk forward 0.6m straight, then veer +15° right for 0.5s
        _ = walkNav.ingestPose(pose(10, time: p0.time + 0.5, yaw: 0, x: 0, z: -0.6))
        XCTAssertNil(walkNav.ingestPose(pose(11, time: p0.time + 0.8, yaw: 15, x: 0.1, z: -1.0)))
        let steerLeft = walkNav.ingestPose(pose(12, time: p0.time + 1.3, yaw: 15, x: 0.25, z: -1.5))
        XCTAssertEqual(steerLeft?.kind, .status)
        XCTAssertTrue(steerLeft?.text.hasPrefix("向左") == true, "Action-first left correction required! Got: \(steerLeft?.text ?? "nil")")
        XCTAssertNotNil(walkNav.activeStepPermit, "Gentle steering correction must NOT stop continuous walking!")

        // 2. Full Cross-Floor journey: target SD305 (3F) starting on 1F next to SD102 -> seeks Elevator/Stairs -> arrives -> auto-resumes on 3F!
        var cfNav = OfflineRouteCoordinator(target: .room("SD305"))
        XCTAssertEqual(cfNav.targetFloorHint, "3F")
        let c0 = pose(20, time: 10.0, yaw: 0)
        _ = cfNav.ingestPose(c0)
        let sd102Cue = cfNav.ingestSigns(WayfindingSigns(nearbyRoom: "SD102"), ocrLines: [SignLine("SD102", confidence: 0.95)], at: c0, currentPose: c0, entrance: nil)
        XCTAssertTrue(cfNav.isSeekingFloorTransfer, "Seeing SD102 when looking for SD305 must trigger 1F -> 3F transfer!")
        XCTAssertTrue(sd102Cue?.text.contains("1楼") == true && sd102Cue?.text.contains("3楼") == true && sd102Cue?.text.contains("电梯") == true)

        // Follow elevator right arrow during cross-floor mode
        let liftArrow = OfflineTargetSignFact(signIcon: .elevator, status: .directionalClue, targetArrow: .right, region: .center)
        let liftCue = cfNav.ingestTargetSign(liftArrow, ocrLines: [], at: c0, currentPose: c0)
        XCTAssertEqual(liftCue?.kind, .routeClue)
        XCTAssertEqual(cfNav.pendingTurn?.direction, .right)

        // Arrive at elevator entrance -> enters .atTransfer
        let c1 = pose(25, time: 18.0, yaw: 85)
        _ = cfNav.ingestPose(c1)
        let liftHere = OfflineTargetSignFact(signIcon: .elevator, status: .entranceHere, targetArrow: nil, region: .center)
        let atLiftCue = cfNav.ingestTargetSign(liftHere, ocrLines: [], at: c1, currentPose: c1)
        XCTAssertEqual(atLiftCue?.kind, .verifyArrival)
        XCTAssertEqual(cfNav.pendingConfirmAction, .atTransfer)

        // Exit elevator on 3F (LEVEL 3 sign) -> automatically returns to .sameFloor searching for SD305!
        let c2 = pose(30, time: 45.0, yaw: 85)
        _ = cfNav.ingestPose(c2)
        let arrived3F = cfNav.ingestSigns(WayfindingSigns(currentLevel: "3F"), ocrLines: [SignLine("LEVEL 3", confidence: 0.95)], at: c2, currentPose: c2, entrance: nil)
        XCTAssertFalse(cfNav.isSeekingFloorTransfer)
        XCTAssertEqual(cfNav.crossFloorPhase, .sameFloor)
        XCTAssertTrue(arrived3F?.text.contains("3楼") == true && arrived3F?.text.contains("SD305") == true)

        // 3. Cross-Block sign matching: looking for SD305, reads "← Block D" -> guides left turn!
        var blockNav = OfflineRouteCoordinator(target: .room("SD305"))
        let b0 = pose(40, time: 5.0, yaw: 0)
        _ = blockNav.ingestPose(b0)
        let blockLines = [SignLine("← Block D", confidence: 0.85, bounds: CGRect(x: 0.2, y: 0.4, width: 0.4, height: 0.1))]
        let parsedBlock = WayfindingParser.read(FrameResult(lines: blockLines, reading: SignParser.analyze(blockLines, for: .room("SD305"))), for: .room("SD305"))
        XCTAssertEqual(parsedBlock.blockHintArrow, .left)
        let blockCue = blockNav.ingestSigns(parsedBlock, ocrLines: blockLines, at: b0, currentPose: b0, entrance: nil)
        XCTAssertEqual(blockNav.pendingTurn?.direction, .left)
        XCTAssertTrue(blockCue?.text.contains("Block D") == true)

        // 4. Duplicate same-direction turn within 0.5s does NOT reset originHeading or repeat "包含「SD102」"!
        var dupNav = OfflineRouteCoordinator(target: .room("SD102"))
        let d0 = pose(50, time: 1.0, yaw: 0)
        _ = dupNav.ingestPose(d0)
        let sd102Left = WayfindingSigns(target: .listed(RouteSite(arrow: .left)), rangeEvidence: "SD102")
        let firstTurnCue = dupNav.ingestSigns(sd102Left, ocrLines: [SignLine("← SD102", confidence: 0.9)], at: d0, currentPose: d0, entrance: nil)
        XCTAssertEqual(dupNav.pendingTurn?.originHeading, 0)
        XCTAssertFalse(firstTurnCue?.text.contains("包含「SD102」") == true)
        let d1 = pose(51, time: 1.5, yaw: -22)
        _ = dupNav.ingestPose(d1)
        let dupCue = dupNav.ingestSigns(sd102Left, ocrLines: [SignLine("← SD102", confidence: 0.9)], at: d1, currentPose: d1, entrance: nil)
        XCTAssertNil(dupCue, "Duplicate same-direction sign mid-turn must NOT reset turn or double-speak")
        XCTAssertEqual(dupNav.pendingTurn?.originHeading, 0, "Origin heading must remain locked at 0°")

        // 5. Corridor sweep catches wide-open straight corridor instead of giving up with honestStop (170708 regression!)
        var sweepNav = OfflineRouteCoordinator(target: .room("SD305"))
        let sw0 = pose(60, time: 1.0, yaw: 0)
        _ = sweepNav.ingestPose(sw0)
        _ = sweepNav.ingestScene(OfflineSceneFact(environment: .unclear), at: sw0, currentPose: sw0)
        XCTAssertTrue(sweepNav.isSweeping)
        let swCap = pose(61, time: 3.0, yaw: 70)
        let swNow = pose(62, time: 4.5, yaw: 110)
        _ = sweepNav.ingestPose(swNow)
        let caughtCorridor = sweepNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: swCap, currentPose: swNow)
        XCTAssertFalse(sweepNav.isSweeping, "Spotting open straight corridor during sweep must stop sweep!")
        XCTAssertTrue(caughtCorridor?.text.contains("直通走廊") == true)
    }

    func testV8VisualCorridorLockOnTurnAntiFlipFlopHardLockedDriftAndSignSafety() {
        // 1. Bare "→" top icon row AND opposite-side "→ B" header MUST NOT poison "← D / SD102" with .right!
        let multiBoard = [
            SignLine("→", confidence: 0.90, bounds: CGRect(x: 0.72, y: 0.85, width: 0.08, height: 0.05)),
            SignLine("← D", confidence: 0.95, bounds: CGRect(x: 0.12, y: 0.72, width: 0.18, height: 0.06)),
            SignLine("→ B", confidence: 0.95, bounds: CGRect(x: 0.70, y: 0.71, width: 0.18, height: 0.06)),
            SignLine("Lecture Theatre", confidence: 0.90, bounds: CGRect(x: 0.12, y: 0.60, width: 0.28, height: 0.05)),
            SignLine("SD102", confidence: 0.95, bounds: CGRect(x: 0.12, y: 0.52, width: 0.16, height: 0.06))
        ]
        let parsedMulti = WayfindingParser.read(FrameResult(lines: multiBoard, reading: SignParser.analyze(multiBoard, for: .room("SD102"))), for: .room("SD102"))
        XCTAssertEqual(parsedMulti.target, .listed(RouteSite(arrow: .left)), "Left-column SD102 must inherit ← D, NEVER opposite-column → B or bare →!")

        // 2. Directional board with "Lecture Theatre / SD102 / Block" (weak arrow) MUST NEVER falsely become `.plate`!
        let dirBoardNotPlate = [
            SignLine("← D Block", confidence: 0.35, bounds: CGRect(x: 0.12, y: 0.72, width: 0.22, height: 0.06)),
            SignLine("Lecture Theatre", confidence: 0.90, bounds: CGRect(x: 0.12, y: 0.60, width: 0.28, height: 0.05)),
            SignLine("SD102", confidence: 0.95, bounds: CGRect(x: 0.12, y: 0.52, width: 0.16, height: 0.06))
        ]
        let parsedNoPlate = WayfindingParser.read(FrameResult(lines: dirBoardNotPlate, reading: SignParser.analyze(dirBoardNotPlate, for: .room("SD102"))), for: .room("SD102"))
        XCTAssertNotEqual(parsedNoPlate.target, .plate, "Directional board mentioning Block/arrow must never fake door-plaque arrival!")

        // 3. "← D" / "D Block" shorthand matches cross-block `blockHintArrow == .left` for SD102!
        let shortBlock = [SignLine("← D", confidence: 0.90, bounds: CGRect(x: 0.2, y: 0.6, width: 0.2, height: 0.08))]
        let parsedShortBlock = WayfindingParser.read(FrameResult(lines: shortBlock, reading: SignParser.analyze(shortBlock, for: .room("SD102"))), for: .room("SD102"))
        XCTAssertEqual(parsedShortBlock.blockHintArrow, .left)

        // 4. Mid-turn anti-flip-flop + step invalidation + Visual Corridor Lock-On!
        var turnNav = OfflineRouteCoordinator(target: .room("SD102"))
        let t0 = feedClearNear(&turnNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        // Start walking forward first so there IS an active forward step permit
        XCTAssertEqual(turnNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: t0, currentPose: t0)?.kind, .advanceStep)
        XCTAssertNotNil(turnNav.activeStepPermit)

        // Sign says SD102 ← -> starts left turn AND invalidates forward step permit!
        let t1 = pose(10, time: t0.time + 0.5, yaw: 0, x: 0, z: -0.5)
        _ = turnNav.ingestPose(t1)
        let leftCue = turnNav.ingestSigns(WayfindingSigns(target: .listed(RouteSite(arrow: .left)), rangeEvidence: "SD102"), ocrLines: [SignLine("SD102", confidence: 0.9)], at: t1, currentPose: t1, entrance: nil)
        XCTAssertEqual(leftCue?.kind, .routeClue)
        XCTAssertNil(turnNav.activeStepPermit, "Starting guided turn must invalidate stale forward step permit!")
        XCTAssertEqual(turnNav.pendingTurn?.direction, .left)
        XCTAssertEqual(turnNav.pendingTurn?.locksOnOpenCorridor, true)

        // Noisy opposite SD102 → frame 0.8s later MUST NOT flip pendingTurn to .right!
        let t2 = pose(11, time: t1.time + 0.8, yaw: -15, x: 0, z: -0.5)
        XCTAssertNil(turnNav.ingestPose(t2))
        let noisyRight = turnNav.ingestSigns(WayfindingSigns(target: .listed(RouteSite(arrow: .right)), rangeEvidence: "SD102"), ocrLines: [SignLine("SD102", confidence: 0.9)], at: t2, currentPose: t2, entrance: nil)
        XCTAssertNil(noisyRight, "Noisy opposite directional arrow mid-turn must be rejected!")
        XCTAssertEqual(turnNav.pendingTurn?.direction, .left)

        // User turns left to -42° (NOT yet at 58° gyro fallback!) and camera sees open straight corridor -> INSTANT visual lock-on!
        let tCap = pose(12, time: t1.time + 1.8, yaw: -42, x: 0, z: -0.5)
        let tCur = pose(13, time: t1.time + 2.6, yaw: -46, x: 0, z: -0.5)
        _ = turnNav.ingestPose(tCur)
        let lockCue = turnNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: tCap, currentPose: tCur)
        XCTAssertNil(turnNav.pendingTurn, "Visual corridor lock-on must finalize turn right on the open corridor!")
        XCTAssertTrue(lockCue?.text.contains("正前方就是走廊") == true, "Got: \(lockCue?.text ?? "nil")")
        XCTAssertEqual(turnNav.activeGoal?.kind, .corridorDirection)

        // 5. Hard-locked cumulative lateral drift across rolling lease renewals + visual aimedLeft correction!
        var driftNav = OfflineRouteCoordinator(target: .room("SD102"))
        let d0 = feedClearNear(&driftNav, startFrame: 30, yaw: 0, x: 0, z: 0)
        // Starting crooked (aimedLeft) offsets initial corridor heading by +10° right toward centerline!
        let aimedLeftScene = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight, visualDrift: .aimedLeft)
        let startCrooked = driftNav.ingestScene(aimedLeftScene, at: d0, currentPose: d0)
        XCTAssertEqual(startCrooked?.kind, .advanceStep)
        XCTAssertTrue(startCrooked?.text.contains("向右微调") == true)
        XCTAssertEqual(driftNav.activeStepPermit?.targetHeading, 10)

        // Straight walking at +5° (within normal straight tolerance) with lateral shift from old start pose
        // MUST NOT emit bogus "靠右侧偏了" false alarms when walking straight down a hallway!
        var latNav = OfflineRouteCoordinator(target: .room("SD102"))
        let l0 = feedClearNear(&latNav, startFrame: 50, yaw: 0, x: 0, z: 0)
        XCTAssertEqual(latNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: l0, currentPose: l0)?.kind, .advanceStep)
        let l1 = pose(60, time: l0.time + 1.5, yaw: 5, x: 0.22, z: -2.0)
        _ = latNav.ingestPose(l1)
        XCTAssertNil(latNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: l1, currentPose: l1))
        let l2 = pose(61, time: l0.time + 3.0, yaw: 5, x: 0.44, z: -4.0)
        XCTAssertNil(latNav.ingestPose(l2), "Walking straight at +5° must NOT trigger bogus corridorOrigin lateral drift!")

        // Visual aimedRight while walking nudges corridor axis left and emits immediate steering cue!
        let visDriftCue = latNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight, visualDrift: .aimedRight), at: l2, currentPose: l2)
        XCTAssertEqual(visDriftCue?.kind, .status)
        XCTAssertTrue(visDriftCue?.text.contains("略偏右墙") == true)
        XCTAssertEqual(latNav.activeStepPermit?.targetHeading, -10)

        // 6. Far closedDoor@center down an explicitly straight open corridor MUST NOT fire false emergency stop!
        let farDoorCorridor = OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .center, passableAisle: .center, corridorLayout: .straight)
        XCTAssertFalse(farDoorCorridor.blocksCenterForward)
        XCTAssertTrue(farDoorCorridor.confirmsEmptyStraightCorridor)
        let l3 = pose(62, time: l0.time + 5.0, yaw: -10, x: 0.35, z: -6.0)
        _ = latNav.ingestPose(l3)
        XCTAssertNil(latNav.ingestScene(farDoorCorridor, at: l3, currentPose: l3))
        XCTAssertNotNil(latNav.activeStepPermit, "Distant end-of-hall door must NOT emergency-stop straight corridor walking!")

        // 7. ARKit vertical corridor-wall axis lock: even when the user STARTS walking 14° crooked from t=0,
        // 3 consecutive flanking vertical wall readings lock `targetHeading` to the true 0° corridor axis and immediately steer left!
        var wallAxisNav = OfflineRouteCoordinator(target: .room("SD102"))
        let w0 = feedClearNear(&wallAxisNav, startFrame: 80, yaw: 14, x: 0, z: 0)
        XCTAssertEqual(wallAxisNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: w0, currentPose: w0)?.kind, .advanceStep)
        XCTAssertEqual(wallAxisNav.activeStepPermit?.targetHeading, 14)

        func nearWithWall(frame: Int, time: Double, yaw: Double, z: Double, wallHeading: Double, leftMeters: Double? = 1.2, rightMeters: Double? = 1.2) -> NearField {
            let p = pose(frame, time: time, yaw: yaw, x: 0, z: z)
            return NearField(
                pose: p, visible: true,
                sectors: stride(from: -60, through: 60, by: 15).map { Sector(angle: $0, state: .unknown) },
                hazards: [], reason: nil, hasDepthMap: false, canCoachFraming: true,
                corridorWallHeading: wallHeading, leftWallMeters: leftMeters, rightWallMeters: rightMeters
            )
        }
        // Walk forward 0.5m still crooked at +14° while ARKit vertical wall reports true corridor axis = 0°
        _ = wallAxisNav.ingestPose(pose(90, time: w0.time + 0.2, yaw: 14, x: 0.1, z: -0.4))
        _ = wallAxisNav.ingestNear(nearWithWall(frame: 90, time: w0.time + 0.2, yaw: 14, z: -0.4, wallHeading: 0))
        _ = wallAxisNav.ingestPose(pose(91, time: w0.time + 0.4, yaw: 14, x: 0.15, z: -0.6))
        _ = wallAxisNav.ingestNear(nearWithWall(frame: 91, time: w0.time + 0.4, yaw: 14, z: -0.6, wallHeading: 0))
        _ = wallAxisNav.ingestPose(pose(92, time: w0.time + 0.6, yaw: 14, x: 0.2, z: -0.8))
        _ = wallAxisNav.ingestNear(nearWithWall(frame: 92, time: w0.time + 0.6, yaw: 14, z: -0.8, wallHeading: 0))
        XCTAssertEqual(wallAxisNav.activeStepPermit?.targetHeading, 0, "3 consistent vertical wall frames must lock corridor axis to 0°!")
        XCTAssertEqual(wallAxisNav.activeStepPermit?.wallAxisLocked, true)
        // Sustained 0.35s later still crooked at +14° -> IMMEDIATELY steers left!
        let wallSteer = wallAxisNav.ingestPose(pose(93, time: w0.time + 1.0, yaw: 14, x: 0.3, z: -1.1))
        XCTAssertEqual(wallSteer?.kind, .status)
        XCTAssertTrue(wallSteer?.text.hasPrefix("向左") == true, "Got: \(wallSteer?.text ?? "nil")")

        // 8. Metric monocular side-wall proximity (`leftWallMeters <= 0.56`) nudges right after 3 frames WITHOUT LiDAR!
        var sideWallNav = OfflineRouteCoordinator(target: .room("SD102"))
        let sw0 = feedClearNear(&sideWallNav, startFrame: 110, yaw: 0, x: 0, z: 0)
        XCTAssertEqual(sideWallNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: sw0, currentPose: sw0)?.kind, .advanceStep)
        _ = sideWallNav.ingestNear(nearWithWall(frame: 120, time: sw0.time + 0.5, yaw: 0, z: -0.5, wallHeading: 0, leftMeters: 0.55, rightMeters: 1.65))
        _ = sideWallNav.ingestNear(nearWithWall(frame: 121, time: sw0.time + 0.7, yaw: 0, z: -0.7, wallHeading: 0, leftMeters: 0.55, rightMeters: 1.65))
        let sideCue = sideWallNav.ingestNear(nearWithWall(frame: 122, time: sw0.time + 0.9, yaw: 0, z: -0.9, wallHeading: 0, leftMeters: 0.55, rightMeters: 1.65))
        XCTAssertEqual(sideCue?.kind, .status)
        XCTAssertTrue(sideCue?.text.hasPrefix("向右靠") == true && sideCue?.text.contains("左墙近") == true, "Got: \(sideCue?.text ?? "nil")")

        // 9. Cross-block TargetSignReadout corroboration: real garbled campus OCR `Block` + `←B&` for SB230 MUST accept VLM left arrow!
        var blockCorrobNav = OfflineRouteCoordinator(target: .room("SB230"))
        let bc0 = pose(140, time: 1.0, yaw: 0)
        _ = blockCorrobNav.ingestPose(bc0)
        let vlmBlockLeft = OfflineTargetSignFact(signIcon: .directionalBoard, status: .directionalClue, targetArrow: .left, region: .center)
        let blockCorrobCue = blockCorrobNav.ingestTargetSign(vlmBlockLeft, ocrLines: [SignLine("Block", confidence: 0.50), SignLine("←B&", confidence: 0.30)], at: bc0, currentPose: bc0)
        XCTAssertEqual(blockCorrobCue?.kind, .routeClue, "Garbled real sign 'Block / ←B&' must corroborate SB230 block B!")
        XCTAssertEqual(blockCorrobNav.pendingTurn?.direction, .left)
    }

    func testV9BlindFirstStraightConfirmTurnedAwayReturnCornerRescueArrivalHoldAndRelaxedShorthandSigns() {
        var allSpoken: [String] = []
        func record(_ cue: OfflineCue?) -> OfflineCue? {
            if let cue { allSpoken.append(cue.text) }
            return cue
        }

        // 1. Walking drift left (-12°) -> steers right -> turning back within ±4.8° emits live "正了，保持直走！"
        var walkNav = OfflineRouteCoordinator(target: .room("D254"))
        let p0 = feedClearNear(&walkNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        XCTAssertEqual(record(walkNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: p0, currentPose: p0))?.kind, .advanceStep)
        _ = walkNav.ingestPose(pose(10, time: p0.time + 0.5, yaw: -12, x: -0.15, z: -0.8))
        let veerCue = record(walkNav.ingestPose(pose(11, time: p0.time + 0.9, yaw: -12, x: -0.25, z: -1.3)))
        XCTAssertTrue(veerCue?.text.hasPrefix("向右") == true, "Got: \(veerCue?.text ?? "nil")")
        // User turns back to -2° and holds for 0.25s -> instant "正了，直走！" with arrival haptic!
        XCTAssertNil(walkNav.ingestPose(pose(12, time: p0.time + 1.4, yaw: -2, x: -0.20, z: -1.8)))
        let straightConfirm = record(walkNav.ingestPose(pose(13, time: p0.time + 1.7, yaw: -1, x: -0.18, z: -2.1)))
        XCTAssertEqual(straightConfirm?.text, "正了，直走！")
        XCTAssertEqual(straightConfirm?.haptic, "arrival")
        XCTAssertNotNil(walkNav.activeStepPermit, "Straight confirmation must keep continuous corridor walk active!")

        // 2. Sharp drift (>28°, `step.turnedAway`) starts a REAL guided return `pendingTurn` with live "到位，停！"
        let sharpRight = pose(14, time: p0.time + 2.3, yaw: 34, x: 0.0, z: -2.4)
        let awayCue = record(walkNav.ingestPose(sharpRight))
        XCTAssertEqual(awayCue?.kind, .turn)
        XCTAssertTrue(awayCue?.text.hasPrefix("向左转回") == true && awayCue?.text.contains("到位叫停") == true, "Got: \(awayCue?.text ?? "nil")")
        XCTAssertEqual(walkNav.pendingTurn?.direction, .left)
        let returnedPose = pose(15, time: p0.time + 3.0, yaw: 4, x: 0.0, z: -2.4)
        let reachedReturn = record(walkNav.ingestPose(returnedPose))
        XCTAssertEqual(reachedReturn?.text, "到位，停！")

        // 3. Post-Turn Corner Completion Rescue: stopping slightly short (-66° < 82°) after a ← sign facing a corner wall
        // nudges LEFT into the corridor mouth instead of sweeping clockwise right back the wrong way!
        var cornerNav = OfflineRouteCoordinator(target: .facility(.mensRestroom))
        let c0 = pose(20, time: 1.0, yaw: 0)
        _ = cornerNav.ingestPose(c0)
        let signLeft = OfflineTargetSignFact(signIcon: .restroomMen, status: .directionalClue, targetArrow: .left, region: .center)
        _ = record(cornerNav.ingestTargetSign(signLeft, ocrLines: [], at: c0, currentPose: c0))
        XCTAssertEqual(cornerNav.pendingTurn?.direction, .left)
        let cStop = pose(21, time: 2.0, yaw: -66)
        XCTAssertEqual(record(cornerNav.ingestPose(cStop))?.text, "到位，停！")
        let cSettled = pose(22, time: 3.2, yaw: -66)
        _ = cornerNav.ingestPose(cSettled)
        XCTAssertNil(cornerNav.pendingTurn)
        let cornerWall = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .none, corridorLayout: .deadEndOrWall)
        let rescueCue = record(cornerNav.ingestScene(cornerWall, at: cSettled, currentPose: cSettled))
        XCTAssertEqual(rescueCue?.kind, .turn)
        XCTAssertEqual(cornerNav.pendingTurn?.direction, .left, "Short corner stop must nudge further LEFT, never sweep clockwise right!")
        XCTAssertFalse(cornerNav.isSweeping)

        // 4. T-Junction `entryHeading` scan order: arriving at 0° checks Right (+90°), then Left (-90° = 180° from +90°), NEVER +180° back!
        var tracker = StationClueTracker()
        let fEntry = pose(30, time: 1.0, yaw: 0)
        tracker.recordObservation(OfflineSceneFact(environment: .corridorOrLobby, corridorLayout: .forkOrJunction), at: fEntry, hadReadableRouteClue: false)
        let firstScan = tracker.nextUnscannedDirection(from: 0)
        XCTAssertEqual(firstScan?.angle ?? 0, 90, accuracy: 1)
        let fRight = pose(31, time: 3.0, yaw: 90)
        tracker.recordObservation(OfflineSceneFact(environment: .corridorOrLobby, corridorLayout: .deadEndOrWall), at: fRight, hadReadableRouteClue: false)
        let secondScan = tracker.nextUnscannedDirection(from: 90)
        XCTAssertEqual(abs(secondScan?.angle ?? 0), 180, accuracy: 1, "After checking +90° East, must check -90° West (180° turn), NEVER +180° South!")

        // 5. Arrival Hold (`arrivalHoldPose`): once arrived at 男洗手间, subsequent open-corridor scenes within 2.5m NEVER walk past it!
        var holdNav = OfflineRouteCoordinator(target: .facility(.mensRestroom))
        let h0 = feedClearNear(&holdNav, startFrame: 40, yaw: 0, x: 0, z: 0)
        let menHere = OfflineTargetSignFact(signIcon: .restroomMen, status: .entranceHere, targetArrow: nil, region: .center)
        let arriveCue = record(holdNav.ingestTargetSign(menHere, ocrLines: [], at: h0, currentPose: h0))
        XCTAssertEqual(arriveCue?.kind, .verifyArrival)
        XCTAssertNotNil(holdNav.arrivalHoldPose)
        let hLater = feedClearNear(&holdNav, startFrame: 50, yaw: 15, x: 0.3, z: -0.4)
        let postArriveScene = holdNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: hLater, currentPose: hLater)
        XCTAssertNil(postArriveScene, "Arrival hold must prevent resuming forward walking right after arriving!")
        XCTAssertNil(holdNav.activeStepPermit)

        // 6. `offlineRelaxed: true` captures 0.50 Vision OCR signs AND campus shorthand `D254` <-> `SD254` / `SD250-SD265` / `SD263->SD261`!
        let d254 = Destination.room("D254")
        let range050 = [SignLine("SD250 - SD265 →", confidence: 0.50, bounds: CGRect(x: 0.2, y: 0.5, width: 0.5, height: 0.08))]
        let parsedRange = WayfindingParser.read(FrameResult(lines: range050, reading: SignParser.analyze(range050, for: d254)), for: d254, offlineRelaxed: true)
        XCTAssertEqual(parsedRange.target, .listed(RouteSite(arrow: .right)))
        XCTAssertEqual(parsedRange.rangeEvidence, "SD250–SD265")

        let nearby050 = [SignLine("SD263", confidence: 0.50, bounds: CGRect(x: 0.4, y: 0.5, width: 0.2, height: 0.08))]
        let parsedNearby = WayfindingParser.read(FrameResult(lines: nearby050, reading: SignParser.analyze(nearby050, for: d254)), for: d254, offlineRelaxed: true)
        XCTAssertEqual(parsedNearby.nearbyRoom, "SD263")

        var trail = RoomTrail()
        XCTAssertEqual(trail.record("SD263", at: pose(60, time: 1.0, z: 0), for: d254), .firstReference(code: "SD263"))
        XCTAssertEqual(trail.record("SD261", at: pose(61, time: 3.0, z: -2.0), for: d254), .approaching(previous: "SD263", current: "SD261"))

        let plateShorthand = [SignLine("SD254", confidence: 0.90, bounds: CGRect(x: 0.4, y: 0.5, width: 0.2, height: 0.08))]
        let parsedPlate = WayfindingParser.read(FrameResult(lines: plateShorthand, reading: SignParser.analyze(plateShorthand, for: d254)), for: d254, offlineRelaxed: true)
        XCTAssertEqual(parsedPlate.target, .plate)

        // 7. Off-center blurry TargetSignReadout (`status=.tooBlurry, region=left`) rescues with micro-turn,
        // and stale `.unreadableSign` goal clears immediately when sign disappears!
        var rescueSignNav = OfflineRouteCoordinator(target: .facility(.mensRestroom))
        let r0 = feedClearNear(&rescueSignNav, startFrame: 70, yaw: 0)
        let blurryLeft = OfflineTargetSignFact(signIcon: .unreadable, status: .tooBlurry, targetArrow: nil, region: .left)
        let partialCue = record(rescueSignNav.ingestTargetSign(blurryLeft, ocrLines: [], at: r0, currentPose: r0))
        XCTAssertEqual(partialCue?.kind, .turn)
        XCTAssertEqual(rescueSignNav.pendingTurn?.direction, .left)

        var staleSignNav = OfflineRouteCoordinator(target: .room("D254"))
        let st0 = feedClearNear(&staleSignNav, startFrame: 80, yaw: 0)
        _ = record(staleSignNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight, signKind: .distantUnreadableSign, signRegion: .center, signReadable: .tooFarOrAngled), at: st0, currentPose: st0))
        XCTAssertEqual(staleSignNav.activeGoal?.kind, .unreadableSign)
        // Complete single cautious step, then next scene has NO sign -> must NOT say "再读标牌"!
        for (i, z) in [-0.15, -0.32, -0.32, -0.32, -0.32].enumerated() {
            _ = staleSignNav.ingestPose(pose(85 + i, time: st0.time + 0.3 + Double(i) * 0.25, yaw: 0, z: z))
        }
        let st1 = feedClearNear(&staleSignNav, startFrame: 95, yaw: 0, z: -0.32)
        let afterGone = record(staleSignNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: st1, currentPose: st1))
        XCTAssertFalse(afterGone?.text.contains("再读标牌") == true)
        XCTAssertEqual(staleSignNav.activeStepPermit?.pace, .continuousCorridor)

        // 8. Blind-First Copy Guarantee: ZERO sighted prompts!
        for text in allSpoken {
            for forbidden in ["请核对", "请观察", "请查看", "看看"] {
                XCTAssertFalse(text.contains(forbidden), "Sighted phrase '\(forbidden)' forbidden in blind cue: \(text)")
            }
        }
    }

    func testV10RealWalkDeductiveReasoningUnprefixed308OppositeGenderRestroomOverheadBannerAndExclusion() {
        // 1. Walk-3 Exact Replay: User enters pure number "308" (no "FB" prefix!) while standing outside "Office · 办公室 · FB319"!
        let target308 = Destination.room("308")
        var nav308 = OfflineRouteCoordinator(target: target308)
        let pStart = pose(1, time: 1.0, yaw: 0, x: 0, z: 0)
        _ = nav308.ingestPose(pStart)

        let fb319Lines = [
            SignLine("Office", confidence: 0.90, bounds: CGRect(x: 0.35, y: 0.56, width: 0.25, height: 0.05)),
            SignLine("办公室", confidence: 0.90, bounds: CGRect(x: 0.35, y: 0.50, width: 0.25, height: 0.05)),
            SignLine("FB319", confidence: 1.00, bounds: CGRect(x: 0.35, y: 0.62, width: 0.25, height: 0.06))
        ]
        let parsedFB319 = WayfindingParser.read(FrameResult(lines: fb319Lines, reading: SignParser.analyze(fb319Lines, for: target308)), for: target308, offlineRelaxed: true)
        XCTAssertEqual(parsedFB319.nearbyRoom, "FB319", "Unprefixed '308' must capture multi-line door plaque 'FB319'!")

        let firstCue = nav308.ingestSigns(parsedFB319, ocrLines: fb319Lines, at: pStart, currentPose: pStart, entrance: nil)
        XCTAssertEqual(nav308.inferredBuildingPrefix, "FB")
        XCTAssertEqual(nav308.effectiveTargetRoomCode, "FB308")
        XCTAssertTrue(firstCue?.text.contains("FB319") == true && firstCue?.text.contains("11") == true, "Got: \(firstCue?.text ?? "nil")")

        // 0.05s later FastSceneScan reports facing closed door / deadEndOrWall -> MUST turn onto corridor, NEVER spin into honestStop!
        let pDoor = pose(2, time: 1.05, yaw: 0, x: 0, z: 0)
        let doorSceneCue = nav308.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .left, passableAisle: .none, corridorLayout: .deadEndOrWall, signKind: .doorPlaque, signRegion: .center, signReadable: .readable, signIcon: .roomPlaque), at: pStart, currentPose: pDoor)
        XCTAssertEqual(doorSceneCue?.kind, .turn)
        XCTAssertEqual(nav308.pendingTurn?.direction, .left)
        XCTAssertFalse(nav308.isSweeping)
        XCTAssertFalse(nav308.honestStopped)

        // User turns left -42° onto open straight corridor -> Visual Corridor Lock-On finalizes turn & starts walking!
        let pCorridor = feedClearNear(&nav308, startFrame: 10, yaw: -42, x: 0, z: 0)
        _ = nav308.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: pCorridor, currentPose: pCorridor)
        XCTAssertNil(nav308.pendingTurn)
        let pWalk = feedClearNear(&nav308, startFrame: 15, yaw: -42, x: 0, z: 0)
        if nav308.activeStepPermit == nil {
            _ = nav308.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: pWalk, currentPose: pWalk)
        }
        XCTAssertEqual(nav308.activeStepPermit?.pace, .continuousCorridor)

        // 2. Closely spaced doors (0.52m apart, < old 0.70m bug!) & Walk-3 "现代语言中心资料室 · FB346" -> IMMEDIATE 180° turnaround!
        let pFB346 = pose(30, time: 6.5, yaw: -42, x: 0.35, z: -0.40) // 0.53m from origin!
        _ = nav308.ingestPose(pFB346)
        let fb346Lines = [
            SignLine("FB346", confidence: 1.00, bounds: CGRect(x: 0.2, y: 0.65, width: 0.25, height: 0.07)),
            SignLine("现代语言中心资料室", confidence: 0.85, bounds: CGRect(x: 0.2, y: 0.55, width: 0.45, height: 0.06))
        ]
        let parsedFB346 = WayfindingParser.read(FrameResult(lines: fb346Lines, reading: SignParser.analyze(fb346Lines, for: target308)), for: target308, offlineRelaxed: true)
        XCTAssertEqual(parsedFB346.nearbyRoom, "FB346")
        let uTurnCue = nav308.ingestSigns(parsedFB346, ocrLines: fb346Lines, at: pFB346, currentPose: pFB346, entrance: nil)
        XCTAssertEqual(nav308.pendingTurn?.direction, .around, "FB319 -> FB346 must immediately start 180° turnaround toward 308!")
        XCTAssertTrue(uTurnCue?.text.contains("FB346") == true && uTurnCue?.text.contains("掉头") == true)

        // And arriving at "FB308" matches target "308" as `.plate`!
        let fb308Lines = [SignLine("FB308", confidence: 0.92, bounds: CGRect(x: 0.4, y: 0.5, width: 0.2, height: 0.08))]
        let parsedFB308 = WayfindingParser.read(FrameResult(lines: fb308Lines, reading: SignParser.analyze(fb308Lines, for: target308)), for: target308, offlineRelaxed: true)
        XCTAssertEqual(parsedFB308.target, .plate)

        // 3. Deductive Opposite-Range Exclusion via VLM Visual Arrow (`FB320 - FB350` + VLM `.right` -> turn LEFT for `308`!):
        var rangeNav = OfflineRouteCoordinator(target: target308)
        let rPose = pose(40, time: 1.0, yaw: 0)
        _ = rangeNav.ingestPose(rPose)
        let exclOCR = [SignLine("FB320 - FB350", confidence: 0.50, bounds: CGRect(x: 0.3, y: 0.8, width: 0.4, height: 0.07))]
        let exclVLM = OfflineTargetSignFact(signIcon: .directionalBoard, status: .notOnSign, targetArrow: .right, region: .center)
        let exclCue = rangeNav.ingestTargetSign(exclVLM, ocrLines: exclOCR, at: rPose, currentPose: rPose)
        XCTAssertEqual(rangeNav.pendingTurn?.direction, .left, "FB320-FB350 pointing right means 308 (<320) is to the LEFT!")
        XCTAssertTrue(exclCue?.text.contains("相反一侧") == true)

        // 4. Adjacent Opposite-Gender Restroom Deduction (`Female` at 0.50 confidence when seeking `男洗手间`):
        let menTarget = Destination.facility(.mensRestroom)
        var menNav = OfflineRouteCoordinator(target: menTarget)
        let mPose = pose(50, time: 1.0, yaw: 0)
        _ = menNav.ingestPose(mPose)
        let female050 = [SignLine("Female", confidence: 0.50, bounds: CGRect(x: 0.4, y: 0.5, width: 0.2, height: 0.07))]
        let parsedFemale = WayfindingParser.read(FrameResult(lines: female050, reading: SignParser.analyze(female050, for: menTarget)), for: menTarget, offlineRelaxed: true)
        XCTAssertEqual(parsedFemale.oppositeFacility, .womensRestroom)
        let adjCue = menNav.ingestSigns(parsedFemale, ocrLines: female050, at: mPose, currentPose: mPose, entrance: nil)
        XCTAssertTrue(adjCue?.text.contains("女洗手间") == true && adjCue?.text.contains("紧邻") == true, "Got: \(adjCue?.text ?? "nil")")

        // 5. No False Lateral Nag in Parallel Straight Lane + Turned-Away Momentum Grace:
        var laneNav = OfflineRouteCoordinator(target: .room("SD102"))
        let ln0 = feedClearNear(&laneNav, startFrame: 60, yaw: 0, x: 0, z: 0)
        _ = laneNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight), at: ln0, currentPose: ln0)
        let ln1 = pose(70, time: ln0.time + 3.0, yaw: 0, x: 0.45, z: -2.0)
        XCTAssertNil(laneNav.ingestPose(ln1), "Walking straight parallel at yaw=0° must NOT emit bogus lateral drift!")
        let ln2 = pose(71, time: ln0.time + 6.2, yaw: 0, x: 0.46, z: -4.0)
        XCTAssertNil(laneNav.ingestPose(ln2), "Walking straight in parallel lane x=0.46m must NOT nag repeatedly!")

        let sharpTurn = pose(72, time: ln0.time + 7.0, yaw: -30, x: 0.46, z: -4.2)
        XCTAssertEqual(laneNav.ingestPose(sharpTurn)?.kind, .turn)
        let momentumPose = pose(73, time: ln0.time + 7.2, yaw: -49, x: 0.46, z: -4.2)
        XCTAssertNil(laneNav.ingestPose(momentumPose), "0.2s rotational momentum right after turnedAway must NOT interrupt with 方向反了!")
    }

    func testV11ProactiveClueHuntingZeroArrivalSpasmPosterImmunityAndHomoglyphs() {
        // 1. OCR Homoglyph Recovery (`Mate` -> `Male`, `5B230` -> `SB230`, `50102` -> `SD102`):
        let menTarget = Destination.facility(.mensRestroom)
        let mateLines = [SignLine("Mate", confidence: 0.85, bounds: CGRect(x: 0.4, y: 0.5, width: 0.2, height: 0.08))]
        let parsedMate = WayfindingParser.read(FrameResult(lines: mateLines, reading: .unclear), for: menTarget, offlineRelaxed: true)
        XCTAssertEqual(parsedMate.target, .plate, "Standalone 'Mate' OCR homoglyph must resolve as Male restroom plate!")

        let sb230Target = Destination.room("SB230")
        let sbLines = [SignLine("5B230", confidence: 0.88, bounds: CGRect(x: 0.4, y: 0.5, width: 0.2, height: 0.08))]
        let parsed5B = WayfindingParser.read(FrameResult(lines: sbLines, reading: .unclear), for: sb230Target, offlineRelaxed: true)
        XCTAssertEqual(parsed5B.target, .plate, "'5B230' OCR homoglyph must resolve as SB230 plate!")

        let sd102Target = Destination.room("SD102")
        let sdLines = [SignLine("50102", confidence: 0.88, bounds: CGRect(x: 0.4, y: 0.5, width: 0.2, height: 0.08))]
        let parsed50 = WayfindingParser.read(FrameResult(lines: sdLines, reading: .unclear), for: sd102Target, offlineRelaxed: true)
        XCTAssertEqual(parsed50.target, .plate, "'50102' OCR homoglyph must resolve as SD102 plate when seeking SD102!")

        // 2. Departure 360° Proactive Clue Scan (`proactiveClueHunting: true`):
        // Facing an empty corridor at t=0s MUST trigger a 360° clue scan FIRST (not blind corridor marching),
        // generic corridors during the scan must NOT abort it, and completing ~285° without signs aligns back to the corridor!
        var huntNav = OfflineRouteCoordinator(target: sd102Target, proactiveClueHunting: true)
        let h0 = feedClearNear(&huntNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        let emptyCorridor = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)
        let depCue = huntNav.ingestScene(emptyCorridor, at: h0, currentPose: h0)
        XCTAssertTrue(huntNav.isSweeping, "Must start proactive 360° departure clue scan!")
        XCTAssertEqual(huntNav.activeSweep?.mode, .clueFirst)
        XCTAssertTrue(depCue?.text.contains("主动寻找四周的路牌") == true, "Got: \(depCue?.text ?? "nil")")

        // Rotating 90° and seeing another empty corridor must NOT cancel the clueFirst sweep early!
        let h90 = pose(5, time: h0.time + 2.5, yaw: 90, x: 0.35, z: 0.35)
        XCTAssertNil(huntNav.ingestPose(h90))
        XCTAssertNil(huntNav.ingestScene(emptyCorridor, at: h90, currentPose: h90))
        XCTAssertTrue(huntNav.isSweeping, "Generic straight corridor must NOT abort clueFirst sweep at 90°!")

        // Completing 300° clockwise without clues transitions cleanly back onto `fallbackCorridorHeading` (0°)!
        let h180 = pose(6, time: h0.time + 5.0, yaw: 180, x: 0.50, z: 0.10)
        _ = huntNav.ingestPose(h180)
        let h270 = pose(7, time: h0.time + 7.5, yaw: -90, x: 0.25, z: -0.10)
        _ = huntNav.ingestPose(h270)
        let h305 = pose(8, time: h0.time + 9.0, yaw: -55, x: 0.10, z: -0.05)
        let doneSweepCue = huntNav.ingestPose(h305)
        XCTAssertFalse(huntNav.isSweeping, "After >=285° clue-free scan, sweep must finish!")
        XCTAssertEqual(huntNav.pendingTurn?.direction, .right, "Should guide user from -55° back to fallback corridor at 0°!")
        XCTAssertTrue(doneSweepCue?.text.hasPrefix("向右转") == true && doneSweepCue?.text.contains("已扫完一圈") == true, "Got: \(doneSweepCue?.text ?? "nil")")

        // 3. Mid-Walk Proactive Clue Hunt (`>= 14m` & `>= 26s` without clues):
        var midNav = OfflineRouteCoordinator(target: menTarget, proactiveClueHunting: true)
        // Suppose user saw an initial floor sign at (0,0) and started walking straight down a clue-less corridor:
        let m0 = feedClearNear(&midNav, startFrame: 20, yaw: 0, x: 0, z: 0)
        _ = midNav.ingestSigns(WayfindingSigns(currentLevel: "2F"), ocrLines: [SignLine("LEVEL 2", confidence: 0.9)], at: m0, currentPose: m0, entrance: nil)
        let mWalkStart = feedClearNear(&midNav, startFrame: 25, yaw: 0, x: 0, z: -0.2)
        let startWalkCue = midNav.ingestScene(emptyCorridor, at: mWalkStart, currentPose: mWalkStart)
        XCTAssertEqual(startWalkCue?.kind, .advanceStep)
        XCTAssertEqual(midNav.activeStepPermit?.pace, .continuousCorridor)

        // After walking 15.5m & 30s without seeing any sign, rolling scene scan pauses walk & triggers proactive clue scan!
        let mFar = pose(40, time: mWalkStart.time + 30.0, yaw: 0, x: 0, z: -15.8)
        let midHuntCue = midNav.ingestScene(emptyCorridor, at: mFar, currentPose: mFar)
        XCTAssertNil(midNav.activeStepPermit, "Continuous walk must pause for mid-walk proactive clue scan!")
        XCTAssertEqual(midNav.activeSweep?.mode, .clueFirst)
        XCTAssertTrue(midHuntCue?.text.contains("已经往前走了一段") == true)

        // 4. Protected Target-Entrance Sweep (`sharedRestroomHere` must NOT be killed 2.5s later by `straightCorridor`!):
        var rrNav = OfflineRouteCoordinator(target: menTarget, proactiveClueHunting: true)
        let r0 = pose(50, time: 10.0, yaw: 0)
        _ = rrNav.ingestPose(r0)
        let sharedCue = rrNav.ingestTargetSign(OfflineTargetSignFact(signIcon: .restroomBoth, status: .sharedRestroomHere, region: .center), ocrLines: [], at: r0, currentPose: r0)
        XCTAssertTrue(sharedCue?.text.contains("男女洗手间公共入口") == true)
        XCTAssertEqual(rrNav.activeSweep?.mode, .targetEntranceOnly)
        let r2 = pose(52, time: 12.5, yaw: 20)
        _ = rrNav.ingestPose(r2)
        XCTAssertNil(rrNav.ingestScene(emptyCorridor, at: r2, currentPose: r2), "straightCorridor 2.5s later must NOT cancel restroom-door sweep!")
        XCTAssertTrue(rrNav.isSweeping)

        // 5. Poster Immunity (`status == .notOnSign, signIcon == .none`) & No Stale Sweep Yank-Back:
        var posterNav = OfflineRouteCoordinator(target: menTarget)
        let pp0 = pose(60, time: 20.0, yaw: 0)
        _ = posterNav.ingestPose(pp0)
        _ = posterNav.ingestTargetSign(OfflineTargetSignFact(signIcon: .none, status: .notOnSign, region: .center), ocrLines: [SignLine("西浦校友专属 小程序", confidence: 0.9)], at: pp0, currentPose: pp0)
        XCTAssertTrue(posterNav.alreadyCheckedIrrelevantSign(at: pp0), "Poster with signIcon=.none & status=.notOnSign must be marked irrelevant!")

        // Sign-guided right turn must NOT be yanked back by a swept directionalBoard frame!
        let signRightCue = posterNav.ingestTargetSign(OfflineTargetSignFact(signIcon: .restroomBoth, status: .directionalClue, targetArrow: .right, region: .center), ocrLines: [], at: pp0, currentPose: pp0)
        XCTAssertEqual(posterNav.pendingTurn?.direction, .right)
        XCTAssertNotNil(signRightCue)
        let turnedPose = pose(62, time: 22.0, yaw: 45)
        _ = posterNav.ingestPose(turnedPose)
        let staleBoard = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .none, corridorLayout: .unclear, signKind: .directionalSign, signRegion: .center, signReadable: .tooFarOrAngled, signIcon: .directionalBoard)
        XCTAssertNil(posterNav.ingestScene(staleBoard, at: pp0, currentPose: turnedPose), "Stale swept board must NOT yank back an active sign-guided turn!")
        XCTAssertEqual(posterNav.pendingTurn?.direction, .right)

        // 6. Zero-Spasm Two-Stage Arrival Confirmation on Non-LiDAR iPhone Air (`.unmeasured` / `.unseen`):
        var arrNav = OfflineRouteCoordinator(target: sd102Target, proactiveClueHunting: true)
        let a0 = pose(80, time: 50.0, yaw: 0)
        _ = arrNav.ingestPose(a0)
        let arrCue = arrNav.ingestSigns(WayfindingSigns(target: .plate), ocrLines: [SignLine("SD102", confidence: 0.92)], at: a0, currentPose: a0, entrance: .unmeasured(3))
        XCTAssertEqual(arrCue?.kind, .verifyArrival)
        XCTAssertNotNil(arrNav.arrivalHoldPose, "Non-LiDAR `.unmeasured` 2-frame plate must lock arrivalHoldPose immediately!")
        XCTAssertEqual(arrNav.pendingConfirmAction?.confirmsDestination, true)

        // Rapid subsequent `.mention`, `blurryHint`, and `4A` frames over the next 5s must produce ZERO spasm!
        let a1 = pose(81, time: 51.0, yaw: 2)
        XCTAssertNil(arrNav.ingestSigns(WayfindingSigns(target: .mention), ocrLines: [SignLine("SD102", confidence: 0.6)], at: a1, currentPose: a1, entrance: nil))
        XCTAssertNil(arrNav.ingestScene(staleBoard, at: a1, currentPose: a1))
        XCTAssertEqual(arrNav.pendingConfirmAction?.confirmsDestination, true, "Confirm Arrival button must stay locked ON without flickering!")

        // After >= 8s standing at the door, allow ONE calm secondary re-confirmation, then stay silent!
        let a9 = pose(85, time: 59.0, yaw: 1)
        let secondConfirm = arrNav.ingestSigns(WayfindingSigns(target: .plate), ocrLines: [SignLine("SD102", confidence: 0.94)], at: a9, currentPose: a9, entrance: .unseen)
        XCTAssertTrue(secondConfirm?.text.contains("完成导航") == true && secondConfirm?.text.contains("结束") == true && secondConfirm?.text.contains("蓝色") == false)
        let a18 = pose(86, time: 68.0, yaw: 1)
        XCTAssertNil(arrNav.ingestSigns(WayfindingSigns(target: .plate), ocrLines: [SignLine("SD102", confidence: 0.94)], at: a18, currentPose: a18, entrance: .unseen))
    }

    func testV12RealCameraFramesUltraSensitiveSignsLastMeterDoorEntryAndWorldRoutePlan() throws {
        struct LoggedOCR: Decodable {
            let text: String
            let confidence: Float
            let box: [Double]
        }
        struct LoggedFrame: Decodable {
            let elapsedSec: Double
            let ocr: [LoggedOCR]
        }
        struct LoggedWalk: Decodable {
            let frames: [LoggedWalkFrame]
        }
        struct LoggedWalkFrame: Decodable {
            let elapsedSec: Double
            let ocr: [LoggedOCR]
        }

        // Load real iPhone Air hardware OCR frames from `213540` & `213753` and apply V12 ROI coordinate deduplication:
        func loadCleanedSignLines(logFile: String, atElapsed targetSec: Double) throws -> [SignLine] {
            let root = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            let url = root.appendingPathComponent(logFile)
            guard FileManager.default.fileExists(atPath: url.path) else { return [] }
            let walk = try JSONDecoder().decode(LoggedWalk.self, from: Data(contentsOf: url))
            guard let frame = walk.frames.min(by: { abs($0.elapsedSec - targetSec) < abs($1.elapsedSec - targetSec) }) else {
                return []
            }
            // Keep full-frame true coordinates (filtering out pre-V12 unmapped ROI duplicates at y≈0.47..0.53 with inflated h>=0.04 when a true upper-band line exists)
            let rawLines: [SignLine] = frame.ocr.compactMap { o in
                guard o.box.count == 4 else { return nil }
                return SignLine(o.text, confidence: o.confidence, bounds: CGRect(x: o.box[0], y: o.box[1], width: o.box[2], height: o.box[3]))
            }
            var deduped: [SignLine] = []
            for item in rawLines.sorted(by: { $0.bounds.minY > $1.bounds.minY }) {
                let norm = SignParser.normalize(item.text)
                if deduped.contains(where: { SignParser.normalize($0.text) == norm && abs($0.bounds.midX - item.bounds.midX) <= 0.06 }) {
                    continue
                }
                deduped.append(item)
            }
            return deduped
        }

        // 1. Real iPhone Air Walk Logs Verification (`213540.json` & `213753.json`):
        let men = Destination.facility(.mensRestroom)
        let sd102 = Destination.room("SD102")

        let lines213540_85 = try loadCleanedSignLines(logFile: ".build-local/device-logs-v11/offline-walk-log-20261127-213540.json", atElapsed: 85.1)
        if !lines213540_85.isEmpty {
            let parsedRightMale = WayfindingParser.read(
                FrameResult(lines: lines213540_85, reading: SignParser.analyze(lines213540_85, for: men)),
                for: men,
                offlineRelaxed: true
            )
            XCTAssertEqual(parsedRightMale.target, .plate, "Right-wall Male blade sign in 213540 t=85.1s must resolve cleanly as .plate without ROI duplicate downgrade or waist-strip noise!")
            XCTAssertGreaterThan(parsedRightMale.targetBox?.center.0 ?? 0, 0.65, "Male blade sign in 213540 must localize on right wall (x > 0.65)!")
        }

        let lines213753_25 = try loadCleanedSignLines(logFile: ".build-local/device-logs-v11/offline-walk-log-20261127-213753.json", atElapsed: 25.2)
        if !lines213753_25.isEmpty {
            let parsedLeftMale = WayfindingParser.read(
                FrameResult(lines: lines213753_25, reading: SignParser.analyze(lines213753_25, for: men)),
                for: men,
                offlineRelaxed: true
            )
            XCTAssertEqual(parsedLeftMale.target, .plate, "Left-wall Male blade sign in 213753 t=25.2s (conf=0.50 + EXIT in background) must resolve cleanly as .plate!")
            XCTAssertLessThan(parsedLeftMale.targetBox?.center.0 ?? 1, 0.32, "Male blade sign in 213753 must localize on left wall (x < 0.32)!")
        }

        let lines213753_83 = try loadCleanedSignLines(logFile: ".build-local/device-logs-v11/offline-walk-log-20261127-213753.json", atElapsed: 83.2)
        if !lines213753_83.isEmpty {
            let parsedSD102 = WayfindingParser.read(
                FrameResult(lines: lines213753_83, reading: SignParser.analyze(lines213753_83, for: sd102)),
                for: sd102,
                offlineRelaxed: true
            )
            XCTAssertEqual(parsedSD102.target, .plate, "Projecting SD102 room blade sign in 213753 t=83.2s must resolve cleanly as .plate!")
        }

        // 2. Landmark-decoupled 2-frame voting + wallBlockLetter non-interference:
        var gate = RouteEvidenceGate(now: 0)
        let f1 = WayfindingSigns(wallBlockLetter: "D", targetBox: ImageBox(0.76, 0.25, 0.80, 0.27))
        var plate1 = f1; plate1.target = .plate
        let plate2 = WayfindingSigns(target: .plate, targetBox: ImageBox(0.74, 0.26, 0.78, 0.28))
        XCTAssertFalse(gate.accept(plate1, at: 1.0, landmarkID: nil))
        XCTAssertTrue(gate.accept(plate2, at: 1.45, landmarkID: nil), "2nd consecutive plate frame must confirm even when targetBox shifts & wallBlockLetter flickers!")
        XCTAssertTrue(gate.stillConfirmed(plate2, landmarkID: nil))

        // 3. Complete 4-Stage Blind Last-Meter Doorway & Entry Flow (`aligningToDoor -> walkingToDoor -> atDoorThreshold -> enteredDoorway`):
        var doorNav = OfflineRouteCoordinator(target: men, proactiveClueHunting: true)
        let pStart = feedClearNear(&doorNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        let openScene = OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .openWalkable, doorRegion: .center, passableAisle: .center, corridorLayout: .straight)
        _ = doorNav.ingestScene(openScene, at: pStart, currentPose: pStart)

        // Stage 1: Off-center Male blade sign on left wall (`x = 0.14..0.18, y = 0.26..0.272`, ~3.0m away) -> must NOT freeze in arrivalHoldPose!
        let offCenterPlate = WayfindingSigns(target: .plate, targetBox: ImageBox(0.14, 0.260, 0.175, 0.272))
        let stage1Cue = doorNav.ingestSigns(offCenterPlate, ocrLines: [SignLine("Male", confidence: 1.0)], at: pStart, currentPose: pStart, entrance: nil)
        XCTAssertEqual(doorNav.targetDoorApproach?.stage, .aligningToDoor, "Off-center side plaque at ~3m must enter .aligningToDoor, never premature arrival!")
        XCTAssertNil(doorNav.arrivalHoldPose)
        XCTAssertEqual(doorNav.pendingTurn?.direction, .left)
        XCTAssertTrue(stage1Cue?.text.contains("向左") == true && stage1Cue?.text.contains("正对") == true)

        // World-space ReasonedRoutePlan during Stage 1 must be `.targetDoorLocked` ending at 3D `anchorWorldPos`:
        let plan1 = doorNav.reasonedRoutePlan(at: pStart)
        XCTAssertEqual(plan1.kind, .targetDoorLocked)
        XCTAssertGreaterThanOrEqual(plan1.worldPath.count, 10)
        XCTAssertEqual(plan1.waypoints.first?.isDestination, true)

        // Stage 2: User turns left onto the doorway (`yaw = -30°`) and settles -> transitions to `.walkingToDoor`!
        let anchor = try XCTUnwrap(doorNav.targetDoorApproach?.anchorWorldPos)
        let doorYaw = (anchor - pStart.position).heading
        var stage2Cue: OfflineCue? = nil
        for stepIdx in 1...6 {
            let frac = Double(stepIdx) / 6.0
            let pTurn = pose(10 + stepIdx, time: pStart.time + Double(stepIdx) * 0.22, yaw: doorYaw * frac, x: 0, z: 0)
            if let c = doorNav.ingestPose(pTurn) { stage2Cue = c }
        }
        // Settle for 0.35s facing the doorway:
        for sIdx in 1...3 {
            let pSettle = pose(20 + sIdx, time: pStart.time + 1.5 + Double(sIdx) * 0.15, yaw: doorYaw, x: 0, z: 0)
            if let c = doorNav.ingestPose(pSettle) { stage2Cue = c }
        }
        XCTAssertEqual(doorNav.targetDoorApproach?.stage, .walkingToDoor, "Once aligned with doorway >1.2m away, must transition to .walkingToDoor!")
        XCTAssertTrue(stage2Cue?.text.contains("正对「男洗手间」门口") == true)

        // Stage 3: User walks along approach vector to 1.05m from `anchor` -> transitions to `.atDoorThreshold` with open-door entry guidance!
        let dirUnit = V3(anchor.x - pStart.position.x, 0, anchor.z - pStart.position.z).unit
        let totalDist = pStart.position.groundDistance(anchor)
        let nearThresholdPos = V3(anchor.x - dirUnit.x * 1.02, 1.35, anchor.z - dirUnit.z * 1.02)
        let halfwayPos = V3(anchor.x - dirUnit.x * 1.50, 1.35, anchor.z - dirUnit.z * 1.50)
        if totalDist > 1.75 {
            let pHalf = pose(30, time: pStart.time + 3.5, yaw: doorYaw, x: halfwayPos.x, z: halfwayPos.z)
            let halfCue = doorNav.ingestPose(pHalf)
            XCTAssertTrue(halfCue?.text.contains("还有一小步") == true)
        }
        let pThreshold = pose(35, time: pStart.time + 5.0, yaw: doorYaw, x: nearThresholdPos.x, z: nearThresholdPos.z)
        let stage3Cue = doorNav.ingestPose(pThreshold)
        XCTAssertEqual(doorNav.targetDoorApproach?.stage, .atDoorThreshold)
        XCTAssertEqual(stage3Cue?.kind, .verifyArrival)
        XCTAssertTrue(stage3Cue?.text.contains("敞开") == true && stage3Cue?.text.contains("进门") == true, "Threshold prompt must state door status and guide stepping through!")
        XCTAssertNotNil(doorNav.arrivalHoldPose)
        XCTAssertEqual(doorNav.pendingConfirmAction?.confirmsDestination, true)

        // Stage 4: User steps 0.65m past `anchor` through the open doorway -> transitions to `.enteredDoorway`!
        let insidePos = V3(anchor.x + dirUnit.x * 0.68, 1.35, anchor.z + dirUnit.z * 0.68)
        let pInside = pose(40, time: pStart.time + 7.0, yaw: doorYaw, x: insidePos.x, z: insidePos.z)
        let stage4Cue = doorNav.ingestPose(pInside)
        XCTAssertEqual(doorNav.targetDoorApproach?.stage, .enteredDoorway)
        XCTAssertEqual(stage4Cue?.kind, .verifyArrival)
        XCTAssertTrue(stage4Cue?.text.contains("已顺利迈入") == true)

        // 4. Off-center `.mention` bearing alignment & `wallBlockLetter` zone deduction + Sweep Honest Empty RoutePlan:
        var zoneNav = OfflineRouteCoordinator(target: Destination.room("SB230"), proactiveClueHunting: true)
        let z0 = pose(50, time: 1.0, yaw: 0)
        _ = zoneNav.ingestPose(z0)
        // Before any corridor or clue is confirmed, `ReasonedRoutePlan` must NEVER draw a fake forward road:
        XCTAssertTrue(zoneNav.reasonedRoutePlan(at: z0).worldPath.isEmpty)
        let blockCue = zoneNav.ingestSigns(WayfindingSigns(wallBlockLetter: "D"), ocrLines: [SignLine("D", confidence: 0.9, bounds: CGRect(x: 0.4, y: 0.5, width: 0.1, height: 0.1))], at: z0, currentPose: z0, entrance: nil)
        XCTAssertTrue(blockCue?.text.contains("D 区") == true && blockCue?.text.contains("B 区") == true)

        let offMention = WayfindingSigns(target: .mention, targetBox: ImageBox(0.84, 0.30, 0.90, 0.33))
        let zLater = pose(55, time: 12.0, yaw: 0)
        _ = zoneNav.ingestPose(zLater)
        let mentionTurnCue = zoneNav.ingestSigns(offMention, ocrLines: [SignLine("SB230", confidence: 0.50)], at: zLater, currentPose: zLater, entrance: nil)
        XCTAssertEqual(zoneNav.pendingTurn?.direction, .right, "Off-center .mention on right wall must turn right toward plaque instead of walking past it!")
        XCTAssertTrue(mentionTurnCue?.text.contains("右前方") == true)
    }

    func testV13SweepWalkNoConflictStrictDoorEntryIconNoSpamAndTeslaFSDRibbon() throws {
        let men = Destination.facility(.mensRestroom)
        let emptyCorridor = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)

        // 1. Mid-walk proactive sweep starts with immediate "请先停步！", survives 1.8m braking steps in first 5.5s,
        //    and `4A` visible sign during sweep NEVER conflicts by issuing `advanceStep`!
        var sweepNav = OfflineRouteCoordinator(target: men, proactiveClueHunting: true)
        let m0 = feedClearNear(&sweepNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        _ = sweepNav.ingestSigns(WayfindingSigns(currentLevel: "2F"), ocrLines: [SignLine("LEVEL 2", confidence: 0.9)], at: m0, currentPose: m0, entrance: nil)
        let mWalkStart = feedClearNear(&sweepNav, startFrame: 6, yaw: 0, x: 0, z: -0.2)
        XCTAssertEqual(sweepNav.ingestScene(emptyCorridor, at: mWalkStart, currentPose: mWalkStart)?.kind, .advanceStep)

        let mFar = pose(20, time: mWalkStart.time + 30.0, yaw: 0, x: 0, z: -15.8)
        let midHuntCue = sweepNav.ingestScene(emptyCorridor, at: mFar, currentPose: mFar)
        XCTAssertTrue(midHuntCue?.text.hasPrefix("请先停步！") == true, "Mid-walk sweep must lead with immediate stop instruction! Got: \(midHuntCue?.text ?? "nil")")
        XCTAssertTrue(sweepNav.isSweeping)

        // Simulate 2 braking steps (1.8m forward over 2.5s while TTS is speaking) -> activeSweep MUST survive!
        let mBrake1 = pose(21, time: mFar.time + 1.2, yaw: 3, x: 0, z: -16.8)
        let mBrake2 = pose(22, time: mFar.time + 2.5, yaw: 12, x: 0, z: -17.6)
        XCTAssertNil(sweepNav.ingestPose(mBrake1))
        XCTAssertNil(sweepNav.ingestPose(mBrake2))
        XCTAssertTrue(sweepNav.isSweeping, "Braking steps during first 5.5s of sweep must NOT cancel activeSweep and conflict with corridor walk!")

        // Seeing a directional board during activeSweep MUST NOT issue `advanceStep`!
        let boardWhileSweeping = OfflineSceneFact(
            environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight,
            signKind: .directionalSign, signRegion: .center, signReadable: .tooFarOrAngled, signIcon: .directionalBoard
        )
        let boardCue = sweepNav.ingestScene(boardWhileSweeping, at: mBrake2, currentPose: mBrake2)
        XCTAssertEqual(boardCue?.kind, .inspect, "4A during active sweep must stop & inspect, NEVER issue advanceStep!")
        XCTAssertNil(sweepNav.activeStepPermit)

        // 2. Distant VLM `.entranceHere` with `signBox` (~3.5m away) MUST NOT snap anchor to 0.89m,
        //    and closed door / short crossing MUST NEVER prematurely announce "您已顺利迈入门口"!
        var doorNav = OfflineRouteCoordinator(target: men, proactiveClueHunting: true)
        let d0 = feedClearNear(&doorNav, startFrame: 30, yaw: 0, x: 0, z: 0)
        _ = doorNav.ingestScene(
            OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .center, passableAisle: .center, corridorLayout: .straight),
            at: d0, currentPose: d0
        )
        let distantBladeBox = ImageBox(0.46, 0.25, 0.50, 0.262) // small distant plaque (~3.0m+)
        let vlmEntrance = OfflineTargetSignFact(signIcon: .restroomMen, status: .entranceHere, targetArrow: nil, region: .center, signBox: distantBladeBox)
        let approachCue = doorNav.ingestTargetSign(vlmEntrance, ocrLines: [], at: d0, currentPose: d0)
        XCTAssertEqual(doorNav.targetDoorApproach?.stage, .walkingToDoor, "Distant VLM entranceHere with signBox must walk to door, NOT snap to 0.92m threshold!")
        let lockedDist = d0.position.groundDistance(try XCTUnwrap(doorNav.targetDoorApproach?.anchorWorldPos))
        XCTAssertGreaterThan(lockedDist, 2.0, "Anchor must stay >= 2.0m away, got \(lockedDist)m")
        XCTAssertNotEqual(approachCue?.kind, .verifyArrival)

        // Another VLM readout without a close-up box while walkingToDoor must NOT snap anchor down to 0.89m!
        let dWalk1 = pose(40, time: d0.time + 1.0, yaw: 0, x: 0, z: -0.4)
        _ = doorNav.ingestPose(dWalk1)
        _ = doorNav.ingestTargetSign(
            OfflineTargetSignFact(signIcon: .restroomMen, status: .entranceHere, targetArrow: nil, region: .center, signBox: ImageBox(0.45, 0.25, 0.51, 0.266)),
            ocrLines: [], at: dWalk1, currentPose: dWalk1
        )
        XCTAssertEqual(doorNav.targetDoorApproach?.stage, .walkingToDoor)

        // Reach closed-door threshold -> walking 1.4m past while door is STILL closedDoor MUST NOT claim "您已顺利迈入门口"!
        let anchor = try XCTUnwrap(doorNav.targetDoorApproach?.anchorWorldPos)
        let pAtClosed = pose(45, time: d0.time + 4.0, yaw: 0, x: anchor.x, z: anchor.z + 0.95)
        let threshCue = doorNav.ingestPose(pAtClosed)
        XCTAssertEqual(doorNav.targetDoorApproach?.stage, .atDoorThreshold)
        XCTAssertEqual(threshCue?.kind, .verifyArrival)
        let pPastClosed = pose(46, time: d0.time + 7.5, yaw: 0, x: anchor.x, z: anchor.z - 0.80)
        XCTAssertNil(doorNav.ingestPose(pPastClosed), "Closed door must NEVER announce '您已顺利迈入门口' while still in corridor!")
        XCTAssertEqual(doorNav.targetDoorApproach?.stage, .atDoorThreshold)

        // Open door: crossing too early (0.8s after threshold or right after outside plaque) is rejected;
        // genuine step-through (>= 1.8s, >= 1.25m past thresholdPose) succeeds cleanly!
        var openDoorNav = OfflineRouteCoordinator(target: men)
        let o0 = pose(60, time: 10.0, yaw: 0, x: 0, z: 0)
        _ = openDoorNav.ingestPose(o0)
        _ = openDoorNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .openWalkable, doorRegion: .center, passableAisle: .center, corridorLayout: .straight), at: o0, currentPose: o0)
        _ = openDoorNav.ingestSigns(WayfindingSigns(target: .plate), ocrLines: [SignLine("Male", confidence: 0.95)], at: o0, currentPose: o0, entrance: .nearby(0))
        XCTAssertEqual(openDoorNav.targetDoorApproach?.stage, .atDoorThreshold)
        // Too soon (t = 10.9s < 1.8s) -> must NOT announce enteredDoorway yet!
        let oTooSoon = pose(61, time: 10.9, yaw: 0, x: 0, z: -1.6)
        XCTAssertNil(openDoorNav.ingestPose(oTooSoon))
        XCTAssertEqual(openDoorNav.targetDoorApproach?.stage, .atDoorThreshold)
        // After >= 1.8s and >= 1.25m forward from threshold -> announces enteredDoorway!
        let oEntered = pose(62, time: 12.2, yaw: 0, x: 0, z: -1.6)
        let enteredCue = openDoorNav.ingestPose(oEntered)
        XCTAssertEqual(openDoorNav.targetDoorApproach?.stage, .enteredDoorway)
        XCTAssertTrue(enteredCue?.text.contains("已顺利迈入") == true)

        // 3. Zero partial-sign "半块指示牌" micro-turn spam & zero repeated irrelevant directory board spam!
        var iconNav = OfflineRouteCoordinator(target: men)
        let i0 = pose(70, time: 20.0, yaw: 0, x: 0, z: 0)
        _ = iconNav.ingestPose(i0)
        let partialNotOnSign = OfflineTargetSignFact(signIcon: .none, status: .notOnSign, targetArrow: .left, region: .left)
        let partialCue = iconNav.ingestTargetSign(partialNotOnSign, ocrLines: [], at: i0, currentPose: i0)
        XCTAssertNil(partialCue, "notOnSign with edge arrow must NEVER trigger '半块指示牌' micro-turn loop!")
        XCTAssertNil(iconNav.pendingTurn)

        let dir1 = iconNav.ingestSigns(WayfindingSigns(overviewLevel: "2F", signboard: true), ocrLines: [], at: i0, currentPose: i0, entrance: nil)
        XCTAssertNotNil(dir1)
        let i1 = pose(71, time: 25.0, yaw: 4, x: 0.2, z: -0.3)
        _ = iconNav.ingestPose(i1)
        let dir2 = iconNav.ingestSigns(WayfindingSigns(overviewLevel: "2F", signboard: true), ocrLines: [], at: i1, currentPose: i1, entrance: nil)
        XCTAssertNil(dir2, "Same irrelevant floor directory board must NOT spam '这一块没有列出' repeatedly!")

        // 4. Tesla FSD V15 floor-laid 3D trajectory density & corridor reach (0.72m..9.5m, 37 vertices on floorY):
        var fsdNav = OfflineRouteCoordinator(target: men)
        let f0 = feedClearNear(&fsdNav, startFrame: 80, yaw: 0, x: 0, z: 0)
        _ = fsdNav.ingestScene(emptyCorridor, at: f0, currentPose: f0)
        let fsdPlan = fsdNav.reasonedRoutePlan(at: f0)
        XCTAssertEqual(fsdPlan.kind, .corridorExploration)
        XCTAssertGreaterThanOrEqual(fsdPlan.worldPath.count, 36, "Tesla FSD V15 floor ribbon must sample >= 36 dense floor vertices")
        let firstDist = f0.position.groundDistance(try XCTUnwrap(fsdPlan.worldPath.first))
        let lastDist = f0.position.groundDistance(try XCTUnwrap(fsdPlan.worldPath.last))
        XCTAssertLessThan(firstDist, 0.85)
        XCTAssertGreaterThan(lastDist, 7.5, "Corridor ribbon must reach deep down the floor tiles (~9.5m)")
        XCTAssertTrue(fsdPlan.worldPath.allSatisfy { abs($0.y - fsdPlan.floorY) < 1e-6 }, "All FSD floor ribbon points must lie strictly on floorY")
    }

    func testV14OverheadSignNotDoorwayCircularChevronArrowDisableAliasConciseSpeechAndNoChatter() throws {
        // 1. Overhead corridor banner (`[↑] Meeting Room EB 415 | Classroom EB 409 | [🚹🚺] [♿]`, walk 114622)
        //    must NEVER trigger doorway arrival (`.atDoorThreshold`), even if a VLM returned `.entranceHere`!
        var accNav = OfflineRouteCoordinator(target: .facility(.accessibleRestroom))
        let a0 = feedClearNear(&accNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        let overheadOCR: [SignLine] = [
            SignLine("Meeting Room", confidence: 0.50, bounds: CGRect(x: 0.32, y: 0.80, width: 0.14, height: 0.025)),
            SignLine("Classroom", confidence: 0.50, bounds: CGRect(x: 0.54, y: 0.80, width: 0.12, height: 0.025)),
            SignLine("会议室", confidence: 0.50, bounds: CGRect(x: 0.32, y: 0.78, width: 0.08, height: 0.02)),
            SignLine("EB 415", confidence: 0.50, bounds: CGRect(x: 0.32, y: 0.76, width: 0.07, height: 0.02)),
            SignLine("EB 409", confidence: 0.50, bounds: CGRect(x: 0.54, y: 0.76, width: 0.07, height: 0.02)),
        ]
        let bogusOverheadEntrance = OfflineTargetSignFact(
            signIcon: .restroomAccessible, status: .entranceHere, targetArrow: nil, region: .center, isWideFallbackCrop: true
        )
        let overheadCue = accNav.ingestTargetSign(bogusOverheadEntrance, ocrLines: overheadOCR, at: a0, currentPose: a0)
        XCTAssertEqual(overheadCue?.kind, .routeClue, "Overhead corridor sign must downgrade to directional clue, NEVER arrival!")
        XCTAssertNil(accNav.targetDoorApproach, "Overhead corridor sign must NEVER lock a doorway threshold!")
        XCTAssertNil(accNav.arrivalHoldPose)
        XCTAssertTrue(overheadCue?.text.contains("直走") == true || overheadCue?.text.contains("正前方") == true, "Got: \(overheadCue?.text ?? "nil")")

        // 2. Distant wide-fallback elevator sighting (`114554`, `box == nil`, `isWideFallbackCrop == true`)
        //    must walk to door (NEVER jump straight to `.atDoorThreshold`) and closed metal elevator doors
        //    must NEVER declare `.enteredDoorway` ("您已顺利迈入电梯门口") while closed!
        var liftNav = OfflineRouteCoordinator(target: .facility(.lift))
        let l0 = feedClearNear(&liftNav, startFrame: 10, yaw: 0, x: 0, z: 0)
        let wideElevator = OfflineTargetSignFact(
            signIcon: .elevator, status: .entranceHere, targetArrow: nil, region: .center, signBox: nil, isWideFallbackCrop: true
        )
        let liftApproach = liftNav.ingestTargetSign(wideElevator, ocrLines: [], at: l0, currentPose: l0)
        XCTAssertEqual(liftNav.targetDoorApproach?.stage, .walkingToDoor, "Wide fallback elevator sighting must approach, never declare arrival from 3.5m away!")
        XCTAssertNotEqual(liftApproach?.kind, .verifyArrival)
        let liftAnchor = try XCTUnwrap(liftNav.targetDoorApproach?.anchorWorldPos)
        let lAtDoor = pose(15, time: l0.time + 3.0, yaw: 0, x: liftAnchor.x, z: liftAnchor.z + 0.90)
        let liftThreshold = liftNav.ingestPose(lAtDoor)
        XCTAssertEqual(liftNav.targetDoorApproach?.stage, .atDoorThreshold)
        XCTAssertTrue(liftThreshold?.text.contains("呼梯键") == true, "Closed elevator threshold should mention call button: \(liftThreshold?.text ?? "nil")")
        // Walking 1.8m while elevator door is still closed/unknown MUST NOT falsely claim "已顺利迈入"!
        let lStillClosed = pose(16, time: l0.time + 6.5, yaw: 0, x: liftAnchor.x, z: liftAnchor.z - 0.90)
        XCTAssertNil(liftNav.ingestPose(lStillClosed), "Elevator must NEVER auto-claim enteredDoorway while doors are shut!")
        XCTAssertEqual(liftNav.targetDoorApproach?.stage, .atDoorThreshold)

        // 3. Multi-section circular chevron badge association on exact `114801/t_014.5s.jpg` `4F DIRECTORY` coordinates:
        //    `(^)` at (0.389, 0.681) heads `EB406-EB438` -> target 424 gets `.ahead`!
        //    `(<)` at (0.393, 0.548) heads `EB470 / EB475/EB476/EB480` -> target 475 gets `.left`!
        let dir4FLines: [SignLine] = [
            SignLine("4F", confidence: 1.0, bounds: CGRect(x: 0.38, y: 0.76, width: 0.08, height: 0.04)),
            SignLine("DIRECTORY", confidence: 1.0, bounds: CGRect(x: 0.48, y: 0.76, width: 0.22, height: 0.03)),
            SignLine("Staff Offices", confidence: 1.0, bounds: CGRect(x: 0.45, y: 0.68, width: 0.16, height: 0.02)),
            SignLine("EB406-EB438", confidence: 1.0, bounds: CGRect(x: 0.45, y: 0.655, width: 0.18, height: 0.02)),
            SignLine("Meeting Room EB415", confidence: 0.9, bounds: CGRect(x: 0.45, y: 0.615, width: 0.22, height: 0.02)),
            SignLine("Classrooms", confidence: 1.0, bounds: CGRect(x: 0.45, y: 0.545, width: 0.14, height: 0.02)),
            SignLine("EB470 / EB475/EB476/EB480", confidence: 1.0, bounds: CGRect(x: 0.45, y: 0.52, width: 0.28, height: 0.02)),
            SignLine("Computer Laboratory EB441", confidence: 0.9, bounds: CGRect(x: 0.45, y: 0.49, width: 0.25, height: 0.02))
        ]
        let badges: [(arrow: SignArrow, bounds: CGRect)] = [
            (.ahead, CGRect(x: 0.371, y: 0.667, width: 0.037, height: 0.029)),
            (.left, CGRect(x: 0.374, y: 0.534, width: 0.037, height: 0.028))
        ]
        let augmented = WayfindingParser.attachSectionBadgeArrows(dir4FLines, badges: badges)
        let parsed424 = WayfindingParser.read(FrameResult(lines: augmented, reading: SignParser.analyze(augmented, for: .room("424"))), for: .room("424"), offlineRelaxed: true)
        if case .listed(let site424) = parsed424.target {
            XCTAssertEqual(site424.arrow, .ahead, "424 inside EB406-EB438 under (^) badge must inherit .ahead!")
        } else {
            XCTFail("Expected .listed(.ahead) for 424, got \(String(describing: parsed424.target))")
        }
        let parsed475 = WayfindingParser.read(FrameResult(lines: augmented, reading: SignParser.analyze(augmented, for: .room("475"))), for: .room("475"), offlineRelaxed: true)
        if case .listed(let site475) = parsed475.target {
            XCTAssertEqual(site475.arrow, .left, "475 under (<) badge must inherit .left!")
        } else {
            XCTFail("Expected .listed(.left) for 475, got \(String(describing: parsed475.target))")
        }

        // 4. `"Disable"` / `"Disoble"` recognized as `.accessibleRestroom` `.plate` AND locked doorway never hijacked
        //    by noisy `region == .left` wide-fallback VLM frame (`115230` blank-wall bug)!
        let disableOCR = [SignLine("Disable", confidence: 1.0, bounds: CGRect(x: 0.47, y: 0.85, width: 0.10, height: 0.03))]
        let parsedDisable = WayfindingParser.read(
            FrameResult(lines: disableOCR, reading: SignParser.analyze(disableOCR, for: .facility(.accessibleRestroom))),
            for: .facility(.accessibleRestroom), offlineRelaxed: true
        )
        XCTAssertEqual(parsedDisable.target, .plate, "'Disable' plaque must match .accessibleRestroom as .plate!")
        XCTAssertNotNil(parsedDisable.targetBox)
        XCTAssertEqual(SignParser.repairOfflineOCRText("Disoble", for: .facility(.accessibleRestroom)), "Disable")

        var lockNav = OfflineRouteCoordinator(target: .facility(.accessibleRestroom))
        let k0 = feedClearNear(&lockNav, startFrame: 30, yaw: 0, x: 0, z: 0)
        _ = lockNav.ingestSigns(parsedDisable, ocrLines: disableOCR, at: k0, currentPose: k0, entrance: nil)
        XCTAssertEqual(lockNav.targetDoorApproach?.stage, .walkingToDoor)
        let noisyLeftFallback = OfflineTargetSignFact(
            signIcon: .restroomAccessible, status: .entranceHere, targetArrow: nil, region: .left, signBox: nil, isWideFallbackCrop: true
        )
        let hijackCue = lockNav.ingestTargetSign(noisyLeftFallback, ocrLines: [], at: k0, currentPose: k0)
        XCTAssertNil(hijackCue, "Noisy wide-fallback region=.left must NOT hijack an already-locked doorway into a blank-wall turn!")
        XCTAssertEqual(lockNav.targetDoorApproach?.stage, .walkingToDoor)
        XCTAssertNil(lockNav.pendingTurn)

        // 5. No duplicate `.listed` no-arrow spam & no `4A` `undecodedVisibleSign` loop on an already-read directory (`114801`)!
        var dirNav = OfflineRouteCoordinator(target: .room("424"))
        let d0 = feedClearNear(&dirNav, startFrame: 40, yaw: 0, x: 0, z: 0)
        let noArrowListed = WayfindingSigns(target: .listed(RouteSite(level: "4F", arrow: nil)), rangeEvidence: "EB406–EB438", overviewLevel: "4F", signboard: true)
        let listed1 = dirNav.ingestSigns(noArrowListed, ocrLines: dir4FLines, at: d0, currentPose: d0, entrance: nil)
        XCTAssertNotNil(listed1)
        XCTAssertLessThanOrEqual(listed1?.text.count ?? 999, 40, "Core clues must stay concise! Got: \(listed1?.text ?? "")")
        let d1 = pose(45, time: d0.time + 5.0, yaw: 3, x: 0.1, z: -0.2)
        _ = dirNav.ingestPose(d1)
        let listed2 = dirNav.ingestSigns(noArrowListed, ocrLines: dir4FLines, at: d1, currentPose: d1, entrance: nil)
        XCTAssertNil(listed2, "Same no-arrow directory range must NOT repeat 4x in 16s!")
        let roomPlaqueLoop = OfflineSceneFact(
            environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight,
            signKind: .directionalSign, signRegion: .center, signReadable: .tooFarOrAngled, signIcon: .directionalBoard
        )
        let loopCue = dirNav.ingestScene(roomPlaqueLoop, at: d1, currentPose: d1)
        XCTAssertFalse(loopCue?.text.contains("读标牌") == true, "4A must NOT loop '靠近读标牌' on an already-read directory! Got: \(loopCue?.text ?? "nil")")
    }

    func testV15RoomListDirectoryNoDoorSpamCalmDriftAndNoStaleNearbyTurn() throws {
        // 1. `ROOM LIST 房间列表 EB210 EB206 EB214 EB212` (123942 t=389s) MUST parse as `signboard = true`, NEVER a door plaque `.mention`!
        let roomListOCR: [SignLine] = [
            SignLine("房间列表", confidence: 1.0, bounds: CGRect(x: 0.54, y: 0.94, width: 0.16, height: 0.03)),
            SignLine("ROOM LIST", confidence: 0.5, bounds: CGRect(x: 0.34, y: 0.94, width: 0.16, height: 0.03)),
            SignLine("EB210", confidence: 0.78, bounds: CGRect(x: 0.50, y: 0.88, width: 0.10, height: 0.03)),
            SignLine("EB206", confidence: 1.0, bounds: CGRect(x: 0.31, y: 0.87, width: 0.10, height: 0.03)),
            SignLine("EB214", confidence: 1.0, bounds: CGRect(x: 0.50, y: 0.84, width: 0.10, height: 0.03)),
            SignLine("EB212", confidence: 1.0, bounds: CGRect(x: 0.31, y: 0.83, width: 0.10, height: 0.03))
        ]
        let parsedList = WayfindingParser.read(
            FrameResult(lines: roomListOCR, reading: SignParser.analyze(roomListOCR, for: .room("206"))),
            for: .room("206"), offlineRelaxed: true
        )
        XCTAssertTrue(parsedList.signboard, "房间列表 / ROOM LIST must be recognized as a directory board!")
        XCTAssertNotEqual(parsedList.target, .plate)
        XCTAssertNotEqual(parsedList.target, .mention, "ROOM LIST must NEVER trigger a '正对门牌' doorway turn!")

        // Seeing a directory clears stale `lastNearbyPlaqueSighting` (`EB222`), so 3s later facing unclear wall won't fire stale EB222 turn!
        var roomNav = OfflineRouteCoordinator(target: .room("206"), proactiveClueHunting: false)
        let r0 = feedClearNear(&roomNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        _ = roomNav.ingestSigns(WayfindingSigns(nearbyRoom: "EB222"), ocrLines: [SignLine("EB222", confidence: 0.9)], at: r0, currentPose: r0, entrance: nil)
        let r1 = pose(5, time: r0.time + 2.0, yaw: 10, x: 0, z: 0)
        _ = roomNav.ingestPose(r1)
        _ = roomNav.ingestSigns(parsedList, ocrLines: roomListOCR, at: r1, currentPose: r1, entrance: nil)
        let r2 = pose(6, time: r0.time + 4.0, yaw: 10, x: 0, z: 0)
        _ = roomNav.ingestPose(r2)
        let unclearCue = roomNav.ingestScene(OfflineSceneFact(environment: .unclear, passableAisle: .none, corridorLayout: .unclear), at: r2, currentPose: r2)
        XCTAssertFalse(unclearCue?.text.contains("EB222") == true, "Stale EB222 sighting must NOT fire after a newer directory board!")

        // 2. Open corridor start with `proactiveClueHunting: false` immediately walks forward (ZERO forced 360° spin!).
        var walkNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false)
        let w0 = feedClearNear(&walkNav, startFrame: 10, yaw: 0, x: 0, z: 0)
        let startWalk = walkNav.ingestScene(
            OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .left, passableAisle: .center, corridorLayout: .straight),
            at: w0, currentPose: w0
        )
        XCTAssertEqual(startWalk?.kind, .advanceStep, "Open straight corridor must immediately walk forward without forced 360° spinning!")
        XCTAssertFalse(walkNav.isSweeping)

        // 3. Normal walking sway (±9.5°) stays calm (no drift spam!), while real 12.5° drift still steers!
        _ = walkNav.ingestPose(pose(15, time: w0.time + 0.6, yaw: 9.5, x: 0.1, z: -0.8))
        XCTAssertNil(walkNav.ingestPose(pose(16, time: w0.time + 1.2, yaw: 9.5, x: 0.2, z: -1.4)), "Normal 9.5° gait sway must NOT nag drift!")

        // 4. Consecutive Male sightings during `aligningToDoor` & `walkingToDoor` NEVER spam distance prompts (123731 bug)
        //    and NEVER inherit a stale side `closedDoor@left` from earlier down the hallway!
        let m0 = pose(20, time: w0.time + 4.0, yaw: 0, x: 0, z: -3.0)
        _ = walkNav.ingestPose(m0)
        let maleLeft1 = WayfindingSigns(target: .plate, targetBox: ImageBox(0.13, 0.22, 0.18, 0.25))
        let align1 = walkNav.ingestSigns(maleLeft1, ocrLines: [SignLine("Male", confidence: 0.9)], at: m0, currentPose: m0, entrance: nil)
        XCTAssertEqual(align1?.kind, .turn)
        XCTAssertEqual(walkNav.targetDoorApproach?.stage, .aligningToDoor)
        XCTAssertEqual(walkNav.targetDoorApproach?.doorStatus, DoorVisibility.none, "Must NOT inherit stale side closedDoor@left as target door status!")

        // Follow-up VLM `entranceHere` while still aligning must NOT cancel pendingTurn and re-spam!
        let m1 = pose(21, time: w0.time + 5.0, yaw: -2, x: 0, z: -3.1)
        _ = walkNav.ingestPose(m1)
        let align2 = walkNav.ingestTargetSign(
            OfflineTargetSignFact(signIcon: .restroomMen, status: .entranceHere, region: .left, signBox: ImageBox(0.12, 0.22, 0.17, 0.25)),
            ocrLines: [SignLine("Male", confidence: 0.9)], at: m1, currentPose: m1
        )
        XCTAssertNil(align2, "Second Male sighting during aligningToDoor must NOT re-spam align turn prompt!")

        // Once centered & in `walkingToDoor` (even without activePermit), consecutive Male frames must NOT spam!
        let doorYaw = (walkNav.targetDoorApproach!.anchorWorldPos - m1.position).heading
        let mAligned = pose(22, time: w0.time + 6.5, yaw: doorYaw, x: 0, z: -3.1)
        _ = walkNav.ingestPose(mAligned)
        let maleCenter = WayfindingSigns(target: .plate, targetBox: ImageBox(0.47, 0.22, 0.53, 0.25))
        let walkDoor1 = walkNav.ingestSigns(maleCenter, ocrLines: [SignLine("Male", confidence: 1.0)], at: mAligned, currentPose: mAligned, entrance: nil)
        XCTAssertEqual(walkNav.targetDoorApproach?.stage, .walkingToDoor)
        XCTAssertNotNil(walkDoor1)
        let mCloser = pose(23, time: w0.time + 7.2, yaw: doorYaw, x: -0.3, z: -3.5)
        _ = walkNav.ingestPose(mCloser)
        let walkDoor2 = walkNav.ingestSigns(
            WayfindingSigns(target: .plate, targetBox: ImageBox(0.46, 0.20, 0.54, 0.24)),
            ocrLines: [SignLine("Male", confidence: 1.0)], at: mCloser, currentPose: mCloser, entrance: nil
        )
        XCTAssertNil(walkDoor2, "Consecutive Male frames during walkingToDoor must silently refine 3D anchor without spamming distance!")
    }

    func testV16StairsCanePassThroughPassablePersonDistantLoungeAndOverheadDownArrow() {
        // 1. Corridor steps (`145200`): warn immediately with white-cane caution, NEVER force 360° "扫到平坦通道" sweep,
        //    NEVER forbid walking ("不要向前走"), keep blue forward path (not blockedStop), and deduplicate at same steps!
        var stepNav = OfflineRouteCoordinator(target: .room("308"))
        let s0 = feedClearNear(&stepNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        _ = stepNav.ingestScene(
            OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight),
            at: s0, currentPose: s0
        )
        let s1 = pose(5, time: s0.time + 1.0, yaw: 0, x: 0, z: -1.0)
        _ = stepNav.ingestPose(s1)
        let stepCue1 = stepNav.ingestStepWarning(source: "ocrFloorStrip", at: s1)
        XCTAssertNotNil(stepCue1)
        XCTAssertTrue(stepCue1?.text.contains("白杖") == true, "Step caution must coach careful white-cane traversal!")
        XCTAssertFalse(stepCue1?.text.contains("不要向前走") == true)
        XCTAssertFalse(stepNav.isSweeping, "Corridor steps must NEVER force a 360° sweep!")
        XCTAssertTrue(stepNav.isInCautiousStepsZone(at: s1))
        XCTAssertFalse(stepNav.hasActiveFrontHazard(at: s1), "Steps caution must NOT paint a red blockedStop wall!")
        // Immediate duplicate vision/VLM step warning at the same stair edge must NOT re-spam!
        let s2 = pose(6, time: s1.time + 0.8, yaw: 0, x: 0, z: -1.4)
        XCTAssertNil(stepNav.ingestScene(
            OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight, stepsVisible: true),
            at: s2, currentPose: s2
        ))
        XCTAssertFalse(stepNav.isSweeping)

        // 2. Distant lounge person (`145006`): VLM `obs=person@center` when Vision sees 0 foreground humans MUST NOT freeze walking!
        var hallNav = OfflineRouteCoordinator(target: .room("308"))
        let h0 = feedClearNear(&hallNav, startFrame: 10, yaw: 0, x: 0, z: 0)
        let loungeStart = hallNav.ingestScene(
            OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight, obstacle: .person, obstacleRegion: .center),
            at: h0, currentPose: h0
        )
        XCTAssertEqual(loungeStart?.kind, .advanceStep, "Distant person 20m away with 0 Vision humans must NOT freeze empty corridor!")
        XCTAssertNotNil(hallNav.activeStepPermit)

        // 3. Passable foreground person on LEFT side (`145006 t=95.5s`): remind slow down + keep RIGHT, do NOT revoke walking!
        let h1 = pose(15, time: h0.time + 1.0, yaw: 0, x: 0, z: -1.2)
        _ = hallNav.ingestPose(h1)
        let leftWoman = Sighting(kind: .person, box: ImageBox(0.14, 0.23, 0.33, 0.57), confidence: 0.86)
        let passCue = hallNav.ingestNear(clearNear(at: h1, hazards: [leftWoman]))
        XCTAssertEqual(passCue?.kind, .status)
        XCTAssertTrue(passCue?.text.contains("左侧有人") == true && passCue?.text.contains("靠右") == true)
        XCTAssertNotNil(hallNav.activeStepPermit, "Passable side person must NOT slam brakes / revoke walk permit!")

        // 4. Distant `closedDoor@center` in open straight corridor (`144721 t=47.5s`) when stationary must NOT block or force sweep!
        var doorNav = OfflineRouteCoordinator(target: .facility(.mensRestroom))
        let d0 = feedClearNear(&doorNav, startFrame: 20, yaw: 0, x: 0, z: 0)
        let farDoorCue = doorNav.ingestScene(
            OfflineSceneFact(environment: .corridorOrLobby, doorStatus: .closedDoor, doorRegion: .center, passableAisle: .center, corridorLayout: .straight),
            at: d0, currentPose: d0
        )
        XCTAssertEqual(farDoorCue?.kind, .advanceStep, "Distant closedDoor@center in straight open corridor must walk forward, NOT sweep!")
        XCTAssertFalse(doorNav.isSweeping)

        // 5. Overhead hanging sign `[↓][🚹🚺]` (`144721 t=22`) -> 180° turnaround (NOT left turn into wall, NOT infinite sweep!).
        let o0 = pose(25, time: d0.time + 2.0, yaw: 120, x: 0, z: -2.0)
        _ = doorNav.ingestPose(o0)
        let downOverhead = doorNav.ingestTargetSign(
            OfflineTargetSignFact(signIcon: .restroomBoth, status: .directionalClue, targetArrow: .down, region: .center, isOverheadSign: true),
            ocrLines: [], at: o0, currentPose: o0
        )
        XCTAssertEqual(downOverhead?.kind, .routeClue)
        XCTAssertEqual(doorNav.pendingTurn?.direction, .around, "Overhead ↓ arrow must guide clean 180° turnaround!")

        // 6. `wrongGenderRestroom` deduplication (`144721 t=122.7s`): second sighting within 12s returns nil without resetting sweep!
        var wgNav = OfflineRouteCoordinator(target: .facility(.mensRestroom))
        let w0 = feedClearNear(&wgNav, startFrame: 30, yaw: -60, x: 0, z: 0)
        let wg1 = wgNav.ingestSigns(WayfindingSigns(oppositeFacility: .womensRestroom), ocrLines: [SignLine("Female", confidence: 0.9)], at: w0, currentPose: w0, entrance: nil)
        XCTAssertNotNil(wg1)
        XCTAssertTrue(wgNav.isSweeping)
        let w1 = pose(35, time: w0.time + 1.2, yaw: -58, x: 0.1, z: 0)
        let wg2 = wgNav.ingestSigns(WayfindingSigns(oppositeFacility: .womensRestroom), ocrLines: [SignLine("Female", confidence: 0.9)], at: w1, currentPose: w1, entrance: nil)
        XCTAssertNil(wg2, "Consecutive Female OCR frames must NOT spam wrongGenderRestroom or reset sweep!")
    }

    func testV17AuditStairPitchNoSweepSmoothRecoveryDownPitchHintAndStaleDoorRelease() {
        // 1. Exact `145200 t=45.3s` scenario: after warning on steps, pitching phone down 46° onto stairs produces
        //    `env=unclear, aisle=none, steps=false` -> MUST stay calm, NEVER scream "前方是墙面" or force 360° sweep!
        var nav = OfflineRouteCoordinator(target: .room("308"))
        let p0 = feedClearNear(&nav, startFrame: 1, yaw: 0, x: 0, z: 0)
        _ = nav.ingestScene(
            OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight),
            at: p0, currentPose: p0
        )
        let pStep = pose(5, time: p0.time + 1.0, yaw: 0, x: 0, z: -1.0)
        _ = nav.ingestPose(pStep)
        let warn = nav.ingestStepWarning(source: "ocrFloorStrip", at: pStep)
        XCTAssertNotNil(warn)
        XCTAssertTrue(nav.isInCautiousStepsZone(at: pStep))

        let pDownOnStairs = pose(8, time: pStep.time + 1.5, yaw: 0, pitch: 46, x: 0, z: -1.6)
        _ = nav.ingestPose(pDownOnStairs)
        let downScene = nav.ingestScene(
            OfflineSceneFact(environment: .unclear, doorStatus: .closedDoor, doorRegion: .center, passableAisle: .none, corridorLayout: .unclear),
            at: pDownOnStairs, currentPose: pDownOnStairs
        )
        XCTAssertNil(downScene, "Looking down at stairs inside cautiousStepsZone must NEVER trigger a wall-stop or 360° sweep!")
        XCTAssertFalse(nav.isSweeping)

        // 2. After stepping 2.2m across the steps onto the flat landing -> clears step zone and resumes smoothly!
        let pFlat = feedClearNear(&nav, startFrame: 12, yaw: 0, x: 0, z: -3.4)
        let resumeCue = nav.ingestScene(
            OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight),
            at: pFlat, currentPose: pFlat
        )
        XCTAssertEqual(resumeCue?.kind, .advanceStep)
        XCTAssertTrue(resumeCue?.text.contains("已走过台阶") == true)
        XCTAssertFalse(nav.isInCautiousStepsZone(at: pFlat))

        // 3. Outside any stair zone, lowering the phone 42° toward the floor with `env=unclear` gently prompts
        //    "请平举朝前" instead of forcing a 360° spin!
        var pitchNav = OfflineRouteCoordinator(target: .room("308"))
        let pLower = pose(30, time: 1.0, yaw: 0, pitch: 42, x: 0, z: 0)
        _ = pitchNav.ingestPose(pLower)
        let pitchCue = pitchNav.ingestScene(
            OfflineSceneFact(environment: .unclear, passableAisle: .none, corridorLayout: .unclear),
            at: pLower, currentPose: pLower
        )
        XCTAssertTrue(pitchCue?.text.contains("平举朝前") == true)
        XCTAssertFalse(pitchNav.isSweeping)

        // 4. Walking > 6m away from a locked `targetDoorApproach` cleanly releases the stale door lock!
        var doorNav = OfflineRouteCoordinator(target: .facility(.mensRestroom))
        let d0 = pose(40, time: 1.0, yaw: 0, x: 0, z: 0)
        _ = doorNav.ingestPose(d0)
        _ = doorNav.ingestSigns(WayfindingSigns(target: .plate, targetBox: ImageBox(0.47, 0.22, 0.53, 0.25)),
                                ocrLines: [SignLine("Male", confidence: 1.0)], at: d0, currentPose: d0, entrance: .distant(0))
        XCTAssertNotNil(doorNav.targetDoorApproach)
        let dFar = pose(45, time: 6.0, yaw: 180, x: 0, z: 6.5)
        _ = doorNav.ingestPose(dFar)
        XCTAssertNil(doorNav.targetDoorApproach, "Walking >6m away must release stale targetDoorApproach lock!")
    }

    func testV18DepartureScanCorridorLockStairsAndRightPlateFixes() {
        let straightCorridor = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)

        // 1. Initial departure 360° clue scan enabled WITHOUT mid-walk every-14m spinning (`proactiveClueHunting: false, initialDepartureClueScan: true`):
        var nav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: true)
        let p0 = feedClearNear(&nav, startFrame: 1, yaw: 0, x: 0, z: 0)
        let depCue = nav.ingestScene(straightCorridor, at: p0, currentPose: p0)
        XCTAssertTrue(nav.isSweeping, "Departure scan ('最开始的转一圈') must start immediately when no clue is ahead!")
        XCTAssertEqual(nav.activeSweep?.mode, .clueFirst)
        XCTAssertTrue(depCue?.text.contains("慢转一圈") == true)

        // Complete full 360° scan without clues -> smoothly resumes walking down corridor.
        var sweepT = p0.time + 0.5
        for deg in stride(from: 40.0, through: 320.0, by: 40.0) {
            sweepT += 0.5
            _ = nav.ingestPose(pose(Int(deg), time: sweepT, yaw: deg, x: 0, z: 0))
        }
        let back0 = feedClearNear(&nav, startFrame: 20, yaw: 0, x: 0, z: 0)
        // Finish turn back to 0° if any and enter straight corridor walk.
        _ = nav.ingestPose(pose(25, time: back0.time + 1.2, yaw: 0, x: 0, z: 0))
        let walkStart = feedClearNear(&nav, startFrame: 30, yaw: 0, x: 0, z: -0.2)
        let walkCue = nav.ingestScene(straightCorridor, at: walkStart, currentPose: walkStart)
        XCTAssertEqual(walkCue?.kind, .advanceStep)
        XCTAssertFalse(nav.isSweeping)

        // Walk 18m down the corridor -> MUST NOT force a mid-walk 360° spin!
        let midWalk = feedClearNear(&nav, startFrame: 40, yaw: 0, x: 0, z: -18.5)
        let midCue = nav.ingestScene(straightCorridor, at: midWalk, currentPose: midWalk)
        XCTAssertNotEqual(midCue?.kind, .inspect, "Mid-walk corridor walking must stay smooth with zero forced 14m spin!")
        XCTAssertFalse(nav.isSweeping)
        XCTAssertNotNil(nav.activeStepPermit)

        // Explicit userRescan MUST re-enable the departure 360° clue scan!
        _ = nav.requestRescan(at: midWalk)
        let afterRescan = feedClearNear(&nav, startFrame: 50, yaw: 0, x: 0, z: -18.6)
        _ = nav.ingestScene(straightCorridor, at: afterRescan, currentPose: afterRescan)
        XCTAssertTrue(nav.isSweeping, "Explicit rescan must trigger a fresh 360° clue scan!")

        // 2. Corridor-to-window dead-end (`144940` regression): walking in a corridor promotes `plannerScene == .publicArea`
        //    so seeing two `insideRoom` frames at a bright lobby window + potted plant NEVER flips to `requiresExit`!
        var corrNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false)
        let c0 = feedClearNear(&corrNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        _ = corrNav.ingestScene(straightCorridor, at: c0, currentPose: c0)
        let c1 = feedClearNear(&corrNav, startFrame: 6, yaw: 0, x: 0, z: -2.0)
        _ = corrNav.ingestScene(straightCorridor, at: c1, currentPose: c1)
        XCTAssertEqual(corrNav.journey.plannerScene, .publicCorridor, "Two corridor frames during continuous walk must promote plannerScene to publicCorridor!")
        let roomWindow = OfflineSceneFact(environment: .insideRoom, passableAisle: .center, corridorLayout: .straight)
        let c2 = feedClearNear(&corrNav, startFrame: 12, yaw: 0, x: 0, z: -4.0)
        _ = corrNav.ingestScene(roomWindow, at: c2, currentPose: c2)
        let c3 = feedClearNear(&corrNav, startFrame: 18, yaw: 0, x: 0, z: -5.5)
        _ = corrNav.ingestScene(roomWindow, at: c3, currentPose: c3)
        XCTAssertFalse(corrNav.journey.requiresExit, "Lobby window misclassified as insideRoom mid-corridor must NEVER flip stage into insideRoom!")

        // 3. Stairs caution non-contradiction (`144827` regression): an in-flight `steps=false` scene 0.4s after `ingestStepWarning`
        //    must NOT immediately interrupt with "前方走廊畅通，请向前走"!
        var stepNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false)
        let s0 = feedClearNear(&stepNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        _ = stepNav.ingestScene(straightCorridor, at: s0, currentPose: s0)
        let sWarn = pose(6, time: s0.time + 1.0, yaw: 0, x: 0, z: -1.0)
        _ = stepNav.ingestPose(sWarn)
        let warnCue = stepNav.ingestStepWarning(source: "ocrFloorStrip", at: sWarn)
        XCTAssertNotNil(warnCue)
        let sSoon = pose(7, time: sWarn.time + 0.5, yaw: 0, x: 0, z: -1.2)
        _ = stepNav.ingestPose(sSoon)
        let soonCue = stepNav.ingestScene(straightCorridor, at: sSoon, currentPose: sSoon)
        XCTAssertNil(soonCue, "In-flight straightCorridor 0.5s after stairs warning must NOT contradict it with '前方走廊畅通'!")

        // 4. First high-confidence off-center `Male` plate forwarded as `.mention` (`144827 t=40.1s` regression)
        //    immediately stops walking and guides user right toward the restroom sign!
        var maleNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false)
        let m0 = feedClearNear(&maleNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        _ = maleNav.ingestScene(straightCorridor, at: m0, currentPose: m0)
        let m1 = pose(8, time: m0.time + 2.0, yaw: 0, x: 0, z: -2.0)
        _ = maleNav.ingestPose(m1)
        let maleMention = WayfindingSigns(target: .mention, targetBox: ImageBox(0.87, 0.16, 0.91, 0.18))
        let maleCue = maleNav.ingestSigns(maleMention, ocrLines: [SignLine("Male", confidence: 0.78)], at: m1, currentPose: m1, entrance: nil)
        XCTAssertEqual(maleCue?.kind, .turn)
        XCTAssertTrue(maleCue?.text.contains("右前方") == true && maleCue?.text.contains("男洗手间") == true,
                      "Right-side Male sign sighting must immediately steer user right instead of walking past it! Got: \(maleCue?.text ?? "nil")")
        XCTAssertEqual(maleNav.pendingTurn?.direction, .right)
    }

    func testV19FrontPlaneSideObstaclesFineDoorSteeringAndSideWallEntry() throws {
        let straightCorridor = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)

        // 1. ARKit front-blocking vertical plane (`frontBlockingPlaneMeters <= 0.85m`) stops walking
        //    IMMEDIATELY even when transparent glass fools VLM into `visuallyEmptyCorridor == true`!
        var obsNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false)
        let o0 = feedClearNear(&obsNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        _ = obsNav.ingestScene(straightCorridor, at: o0, currentPose: o0)
        XCTAssertNotNil(obsNav.activeStepPermit)
        let oGlassPose = pose(10, time: o0.time + 1.0, yaw: 0, x: 0, z: -1.0)
        _ = obsNav.ingestPose(oGlassPose)
        var glassField = NearField(
            pose: oGlassPose,
            visible: true,
            sectors: stride(from: -60, through: 60, by: 15).map { Sector(angle: $0, state: .free) },
            hazards: [],
            canCoachFraming: true
        )
        glassField.frontBlockingPlaneMeters = 0.78
        let stopCue = obsNav.ingestNear(glassField)
        XCTAssertEqual(stopCue?.kind, .emergencyStop, "Front-blocking ARKit glass/door plane at 0.78m must stop walking even if VLM saw empty corridor!")
        XCTAssertNil(obsNav.activeStepPermit)

        // 2. Protruding side door / X-banner (`leftSideObstacleMeters = 0.55m < leftWallMeters = 1.25m`) triggers sidestep!
        var sideNav = OfflineRouteCoordinator(target: .facility(.lift), proactiveClueHunting: false)
        let s0 = feedClearNear(&sideNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        _ = sideNav.ingestScene(straightCorridor, at: s0, currentPose: s0)
        var sideCue: OfflineCue? = nil
        for idx in 1...3 {
            let sp = pose(10 + idx, time: s0.time + Double(idx) * 0.3, yaw: 0, x: 0, z: -0.5 - Double(idx) * 0.25)
            _ = sideNav.ingestPose(sp)
            var nf = NearField(
                pose: sp,
                visible: true,
                sectors: stride(from: -60, through: 60, by: 15).map { Sector(angle: $0, state: .free) },
                hazards: [],
                canCoachFraming: true
            )
            nf.leftWallMeters = 1.25
            nf.leftSideObstacleMeters = 0.55
            if let c = sideNav.ingestNear(nf) { sideCue = c }
        }
        XCTAssertTrue(sideCue?.text.hasPrefix("向右避让") == true && sideCue?.text.contains("左侧有门") == true, "Protruding side door/banner must warn action-first to keep right! Got: \(sideCue?.text ?? "nil")")

        // 3. Close-up glass door decal (`ingestGlassDoorWarning`) stops center glass collision cleanly!
        let gWarn = sideNav.ingestGlassDoorWarning(region: .center, at: pose(20, time: s0.time + 2.5, yaw: 0, x: 0, z: -1.5))
        XCTAssertEqual(gWarn?.kind, .emergencyStop)
        XCTAssertTrue(gWarn?.text.contains("玻璃门") == true)

        // 4. Tighter real-time corridor drift correction (`8.5°` right with `0.26m` lateral drift)!
        var driftNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false)
        let d0 = feedClearNear(&driftNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        _ = driftNav.ingestScene(straightCorridor, at: d0, currentPose: d0)
        _ = driftNav.ingestPose(pose(10, time: d0.time + 0.5, yaw: 8.5, x: 0.26, z: -0.9))
        let dCue = driftNav.ingestPose(pose(11, time: d0.time + 0.9, yaw: 8.5, x: 0.30, z: -1.3))
        XCTAssertTrue(dCue?.text.hasPrefix("向左微调") == true, "Sustained 8.5° right drift with 0.26m lateral offset must correct action-first! Got: \(dCue?.text ?? "nil")")

        // 5. Fine destination steering + Side-Wall Doorway Turn-In (`.turningIntoDoorway`) + Honest Pre-Entry (`152031` regression):
        var doorNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false)
        let p0 = feedClearNear(&doorNav, startFrame: 1, yaw: 0, x: 0, z: 0)
        _ = doorNav.ingestScene(straightCorridor, at: p0, currentPose: p0)
        let p1 = feedClearNear(&doorNav, startFrame: 6, yaw: 0, x: 0, z: -1.2)
        _ = doorNav.ingestScene(straightCorridor, at: p1, currentPose: p1)
        // Left-wall Male blade sign spotted ~3.6m away while walking down corridor (`u = 0.20` -> `sideWall = .left`):
        let pSight = pose(12, time: p1.time + 1.0, yaw: 0, x: 0, z: -2.0)
        _ = doorNav.ingestPose(pSight)
        _ = doorNav.ingestSigns(WayfindingSigns(target: .plate, targetBox: ImageBox(0.18, 0.22, 0.22, 0.23)),
                                ocrLines: [SignLine("Male", confidence: 0.9)], at: pSight, currentPose: pSight, entrance: .distant(0))
        XCTAssertEqual(doorNav.targetDoorApproach?.sideWall, .left, "Left-wall corridor sign must remember sideWall == .left!")

        // Suppose user barely turns slightly left, locking `walkingToDoor` at ~3.5m while still largely facing along the corridor:
        let anchor = try XCTUnwrap(doorNav.targetDoorApproach?.anchorWorldPos)
        let toAnchorH = (anchor - pSight.position).heading
        let pWalk0 = pose(15, time: pSight.time + 1.0, yaw: toAnchorH, x: 0, z: -2.1)
        _ = doorNav.ingestPose(pWalk0)
        _ = doorNav.ingestSigns(WayfindingSigns(target: .plate, targetBox: ImageBox(0.47, 0.22, 0.51, 0.23)),
                                ocrLines: [SignLine("Male", confidence: 1.0)], at: pWalk0, currentPose: pWalk0, entrance: .distant(0))
        XCTAssertEqual(doorNav.targetDoorApproach?.stage, .walkingToDoor)

        // While walking toward doorway at ~2.6m, drifting +9° right MUST trigger fine micro-steering ("请微调向左靠一点")!
        let dirToAnchor = (anchor - pWalk0.position).unit
        let midPos = pWalk0.position + dirToAnchor * 0.9
        let pDrifted = pose(18, time: pWalk0.time + 3.0, yaw: turnAngle(toAnchorH + 9.0), x: midPos.x, z: midPos.z)
        let fineCue = doorNav.ingestPose(pDrifted)
        XCTAssertTrue(fineCue?.text.contains("微调向左") == true, "Fine ±6.5° destination steering must coach blind user! Got: \(fineCue?.text ?? "nil")")

        // Correcting back within <= 4° triggers crisp "正了，直走" confirmation!
        let pAligned = pose(19, time: pDrifted.time + 1.0, yaw: toAnchorH, x: midPos.x, z: midPos.z)
        let alignedCue = doorNav.ingestPose(pAligned)
        XCTAssertTrue(alignedCue?.text.hasPrefix("正了，直走") == true, "Straightening toward destination must confirm '正了，直走'! Got: \(alignedCue?.text ?? "nil")")

        // Reaching <= 1.15m from anchor while STILL parallel to the corridor (facing the glass wall!) MUST trigger
        // `.turningIntoDoorway` (75° left into the side doorway), NEVER falsely claiming arrival!
        let besideDoorPos = anchor - dirToAnchor * 1.05
        let pBeside = pose(22, time: pAligned.time + 2.5, yaw: -5, x: besideDoorPos.x, z: besideDoorPos.z)
        let sideTurnCue = doorNav.ingestPose(pBeside)
        XCTAssertEqual(doorNav.targetDoorApproach?.stage, .turningIntoDoorway, "Reaching side-wall doorway parallel to corridor must turn into doorway first!")
        XCTAssertEqual(doorNav.pendingTurn?.direction, .left)
        XCTAssertTrue(sideTurnCue?.text.contains("向左转正对") == true && sideTurnCue?.text.contains("门口") == true,
                      "Must coach 90° turn into side doorway! Got: \(sideTurnCue?.text ?? "nil")")

        // After user turns left 75° into the doorway and settles -> transitions to `.atDoorThreshold` with honest pre-entry copy!
        _ = doorNav.ingestPose(pose(24, time: pBeside.time + 1.2, yaw: -75, x: besideDoorPos.x, z: besideDoorPos.z))
        let settle1 = doorNav.ingestPose(pose(25, time: pBeside.time + 1.9, yaw: -75, x: besideDoorPos.x, z: besideDoorPos.z))
        let settle2 = doorNav.ingestPose(pose(26, time: pBeside.time + 2.3, yaw: -75, x: besideDoorPos.x, z: besideDoorPos.z))
        let threshCue = settle1 ?? settle2
        XCTAssertEqual(doorNav.targetDoorApproach?.stage, .atDoorThreshold)
        XCTAssertTrue(threshCue?.text.contains("还没进门") == true || threshCue?.text.contains("探左右门框") == true,
                      "Threshold prompt before entering must clearly state user hasn't entered yet and guide probing frame! Got: \(threshCue?.text ?? "nil")")
    }

    func testV20WallDirectorySpatialReasoningTwoColumnBadgesAndNoWallYank() {
        let straightCorridor = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)

        // 1. Two-column `2F DIRECTORY` (`155800_t010.8` & `155905_t102.8`): left-margin circular badges `(>)`, `(<)`, `(^)`
        //    must associate cleanly with RIGHT-aligned room codes (`leftGap = 0.35..0.52`) AND strictly stop at the next lower badge!
        let dir2FLines: [SignLine] = [
            SignLine("2F", confidence: 1.0, bounds: CGRect(x: 0.31, y: 0.88, width: 0.14, height: 0.06)),
            SignLine("Classrooms", confidence: 1.0, bounds: CGRect(x: 0.25, y: 0.81, width: 0.14, height: 0.02)),
            SignLine("FB262-FB297", confidence: 1.0, bounds: CGRect(x: 0.56, y: 0.80, width: 0.18, height: 0.02)),
            SignLine("Lecture Theatre", confidence: 0.9, bounds: CGRect(x: 0.25, y: 0.77, width: 0.18, height: 0.02)),
            SignLine("FB296", confidence: 1.0, bounds: CGRect(x: 0.61, y: 0.77, width: 0.10, height: 0.02)),
            SignLine("Water Supply Room", confidence: 0.8, bounds: CGRect(x: 0.25, y: 0.73, width: 0.22, height: 0.02)),
            SignLine("FB278", confidence: 1.0, bounds: CGRect(x: 0.61, y: 0.73, width: 0.10, height: 0.02)),
            SignLine("Classrooms", confidence: 1.0, bounds: CGRect(x: 0.25, y: 0.68, width: 0.14, height: 0.02)),
            SignLine("FB205-FB247", confidence: 1.0, bounds: CGRect(x: 0.56, y: 0.67, width: 0.18, height: 0.02)),
            SignLine("Lecture Theatre", confidence: 0.9, bounds: CGRect(x: 0.25, y: 0.64, width: 0.18, height: 0.02)),
            SignLine("FB208", confidence: 1.0, bounds: CGRect(x: 0.61, y: 0.64, width: 0.10, height: 0.02)),
            SignLine("Flexible Learning & Teaching Space", confidence: 0.8, bounds: CGRect(x: 0.25, y: 0.60, width: 0.34, height: 0.02)),
            SignLine("FB251", confidence: 1.0, bounds: CGRect(x: 0.61, y: 0.60, width: 0.10, height: 0.02)),
            SignLine("Classrooms", confidence: 1.0, bounds: CGRect(x: 0.25, y: 0.54, width: 0.14, height: 0.02)),
            SignLine("FB257/FB259", confidence: 1.0, bounds: CGRect(x: 0.56, y: 0.53, width: 0.18, height: 0.02)),
            SignLine("DIRECTORY", confidence: 0.9, bounds: CGRect(x: 0.48, y: 0.46, width: 0.24, height: 0.03))
        ]
        let badges2F: [(arrow: SignArrow, bounds: CGRect)] = [
            (.right, CGRect(x: 0.18, y: 0.80, width: 0.04, height: 0.03)),
            (.left, CGRect(x: 0.18, y: 0.67, width: 0.04, height: 0.03)),
            (.ahead, CGRect(x: 0.18, y: 0.53, width: 0.04, height: 0.03))
        ]
        let aug2F = WayfindingParser.attachSectionBadgeArrows(dir2FLines, badges: badges2F)

        let p278 = WayfindingParser.read(FrameResult(lines: aug2F, reading: SignParser.analyze(aug2F, for: .room("278"))), for: .room("278"), offlineRelaxed: true)
        XCTAssertEqual(p278.target, .listed(RouteSite(level: "2F", landmark: nil, arrow: .right)), "FB278 under (>) badge must get 2F + .right!")

        let p251 = WayfindingParser.read(FrameResult(lines: aug2F, reading: SignParser.analyze(aug2F, for: .room("251"))), for: .room("251"), offlineRelaxed: true)
        XCTAssertEqual(p251.target, .listed(RouteSite(level: "2F", landmark: nil, arrow: .left)), "FB251 under (<) badge must get 2F + .left!")

        let p257 = WayfindingParser.read(FrameResult(lines: aug2F, reading: SignParser.analyze(aug2F, for: .room("257"))), for: .room("257"), offlineRelaxed: true)
        XCTAssertTrue(p257.signboard)
        XCTAssertEqual(p257.target, .listed(RouteSite(level: "2F", landmark: nil, arrow: .ahead)), "FB257/FB259 under (^) badge must get 2F + .ahead without bleeding (<)!")

        // 2. Partial/blurry directory glances (`155905 t=45.9s` & `t=109.1s`) MUST be `signboard == true` (NEVER `.mention`),
        //    whereas an actual standalone shared classroom door plaque `FB257/FB259` MUST be `.plate`!
        let partial459: [SignLine] = [
            SignLine("FB278", confidence: 0.78, bounds: CGRect(x: 0.24, y: 0.88, width: 0.14, height: 0.06)),
            SignLine("FB205-F8247", confidence: 0.50, bounds: CGRect(x: 0.14, y: 0.76, width: 0.22, height: 0.05)),
            SignLine("FB208", confidence: 1.0, bounds: CGRect(x: 0.25, y: 0.68, width: 0.11, height: 0.04)),
            SignLine("FB251", confidence: 1.0, bounds: CGRect(x: 0.26, y: 0.58, width: 0.10, height: 0.03)),
            SignLine("FB257/FB259", confidence: 1.0, bounds: CGRect(x: 0.16, y: 0.46, width: 0.21, height: 0.04)),
            SignLine("DIRECTORS", confidence: 0.30, bounds: CGRect(x: 0.11, y: 0.28, width: 0.30, height: 0.09))
        ]
        let parsed459 = WayfindingParser.read(FrameResult(lines: partial459, reading: SignParser.analyze(partial459, for: .room("257"))), for: .room("257"), offlineRelaxed: true)
        XCTAssertTrue(parsed459.signboard, "Multi-room directory glance must NEVER be misclassified as a single door plaque!")
        XCTAssertNotEqual(parsed459.target, .mention)

        let partial1091: [SignLine] = [
            SignLine("FB257/FB：", confidence: 0.78, bounds: CGRect(x: 0.40, y: 0.47, width: 0.60, height: 0.11)),
            SignLine("DIRECTO", confidence: 1.0, bounds: CGRect(x: 0.25, y: 0.00, width: 0.73, height: 0.22))
        ]
        let parsed1091 = WayfindingParser.read(FrameResult(lines: partial1091, reading: SignParser.analyze(partial1091, for: .room("257"))), for: .room("257"), offlineRelaxed: true)
        XCTAssertTrue(parsed1091.signboard, "Cropped DIRECTO board must still be marked signboard == true!")
        XCTAssertNotEqual(parsed1091.target, .mention)

        let realSharedDoorPlaque = [SignLine("FB257/FB259", confidence: 1.0, bounds: CGRect(x: 0.42, y: 0.62, width: 0.18, height: 0.04))]
        let parsedSharedDoor = WayfindingParser.read(FrameResult(lines: realSharedDoorPlaque, reading: SignParser.analyze(realSharedDoorPlaque, for: .room("257"))), for: .room("257"), offlineRelaxed: true)
        XCTAssertFalse(parsedSharedDoor.signboard)
        XCTAssertEqual(parsedSharedDoor.target, .plate, "Real standalone double-room door plaque FB257/FB259 at the classroom door must match as .plate!")

        // 3. Wall-Mounted Directory Spatial Geometry (`155800` replay):
        //    Sweep sees open corridor at `yaw = +23°`, then faces `2F DIRECTORY` pillar at `yaw = -12°` reading `(^) FB257/FB259`:
        //    MUST NOT say "请直走" into the solid wall — must guide a right turn onto the `+23°` open corridor & deduplicate repeats!
        var nav = OfflineRouteCoordinator(target: .room("257"), proactiveClueHunting: false, initialDepartureClueScan: true)
        let s0 = pose(1, time: 1.0, yaw: 63, x: -0.2, z: 0.24)
        _ = nav.ingestPose(s0)
        _ = nav.ingestScene(OfflineSceneFact(environment: .unclear, passableAisle: .none, corridorLayout: .unclear), at: s0, currentPose: s0)
        // Sweeping past open corridor at yaw = +23°:
        let sCap = pose(4, time: 6.5, yaw: 23, x: -0.15, z: 0.15)
        let sCur = pose(6, time: 8.2, yaw: -5, x: -0.15, z: 0.08)
        _ = nav.ingestPose(sCur)
        _ = nav.ingestScene(straightCorridor, at: sCap, currentPose: sCur)
        // Facing 2F DIRECTORY pillar at yaw = -12°:
        let sBoard = pose(8, time: 10.8, yaw: -12, x: -0.12, z: 0.02)
        _ = nav.ingestPose(sBoard)
        let boardCue = nav.ingestSigns(p257, ocrLines: aug2F, at: sBoard, currentPose: sBoard, entrance: nil)
        XCTAssertNotNil(boardCue)
        XCTAssertFalse(boardCue?.text.contains("请直走") == true, "Facing a solid directory pillar must NEVER command '请直走'! Got: \(boardCue?.text ?? "")")
        XCTAssertEqual(nav.pendingTurn?.direction, .right, "Must steer RIGHT around the pillar onto the remembered +23° forward corridor (NEVER left into FB205-FB247)!")
        // Consecutive reading of the same board 4s later must NOT spam!
        let sBoard2 = pose(10, time: 14.9, yaw: -10, x: -0.12, z: 0.02)
        _ = nav.ingestPose(sBoard2)
        XCTAssertNil(nav.ingestSigns(p257, ocrLines: aug2F, at: sBoard2, currentPose: sBoard2, entrance: nil))

        // 4. Initial departure at an L-bend (`155905 t=3.0s`) starts `clueFirst` scan immediately instead of starting
        //    a left turn and reversing right 5.6s later!
        var bendStartNav = OfflineRouteCoordinator(target: .room("257"), proactiveClueHunting: false, initialDepartureClueScan: true)
        let b0 = pose(1, time: 1.0, yaw: -18, x: 0, z: 0)
        _ = bendStartNav.ingestPose(b0)
        let bendDepCue = bendStartNav.ingestScene(
            OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .left, corridorLayout: .turnLeft),
            at: b0, currentPose: b0
        )
        XCTAssertTrue(bendStartNav.isSweeping)
        XCTAssertEqual(bendStartNav.activeSweep?.mode, .clueFirst)
        XCTAssertNil(bendStartNav.pendingTurn)
        XCTAssertTrue(bendDepCue?.text.contains("慢转一圈") == true)
    }

    func testV21Full360SweepJunctionScanContinuousRibbonPosterImmunityAndSmallRoomPlaques() {
        let straightCorridor = OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .center, corridorLayout: .straight)

        // 1. True Full ~360° Clue Scan (`150341` fixes):
        //    - MUST NOT abort at 92° when `station.isExhausted` hits >= 8 observations across 3 quadrants (`t=325.2s`).
        //    - MUST NOT abort at 198° when `elapsed >= 14.0s` (`t=21.2s`).
        //    - MUST NOT abort on an empty hallway (`直通走廊`) mid-sweep (`t=61.9s, 107.3s, 227.5s`).
        //    - Completes ONLY after sweeping a genuine full circle (`>= 305°` across `>= 11/12` compass sectors)!
        var scanNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: true)
        let p0 = pose(1, time: 1.0, yaw: -55, x: 0, z: 0)
        _ = scanNav.ingestPose(p0)
        let depCue = scanNav.ingestScene(straightCorridor, at: p0, currentPose: p0)
        XCTAssertTrue(scanNav.isSweeping)
        XCTAssertEqual(scanNav.activeSweep?.mode, .clueFirst)
        XCTAssertNotNil(depCue)

        // Feed 9 observations across `-55° -> +145°` (200° rotated across 3+ centered quadrants so `station.isExhausted == true`!):
        for i in 0...8 {
            let yaw = -55.0 + Double(i) * 24.5 // -55° to +141° (spans [-135..-45], [-45..45], [45..135], [135..180])
            let pi = pose(2 + i, time: 1.5 + Double(i) * 1.0, yaw: yaw, x: 0, z: 0)
            _ = scanNav.ingestPose(pi)
            _ = scanNav.ingestScene(
                OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .none, corridorLayout: .unclear),
                at: pi, currentPose: pi
            )
        }
        XCTAssertTrue(scanNav.station.isExhausted, "Station tracker has 9+ observations across 3+ quadrants")
        XCTAssertTrue(scanNav.isSweeping, "station.isExhausted MUST NEVER abort a clueFirst 360° scan at 196°!")

        // Rotate to 215° at t = 19.0s (> 14.0s elapsed AND > 140° cumulative!) and sweep past an open corridor:
        let p150 = pose(12, time: 14.5, yaw: 145, x: 0, z: 0)
        _ = scanNav.ingestPose(p150)
        let p203 = pose(14, time: 19.0, yaw: 160, x: 0, z: 0) // 215° clockwise from -55°
        let midCue = scanNav.ingestPose(p203)
        XCTAssertTrue(scanNav.isSweeping, "18s elapsed at 215° MUST NOT abort clueFirst before completing a full circle!")
        XCTAssertTrue(midCue == nil || midCue?.text.contains("已转过半圈") == true, "Halfway cue may encourage continuing full circle, never finish early!")
        XCTAssertNil(scanNav.ingestScene(straightCorridor, at: p150, currentPose: p203), "Sweeping past an empty corridor MUST NOT abort clueFirst!")
        XCTAssertTrue(scanNav.isSweeping)

        // Complete the full circle (`-55° -> +160° -> -130° -> -80°` = 335° across 11+ compass sectors):
        let p270 = pose(16, time: 22.0, yaw: -130, x: 0, z: 0)
        _ = scanNav.ingestPose(p270)
        let p320 = pose(18, time: 25.0, yaw: -80, x: 0, z: 0)
        let finishCue = scanNav.ingestPose(p320)
        XCTAssertFalse(scanNav.isSweeping, "Full ~320° circle across 11+ sectors must complete clueFirst cleanly!")
        XCTAssertTrue(finishCue?.text.contains("已扫完一圈") == true, "Got: \(finishCue?.text ?? "nil")")

        // 2. Rolling Continuous Corridor Walk (`maxGroundDrift = 7.5m`, `distanceLimit = 20m`), Persistent Blue FSD Ribbon,
        //    AND Mandatory 360° Clue Scan Upon Reaching an Unmarked Junction/Corner (`150341 t=113s..148s` & `t=387s..463s` replay!):
        var walkNav = OfflineRouteCoordinator(target: .facility(.mensRestroom), proactiveClueHunting: false, initialDepartureClueScan: true)
        // Complete initial departure clue scan first, settle turn back to 0°, and start corridor walk:
        let w0 = feedClearNear(&walkNav, startFrame: 10, yaw: 0, x: 0, z: 0)
        _ = walkNav.ingestScene(straightCorridor, at: w0, currentPose: w0)
        for (idx, y) in [90.0, 180.0, -90.0, -45.0].enumerated() {
            let py = pose(20 + idx * 5, yaw: y, x: 0, z: 0)
            _ = walkNav.ingestPose(py)
        }
        // Settle turn back to 0° (`turn.reached` -> `turn.done`):
        for step in 0..<6 {
            let pt = pose(50 + step * 3, yaw: 0, x: 0, z: 0)
            _ = walkNav.ingestPose(pt)
        }
        let wStart = feedClearNear(&walkNav, startFrame: 80, yaw: 0, x: 0, z: 0)
        let goCue = walkNav.ingestScene(straightCorridor, at: wStart, currentPose: wStart)
        XCTAssertEqual(goCue?.kind, .advanceStep)
        XCTAssertEqual(walkNav.activeStepPermit?.pace, .continuousCorridor)

        // User walks 5.1m during a 4.0s VLM inference (`4.37m > old 3.8m` bug in `150341`!) and keeps walking past 11m:
        let wCap1 = pose(85, time: wStart.time + 1.0, yaw: 0, x: 0, z: -1.2)
        let wCur1 = pose(105, time: wStart.time + 5.0, yaw: 0, x: 0, z: -6.3) // 5.1m ground drift during VLM!
        _ = walkNav.ingestPose(wCur1)
        XCTAssertNil(walkNav.ingestScene(straightCorridor, at: wCap1, currentPose: wCur1), "5.1m walking drift during VLM must renew lease silently!")
        XCTAssertNotNil(walkNav.activeStepPermit, "Continuous corridor walk must renew seamlessly past 5.1m VLM drift!")

        let wCur2 = pose(125, time: wStart.time + 9.0, yaw: 0, x: 0, z: -11.5) // > 8.0m old stepLimitReached!
        XCTAssertNil(walkNav.ingestPose(wCur2), "Walking 11.5m along renewed straight corridor must NOT hit old 8m stepLimitReached!")
        XCTAssertNotNil(walkNav.activeStepPermit)
        let planWhileWalking = walkNav.reasonedRoutePlan(at: wCur2)
        XCTAssertEqual(planWhileWalking.kind, .corridorExploration)
        XCTAssertGreaterThanOrEqual(planWhileWalking.worldPath.count, 2, "Wide blue FSD floor ribbon must stay visible!")

        // Even if walk permit briefly pauses for a sign check, `corridorInertiaHeading` keeps the blue FSD ribbon visible (no flicker!):
        _ = walkNav.pauseWalkForSignCheck(label: "方向路牌", region: .center, at: wCur2)
        let planDuringPause = walkNav.reasonedRoutePlan(at: wCur2)
        XCTAssertEqual(planDuringPause.kind, .corridorExploration, "Blue FSD ribbon must NOT disappear during brief sign-check pause!")
        XCTAssertGreaterThanOrEqual(planDuringPause.worldPath.count, 2)

        // User reaches the unmarked T-junction / corner 22m down the corridor (`z = -22.0`):
        // VLM sees `.turnLeft` (the skybridge on the left in `150341 t=390.8s`), while `Male` is at `+90°` on the right!
        let wJunction = pose(170, time: wStart.time + 18.0, yaw: 0, x: 0, z: -22.0)
        _ = walkNav.ingestPose(wJunction)
        let juncCue = walkNav.ingestScene(
            OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .left, corridorLayout: .turnLeft),
            at: wJunction, currentPose: wJunction
        )
        XCTAssertTrue(walkNav.isSweeping, "Arriving at an unmarked corridor corner/junction MUST trigger a 360° clue scan instead of blindly turning left!")
        XCTAssertEqual(walkNav.activeSweep?.mode, .clueFirst)
        XCTAssertNil(walkNav.pendingTurn)
        XCTAssertTrue(juncCue?.text.contains("已到路口") == true && juncCue?.text.contains("慢转一圈") == true, "Got: \(juncCue?.text ?? "nil")")

        // Turning clockwise at the junction (`0° -> +90°`) immediately catches `Male` (`f_462.8.jpg`)!
        let wRight90 = pose(185, time: wJunction.time + 3.5, yaw: 90, x: 0, z: -22.0)
        _ = walkNav.ingestPose(wRight90)
        let maleLines = [SignLine("Male", confidence: 0.95, bounds: CGRect(x: 0.28, y: 0.68, width: 0.09, height: 0.08))]
        let maleSigns = WayfindingParser.read(FrameResult(lines: maleLines, reading: SignParser.analyze(maleLines, for: .facility(.mensRestroom))), for: .facility(.mensRestroom), offlineRelaxed: true)
        let foundMaleCue = walkNav.ingestSigns(maleSigns, ocrLines: maleLines, at: wRight90, currentPose: wRight90, entrance: .distant(0))
        XCTAssertFalse(walkNav.isSweeping, "Spotting Male sign at +90° during junction 360° scan immediately locks onto target!")
        XCTAssertNotNil(walkNav.targetDoorApproach)
        XCTAssertNotNil(foundMaleCue)

        // Also verify: if a junction 360° scan completes with ZERO signs and sees both `+90°` (new branch) and `180°` (backtrack),
        // `finishClueFirstSweep` prefers `+90°` over backtracking `180°`!
        var branchNav = OfflineRouteCoordinator(target: .room("SB399"), proactiveClueHunting: false, initialDepartureClueScan: true)
        let br0 = pose(200, yaw: 0, x: 0, z: 0)
        _ = branchNav.ingestPose(br0)
        _ = branchNav.ingestScene(straightCorridor, at: br0, currentPose: br0)
        for (idx, y) in [90.0, 180.0, -90.0, -45.0].enumerated() {
            _ = branchNav.ingestPose(pose(205 + idx * 5, yaw: y, x: 0, z: 0))
        }
        for step in 0..<6 {
            _ = branchNav.ingestPose(pose(230 + step * 3, yaw: 0, x: 0, z: 0))
        }
        let brWalk = feedClearNear(&branchNav, startFrame: 260, yaw: 0, x: 0, z: 0)
        _ = branchNav.ingestScene(straightCorridor, at: brWalk, currentPose: brWalk)
        let brEnd = pose(295, yaw: 0, x: 0, z: -12.0)
        _ = branchNav.ingestPose(brEnd)
        // Hit dead-end wall at (0, 0, -12): starts 360° clueFirst scan with backtrack = 180°!
        _ = branchNav.ingestScene(OfflineSceneFact(environment: .corridorOrLobby, passableAisle: .none, corridorLayout: .deadEndOrWall), at: brEnd, currentPose: brEnd)
        XCTAssertEqual(branchNav.activeSweep?.mode, .clueFirst)
        // Sweep sees open corridor at +90° (unexplored right branch) AND at 180° (backtrack):
        let br90 = pose(305, yaw: 90, x: 0, z: -12.0)
        _ = branchNav.ingestPose(br90)
        _ = branchNav.ingestScene(straightCorridor, at: br90, currentPose: br90)
        let br180 = pose(315, yaw: 180, x: 0, z: -12.0)
        _ = branchNav.ingestPose(br180)
        _ = branchNav.ingestScene(straightCorridor, at: br180, currentPose: br180)
        let br270 = pose(325, yaw: -90, x: 0, z: -12.0)
        _ = branchNav.ingestPose(br270)
        let br315 = pose(335, yaw: -45, x: 0, z: -12.0)
        _ = branchNav.ingestPose(br315)
        XCTAssertFalse(branchNav.isSweeping)
        XCTAssertEqual(branchNav.pendingTurn?.direction, .right, "Must turn toward unexplored +90° branch instead of backtracking 180°!")

        // 3. Poster / Cork Bulletin Immunity & Small-Room Door Plaque Sensitivity (`f_031.1`, `f_042.1`, `f_197.2`, `f_213.5`):
        let biologyPoster: [SignLine] = [
            SignLine("Implementation Roadmap", confidence: 0.92, bounds: CGRect(x: 0.08, y: 0.82, width: 0.34, height: 0.04)),
            SignLine("Ribosome profiling in E. coli", confidence: 0.88, bounds: CGRect(x: 0.38, y: 0.72, width: 0.28, height: 0.03)),
            SignLine("Evolutionary analysis FIG1 2025", confidence: 0.85, bounds: CGRect(x: 0.08, y: 0.52, width: 0.30, height: 0.025)),
            SignLine("Wear Your Lab Coat While Working in the Lab", confidence: 0.80, bounds: CGRect(x: 0.10, y: 0.35, width: 0.32, height: 0.025)),
            SignLine("销火栓", confidence: 0.45, bounds: CGRect(x: 0.75, y: 0.55, width: 0.10, height: 0.04)),
            SignLine("119", confidence: 0.60, bounds: CGRect(x: 0.76, y: 0.48, width: 0.08, height: 0.03))
        ]
        XCTAssertTrue(SignParser.isPredominantlyPosterFrame(biologyPoster, for: .room("323")), "iGEM/lab poster + fire hydrant 119 must be recognized as poster noise!")
        let parsedPoster = WayfindingParser.read(FrameResult(lines: biologyPoster, reading: SignParser.analyze(biologyPoster, for: .room("323"))), for: .room("323"), offlineRelaxed: true)
        XCTAssertFalse(parsedPoster.signboard, "Biology poster + 119 must NEVER be misclassified as a directory signboard!")
        XCTAssertNil(parsedPoster.nearbyRoom)
        XCTAssertNil(parsedPoster.target)

        // Real XJTLU small-room door plaque `SB323` (`f_213.5.jpg` + `f_197.2.jpg` with adjacent cork bulletin board!):
        let sb323WithCorkBoard: [SignLine] = [
            SignLine("科研论文", confidence: 0.90, bounds: CGRect(x: 0.18, y: 0.66, width: 0.07, height: 0.02)),
            SignLine("JOURNAL ARTICLES", confidence: 0.85, bounds: CGRect(x: 0.17, y: 0.64, width: 0.09, height: 0.015)),
            SignLine("奖励奖项", confidence: 0.90, bounds: CGRect(x: 0.34, y: 0.66, width: 0.07, height: 0.02)),
            SignLine("AWARD & HONOR", confidence: 0.85, bounds: CGRect(x: 0.33, y: 0.64, width: 0.09, height: 0.015)),
            SignLine("近期活动", confidence: 0.88, bounds: CGRect(x: 0.38, y: 0.55, width: 0.07, height: 0.02)),
            SignLine("SB323", confidence: 1.0, bounds: CGRect(x: 0.52, y: 0.61, width: 0.05, height: 0.03)),
            SignLine("Xi'an Jiaotong-Liverpool University", confidence: 0.50, bounds: CGRect(x: 0.52, y: 0.59, width: 0.06, height: 0.01)),
            SignLine("Storeroom", confidence: 1.0, bounds: CGRect(x: 0.52, y: 0.57, width: 0.05, height: 0.015)),
            SignLine("储藏室", confidence: 0.40, bounds: CGRect(x: 0.52, y: 0.56, width: 0.04, height: 0.015))
        ]
        XCTAssertFalse(SignParser.isPredominantlyPosterFrame(sb323WithCorkBoard, for: .room("323")), "Frame containing real door plaque SB323 alongside cork board must NOT be suppressed!")
        let matchSB323 = WayfindingParser.read(FrameResult(lines: sb323WithCorkBoard, reading: SignParser.analyze(sb323WithCorkBoard, for: .room("323"))), for: .room("323"), offlineRelaxed: true)
        XCTAssertEqual(matchSB323.target, .plate, "Searching unprefixed '323' must recognize SB323 door plaque as .plate even next to cork board & XJTLU header!")
        let neighborSB323 = WayfindingParser.read(FrameResult(lines: sb323WithCorkBoard, reading: SignParser.analyze(sb323WithCorkBoard, for: .room("325"))), for: .room("325"), offlineRelaxed: true)
        XCTAssertEqual(neighborSB323.nearbyRoom, "SB323", "Searching '325' past SB323 must extract nearbyRoom == 'SB323' for deductive room progression!")

        // Real dual-code door `B363 / SB3MW1` & OCR homoglyph `8363` (`f_031.1.jpg`, `150341 t=30.1s` & `31.1s`):
        let b363Homoglyph = [
            SignLine("8363", confidence: 0.78, bounds: CGRect(x: 0.27, y: 0.74, width: 0.05, height: 0.03)),
            SignLine("SB3MW1", confidence: 0.90, bounds: CGRect(x: 0.27, y: 0.71, width: 0.07, height: 0.03))
        ]
        let matchB363 = WayfindingParser.read(FrameResult(lines: b363Homoglyph, reading: SignParser.analyze(b363Homoglyph, for: .room("363"))), for: .room("363"), offlineRelaxed: true)
        XCTAssertEqual(matchB363.target, .plate, "OCR homoglyph '8363' above 'SB3MW1' must repair to 'B363' and match target '363' as .plate!")
        let neighborB363 = WayfindingParser.read(FrameResult(lines: b363Homoglyph, reading: SignParser.analyze(b363Homoglyph, for: .room("B365"))), for: .room("B365"), offlineRelaxed: true)
        XCTAssertEqual(neighborB363.nearbyRoom, "B363", "Dual-code door '8363 / SB3MW1' must report nearbyRoom == 'B363' when seeking B365!")
    }

    func testProductionDemoStandardFloorCalibrationSweepAndFastPedestrian() {
        let restroomTarget = Destination(wayfinding: "男洗手间")!
        var nav = OfflineRouteCoordinator(target: restroomTarget, proactiveClueHunting: false, initialDepartureClueScan: true)
        let session = UUID()
        func makePose(x: Double, y: Double, z: Double, heading: Double, t: Double, frame: Int) -> FramePose {
            let h = heading * .pi / 180.0
            let ch = cos(h), sh = sin(h)
            return FramePose(
                id: FrameID(session: session, world: 1, frame: frame),
                time: t,
                transform: [ch, 0, sh, 0, 0, 1, 0, 0, -sh, 0, ch, 0, x, y, z, 1],
                intrinsics: [1000, 0, 0, 0, 1000, 0, 540, 960, 1],
                width: 1080, height: 1920, exif: 6, tracking: "normal"
            )
        }

        // 1. Drift-proof calibratedFloorY: reject stale/drifted floorY after pose.y drifts up +0.60m!
        let p0 = makePose(x: 0, y: 0.0, z: 0, heading: 0, t: 1.0, frame: 1)
        var nf0 = NearField(pose: p0, visible: true, sectors: [], hazards: [])
        nf0.floorY = -1.25
        _ = nav.ingestNear(nf0)
        XCTAssertEqual(nav.calibratedFloorY(at: makePose(x: 0, y: 0.0, z: 0, heading: 0, t: 1.5, frame: 2)), -1.25, accuracy: 0.01)
        // After 10s and +0.60m vertical drift, stale -1.25 MUST be rejected in favor of pose.y - 1.24 = -0.64!
        let pDrifted = makePose(x: 0, y: 0.60, z: -10.0, heading: 0, t: 12.0, frame: 3)
        XCTAssertEqual(nav.calibratedFloorY(at: pDrifted), -0.64, accuracy: 0.01)

        // 2. SweepScan signed yaw: wobble back-and-forth must NOT complete 360° early, while clean 60Hz spin tracks progress!
        var sweep = OfflineRouteCoordinator.SweepScan(
            startPosition: V3(0, 0, 0),
            startHeading: 0,
            lastHeading: 0,
            startedAt: 0,
            lastHintAt: 0,
            lastProgressAt: 0,
            lookingFor: "男洗手间"
        )
        for step in 1...12 {
            let hdg = step % 2 == 0 ? -10.0 : 10.0
            sweep.recordArc(to: hdg, at: Double(step) * 0.5)
        }
        XCTAssertFalse(sweep.completedFullCircle, "Back-and-forth wobble MUST NOT complete 360° sweep!")
        XCTAssertEqual(sweep.spinSign, 1, "Small wobble around 0° must default spinSign to clockwise (+1)!")

        // 3. Fast ~12ms pedestrian side-yield & close-center stop during active corridor walking!
        var walkNav = OfflineRouteCoordinator(target: restroomTarget, proactiveClueHunting: false, initialDepartureClueScan: false)
        let pw0 = feedClearNear(&walkNav, startFrame: 10, yaw: 0, x: 0, z: 0)
        let clearFact = OfflineSceneFact(
            environment: .corridorOrLobby,
            passableAisle: .center,
            corridorLayout: .straight,
            summaryZh: "前方走廊畅通"
        )
        _ = walkNav.ingestScene(clearFact, at: pw0, currentPose: pw0)
        XCTAssertNotNil(walkNav.activeStepPermit, "Clear corridor scene must issue active walking permit")

        let pw1 = pose(20, time: pw0.time + 2.0, yaw: 0, x: 0, z: -1.5)
        let sideYieldCue = walkNav.ingestFastPedestrianSighting(midX: 0.30, height: 0.40, at: pw1)
        XCTAssertNotNil(sideYieldCue)
        XCTAssertTrue(sideYieldCue?.text.contains("右") == true)
        XCTAssertEqual(sideYieldCue?.haptic, "warning")

        let pw2 = pose(21, time: pw0.time + 7.5, yaw: 0, x: 0, z: -3.0)
        let closeStopCue = walkNav.ingestFastPedestrianSighting(midX: 0.50, height: 0.62, at: pw2)
        XCTAssertNotNil(closeStopCue)
        XCTAssertEqual(closeStopCue?.kind, .emergencyStop)
        XCTAssertTrue(closeStopCue?.text.contains("停步") == true)
        XCTAssertNil(walkNav.activeStepPermit, "Close-center pedestrian must immediately pause active step permit!")
    }
}
