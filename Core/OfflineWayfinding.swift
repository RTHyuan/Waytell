import Foundation

/// Horizontal region in the upright camera image.
enum SceneRegion: String, Codable, Equatable, CaseIterable {
    case left, center, right, none

    var approximateAngle: Double? {
        switch self {
        case .left: return -32
        case .center: return 0
        case .right: return 32
        case .none: return nil
        }
    }

    var labelZh: String {
        switch self {
        case .left: return "左侧"
        case .center: return "正前方"
        case .right: return "右侧"
        case .none: return ""
        }
    }
}

enum OfflineEnvironment: String, Codable, Equatable {
    case insideRoom, corridorOrLobby, doorwayThreshold, unclear
}

enum DoorVisibility: String, Codable, Equatable {
    case openWalkable, closedDoor, glassDoor, none
}

enum CorridorShape: String, Codable, Equatable {
    case straight, forkOrJunction, turnLeft, turnRight, deadEndOrWall, unclear
}

enum PathObstacle: String, Codable, Equatable {
    case none, chairOrFurniture, person, closedNoticeOrBarrier, other
}

enum SignCueKind: String, Codable, Equatable {
    case none, doorPlaque, directionalSign, directoryOrMap, warningOrNotice, distantUnreadableSign
}

enum SignReadability: String, Codable, Equatable {
    case readable, tooFarOrAngled, none
}

/// Pictogram / visual icon recognized directly from sign pixels (handles icon-only restroom,
/// men/women/accessible distinction, elevator, exit, stairs, directory, and roadboard signs).
enum SignIconKind: String, Codable, Equatable {
    case none
    case restroomMen
    case restroomWomen
    case restroomBoth
    case restroomAccessible
    case elevator
    case stairs
    case exitSign
    case roomPlaque
    case directionalBoard
    case directoryOrMap
    case warningOrClosed
    case unreadable

    var labelZh: String {
        switch self {
        case .restroomMen: return "男洗手间"
        case .restroomWomen: return "女洗手间"
        case .restroomBoth: return "男女洗手间"
        case .restroomAccessible: return "无障碍洗手间"
        case .elevator: return "电梯"
        case .stairs: return "楼梯"
        case .exitSign: return "安全出口"
        case .roomPlaque: return "房间门牌"
        case .directionalBoard: return "方向路牌"
        case .directoryOrMap: return "楼层概览或目录牌"
        case .warningOrClosed: return "封闭或警示牌"
        case .unreadable: return "标牌"
        case .none: return ""
        }
    }

    var isRestroom: Bool {
        switch self {
        case .restroomMen, .restroomWomen, .restroomBoth, .restroomAccessible: return true
        default: return false
        }
    }
}

/// Match result produced by the focused target-aware sign & pictogram decoder.
enum TargetSignMatchStatus: String, Codable, Equatable {
    case notOnSign
    case directionalClue
    case entranceHere
    case wrongGenderRestroom
    case sharedRestroomHere
    case directoryNoArrow
    case tooBlurry
}

/// High-resolution target-aware reading of a wall sign, multi-icon directional board, or facility plaque.
struct OfflineTargetSignFact: Codable, Equatable {
    var signIcon: SignIconKind = .none
    var status: TargetSignMatchStatus = .notOnSign
    var targetArrow: SignArrow? = nil
    var arrowBothSides: Bool = false
    var region: SceneRegion = .none
    var signBox: ImageBox? = nil
    var isWideFallbackCrop: Bool = false
    var isOverheadSign: Bool = false
}

enum VisualCorridorDrift: String, Codable, Equatable {
    case centered, aimedLeft, aimedRight
}

/// Destination-agnostic visual assessment produced on-device for one camera frame.
/// Exact room numbers remain owned by Apple Vision OCR; facility pictograms & arrows use VLM vision.
struct OfflineSceneFact: Codable, Equatable {
    var environment: OfflineEnvironment = .unclear
    var doorStatus: DoorVisibility = .none
    var doorRegion: SceneRegion = .none
    var passableAisle: SceneRegion = .none
    var corridorLayout: CorridorShape = .unclear
    var visualDrift: VisualCorridorDrift = .centered
    var obstacle: PathObstacle = .none
    var obstacleRegion: SceneRegion = .none
    var stepsVisible: Bool = false
    var signKind: SignCueKind = .none
    var signRegion: SceneRegion = .none
    var signReadable: SignReadability = .none
    var signIcon: SignIconKind = .none
    var signArrow: SignArrow? = nil
    var signArrowBothSides: Bool = false
    var isBlankOrCovered: Bool = false
    var summaryZh: String = ""

    enum CodingKeys: String, CodingKey {
        case environment, doorStatus, doorRegion, passableAisle, corridorLayout, visualDrift, obstacle, obstacleRegion
        case stepsVisible, signKind, signRegion, signReadable, signIcon, signArrow, signArrowBothSides, isBlankOrCovered, summaryZh
    }

    init(environment: OfflineEnvironment = .unclear, doorStatus: DoorVisibility = .none, doorRegion: SceneRegion = .none,
         passableAisle: SceneRegion = .none, corridorLayout: CorridorShape = .unclear, visualDrift: VisualCorridorDrift = .centered,
         obstacle: PathObstacle = .none, obstacleRegion: SceneRegion = .none, stepsVisible: Bool = false, signKind: SignCueKind = .none,
         signRegion: SceneRegion = .none, signReadable: SignReadability = .none, signIcon: SignIconKind = .none,
         signArrow: SignArrow? = nil, signArrowBothSides: Bool = false, isBlankOrCovered: Bool = false, summaryZh: String = "") {
        self.environment = environment
        self.doorStatus = doorStatus
        self.doorRegion = doorRegion
        self.passableAisle = passableAisle
        self.corridorLayout = corridorLayout
        self.visualDrift = visualDrift
        self.obstacle = obstacle
        self.obstacleRegion = obstacleRegion
        self.stepsVisible = stepsVisible
        self.signKind = signKind
        self.signRegion = signRegion
        self.signReadable = signReadable
        self.signIcon = signIcon
        self.signArrow = signArrow
        self.signArrowBothSides = signArrowBothSides
        self.isBlankOrCovered = isBlankOrCovered
        self.summaryZh = summaryZh
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        environment = try c.decodeIfPresent(OfflineEnvironment.self, forKey: .environment) ?? .unclear
        doorStatus = try c.decodeIfPresent(DoorVisibility.self, forKey: .doorStatus) ?? .none
        doorRegion = try c.decodeIfPresent(SceneRegion.self, forKey: .doorRegion) ?? .none
        passableAisle = try c.decodeIfPresent(SceneRegion.self, forKey: .passableAisle) ?? .none
        corridorLayout = try c.decodeIfPresent(CorridorShape.self, forKey: .corridorLayout) ?? .unclear
        visualDrift = try c.decodeIfPresent(VisualCorridorDrift.self, forKey: .visualDrift) ?? .centered
        obstacle = try c.decodeIfPresent(PathObstacle.self, forKey: .obstacle) ?? .none
        obstacleRegion = try c.decodeIfPresent(SceneRegion.self, forKey: .obstacleRegion) ?? .none
        stepsVisible = try c.decodeIfPresent(Bool.self, forKey: .stepsVisible) ?? false
        signKind = try c.decodeIfPresent(SignCueKind.self, forKey: .signKind) ?? .none
        signRegion = try c.decodeIfPresent(SceneRegion.self, forKey: .signRegion) ?? .none
        signReadable = try c.decodeIfPresent(SignReadability.self, forKey: .signReadable) ?? .none
        signIcon = try c.decodeIfPresent(SignIconKind.self, forKey: .signIcon) ?? .none
        signArrow = try c.decodeIfPresent(SignArrow.self, forKey: .signArrow)
        signArrowBothSides = try c.decodeIfPresent(Bool.self, forKey: .signArrowBothSides) ?? false
        isBlankOrCovered = try c.decodeIfPresent(Bool.self, forKey: .isBlankOrCovered) ?? false
        summaryZh = try c.decodeIfPresent(String.self, forKey: .summaryZh) ?? ""
    }

    /// True ONLY when pixel variation check confirmed a dark/covered lens (NEVER on a bright wall!).
    var isEmpty: Bool {
        isBlankOrCovered
    }

    /// True when VLM visually confirms a wide-open, center-clear corridor straight ahead
    /// (side doors along left/right walls, far-end doors in straight hallways, and off-center bystanders do NOT break smooth straight walking!).
    var confirmsEmptyStraightCorridor: Bool {
        let sideOnlyObstacle = obstacle == .none
            || (obstacle != .closedNoticeOrBarrier && (obstacleRegion == .left || obstacleRegion == .right))
        guard environment == .corridorOrLobby,
              !blocksCenterForward,
              sideOnlyObstacle,
              !stepsVisible else {
            return false
        }
        if passableAisle == .center {
            return corridorLayout == .straight || corridorLayout == .unclear
        }
        // In a real straight hallway lined with doors on one wall, open floor may read slightly opposite the door wall.
        return corridorLayout == .straight
            && passableAisle != .none
            && doorRegion != .none
            && doorRegion != passableAisle
    }

    var hasVisibleUnreadableSign: Bool {
        signKind != .none && (signReadable == .tooFarOrAngled || signKind == .distantUnreadableSign)
    }

    var hasClosureOrWarning: Bool {
        obstacle == .closedNoticeOrBarrier || signKind == .warningOrNotice
    }

    var blocksCenterForward: Bool {
        if stepsVisible || corridorLayout == .deadEndOrWall { return true }
        if obstacle == .closedNoticeOrBarrier { return true }
        if obstacle != .none && (obstacleRegion == .center || obstacleRegion == .none) { return true }
        // A distant closed door at the far end of an explicitly straight open corridor does NOT block walking;
        // inside a room, at a doorway threshold, or when no straight center aisle exists, closed/glass center doors DO block!
        if (doorStatus == .closedDoor || doorStatus == .glassDoor) && doorRegion == .center {
            let farEndOfOpenCorridor = environment == .corridorOrLobby && passableAisle == .center && corridorLayout == .straight
            if !farEndOfOpenCorridor { return true }
        }
        if signKind == .warningOrNotice && signRegion == .center { return true }
        return false
    }

    /// Positive visual confirmation that a passable aisle or clearly open doorway continues ahead.
    var confirmsClearCenterAhead: Bool {
        guard !blocksCenterForward else { return false }
        if confirmsEmptyStraightCorridor { return true }
        return passableAisle == .center || (doorStatus == .openWalkable && doorRegion == .center)
    }

    /// Strip guessed inscriptions, framing boilerplate, and movement commands from free-form text.
    static func sanitizeSummary(_ raw: String) -> String {
        let quotes = CharacterSet(charactersIn: "“”「」『』\"")
        let sentences = raw.components(separatedBy: CharacterSet(charactersIn: "。！？\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { sentence in
                guard !sentence.isEmpty,
                      sentence.rangeOfCharacter(from: quotes) == nil,
                      !sentence.contains("写着"), !sentence.contains("写有"),
                      !sentence.contains("向前走"), !sentence.contains("迈一步"),
                      !sentence.contains("可以通行"), !sentence.contains("安全通行") else { return false }
                return true
            }
        guard var first = sentences.first else { return "" }
        // Drop English-only hallucinations or unverified room codes from VLM free-text summaries.
        let asciiLetters = first.unicodeScalars.filter { (65...90).contains($0.value) || (97...122).contains($0.value) }.count
        if asciiLetters > first.count / 2 { return "" }
        first = first.replacingOccurrences(of: #"(?<![A-Za-z0-9])[A-Z]{1,4}\d{2,4}[A-Z]?(?![A-Za-z0-9])"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: CharacterSet(charactersIn: "，,：: "))
        for prefix in ["照片显示", "照片中", "图片显示", "图片中", "画面显示", "画面中", "图中显示", "图中"] {
            if first.hasPrefix(prefix) {
                first = String(first.dropFirst(prefix.count))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "，,：: "))
            }
        }
        if first.count > 34 { first = String(first.prefix(34)) }
        return first
    }
}

/// Same-floor room number progression memory. Detects when consecutive corroborated
/// room plaques move toward, away from, or past the requested room number.
struct RoomTrail: Equatable {
    struct SeenRoom: Equatable, Codable {
        let code: String
        let prefix: String
        let number: Int
        let position: V3
        let heading: Double
        let time: Double
        let world: Int
        let session: UUID
    }

    enum Verdict: Equatable {
        case none
        case firstReference(code: String)
        case approaching(previous: String, current: String)
        case movingAway(previous: String, current: String, returnHeading: Double)
        case overshot(previous: String, current: String, returnHeading: Double)
    }

    private(set) var seen: [SeenRoom] = []
    private(set) var lastCode: String?
    private(set) var lastVerdictSummary: String?

    mutating func resetWorldCoordinates() {
        seen.removeAll()
    }

    mutating func resetAll() {
        seen.removeAll()
        lastCode = nil
        lastVerdictSummary = nil
    }

    @discardableResult
    mutating func record(_ code: String, at pose: FramePose, for target: Destination) -> Verdict {
        guard case .room(let targetCode) = target,
              let targetParts = SignParser.roomParts(targetCode),
              let parts = SignParser.roomParts(code),
              SignParser.compatibleRoomPrefix(parts.prefix, targetParts.prefix, allowUnprefixed: true),
              !SignParser.roomCodeMatchesFlexible(code, target: targetCode, allowUnprefixed: true) else { return .none }
        // For 3+ digit room numbers (e.g. SB230 = 2xx series, FB319 vs 308 = 3xx series), do not compare across
        // different hundreds-series (such as double-height lecture theatre SB102 on Level 2) which would cause false 180° U-turns!
        if targetParts.number >= 100 && (parts.number / 100 != targetParts.number / 100) {
            return .none
        }
        if parts.prefix.isEmpty != targetParts.prefix.isEmpty && (parts.number < 100 || targetParts.number < 100) {
            let digitsA = String(parts.number).count
            let digitsB = String(targetParts.number).count
            if digitsA != digitsB || digitsA < 2 { return .none }
        }

        let entry = SeenRoom(code: code, prefix: parts.prefix, number: parts.number,
                             position: pose.position, heading: pose.heading, time: pose.time,
                             world: pose.id.world, session: pose.id.session)
        lastCode = code

        // Drop observations from another AR world when computing spatial vectors.
        if let last = seen.last, last.session != pose.id.session || last.world != pose.id.world {
            seen.removeAll()
        }

        if let last = seen.last, last.code == code {
            seen[seen.count - 1] = entry
            return .none
        }

        // Look up the latest prior room plaque at least 0.45m away BEFORE appending `entry`,
        // so walking past closely spaced doors never overwrites the spatial reference anchor!
        let previous = seen.reversed().first { pose.position.groundDistance($0.position) >= 0.45 }
        let hadAnyPrior = !seen.isEmpty
        seen.append(entry)
        if seen.count > 12 { seen.removeFirst() }

        guard let previous else {
            if !hadAnyPrior {
                lastVerdictSummary = "首参考:\(code)"
                return .firstReference(code: code)
            }
            return .firstReference(code: code)
        }

        let prevDist = abs(previous.number - targetParts.number)
        let currDist = abs(parts.number - targetParts.number)
        let backVector = previous.position - pose.position
        let returnHeading = turnAngle(backVector.heading)

        // Detect overshoot: target number lies strictly between previous and current room numbers.
        let crossedTarget = (previous.number < targetParts.number && parts.number > targetParts.number)
            || (previous.number > targetParts.number && parts.number < targetParts.number)
        if crossedTarget {
            lastVerdictSummary = "越过目标:\(previous.code)->\(code)"
            return .overshot(previous: previous.code, current: code, returnHeading: returnHeading)
        }
        if currDist > prevDist {
            lastVerdictSummary = "远离目标:\(previous.code)->\(code)"
            return .movingAway(previous: previous.code, current: code, returnHeading: returnHeading)
        }
        if currDist < prevDist {
            lastVerdictSummary = "靠近目标:\(previous.code)->\(code)"
            return .approaching(previous: previous.code, current: code)
        }
        return .none
    }
}

/// Tracks what has been observed around the current standing position to avoid looping
/// generic "look around" prompts and to stop honestly when no wayfinding clues exist.
struct StationClueTracker: Equatable {
    private(set) var station: V3?
    private(set) var world: FrameID?
    private(set) var entryHeading: Double?
    private(set) var scannedOctants: Set<Int> = []
    private(set) var scannedQuadrants: Set<Int> = []
    private(set) var observationsAtStation = 0
    private(set) var seenWallsOrDeadEnd = false
    private(set) var seenClosedDoors = false
    private(set) var seenFurniture = false
    private(set) var seenStairs = false
    private(set) var seenRestriction = false
    private(set) var seenUnreadableSign = false
    private(set) var seenForkWithoutClue = false
    private(set) var signApproachSteps = 0
    private(set) var closedDoorApproachSteps = 0
    private(set) var lastPromptedOctant: Int?
    private(set) var honestStopDelivered = false

    static func octant(for heading: Double) -> Int {
        let normalized = (heading.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return Int((normalized / 45.0).rounded()) % 8
    }

    /// 4 cardinal quadrants (0=front [-45,45), 1=right [45,135), 2=back [135,225), 3=left [225,315))
    /// so exhausting a station requires genuinely scanning all 4 sides (~360°), not oscillating in one half.
    static func quadrant(for heading: Double) -> Int {
        let normalized = (heading.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return Int(((normalized + 45.0) / 90.0).rounded(.down)) % 4
    }

    mutating func resetForNewStation(at pose: FramePose? = nil) {
        self = Self()
        station = pose?.position
        world = pose?.id
        entryHeading = pose?.heading
    }

    mutating func resetSignApproach() {
        signApproachSteps = 0
    }

    mutating func noteReadableClue() {
        honestStopDelivered = false
        seenForkWithoutClue = false
        signApproachSteps = 0
        scannedQuadrants.removeAll()
        scannedOctants.removeAll()
    }

    mutating func noteSignApproachStep() {
        signApproachSteps += 1
    }

    mutating func noteClosedDoorApproachStep() {
        closedDoorApproachSteps += 1
    }

    mutating func resetClosedDoorApproach() {
        closedDoorApproachSteps = 0
    }

    mutating func syncStation(_ pose: FramePose) {
        guard pose.normal else { return }
        if world?.sameWorld(pose.id) != true {
            resetForNewStation(at: pose)
            return
        }
        if let origin = station, origin.groundDistance(pose.position) > 0.65 {
            resetForNewStation(at: pose)
        } else if station == nil {
            station = pose.position
            world = pose.id
            entryHeading = pose.heading
        }
    }

    mutating func recordObservation(_ scene: OfflineSceneFact, at pose: FramePose, hadReadableRouteClue: Bool) {
        syncStation(pose)
        guard pose.normal else { return }
        scannedOctants.insert(Self.octant(for: pose.heading))
        scannedQuadrants.insert(Self.quadrant(for: pose.heading))
        observationsAtStation += 1
        if hadReadableRouteClue {
            honestStopDelivered = false
            seenForkWithoutClue = false
            signApproachSteps = 0
            return
        }
        if scene.corridorLayout == .deadEndOrWall { seenWallsOrDeadEnd = true }
        if scene.doorStatus == .closedDoor || scene.doorStatus == .glassDoor { seenClosedDoors = true }
        if scene.obstacle == .chairOrFurniture { seenFurniture = true }
        if scene.stepsVisible { seenStairs = true }
        if scene.hasClosureOrWarning { seenRestriction = true }
        if scene.hasVisibleUnreadableSign { seenUnreadableSign = true }
        if scene.corridorLayout == .forkOrJunction { seenForkWithoutClue = true }
    }

    var isExhausted: Bool {
        if scannedQuadrants.count >= 4 { return true }
        if seenForkWithoutClue && scannedQuadrants.count >= 3 { return true }
        if observationsAtStation >= 8 && scannedQuadrants.count >= 3 { return true }
        return false
    }

    mutating func nextUnscannedDirection(from heading: Double) -> (angle: Double, instructionZh: String)? {
        let baseOctant = Self.octant(for: entryHeading ?? heading)
        // Anchor scan order to the arrival heading at this junction so checking Right (+90°) then Left (-90°)
        // genuinely scans BOTH side branches instead of accidentally turning 180° back down the entry corridor!
        let preferredOctantOffsets = [2, -2, 1, -1, 3, -3, 4]
        for delta in preferredOctantOffsets {
            let candidate = (baseOctant + delta + 8) % 8
            guard !scannedOctants.contains(candidate), candidate != lastPromptedOctant else { continue }
            let targetHeading = Double(candidate) * 45.0
            let neededAngle = turnAngle(targetHeading - heading)
            guard abs(neededAngle) >= 22 else { continue }
            lastPromptedOctant = candidate
            let phrase: String
            if abs(neededAngle) >= 135 {
                phrase = "慢慢掉头转向另一侧"
            } else if neededAngle > 0 {
                phrase = "慢慢向右转"
            } else {
                phrase = "慢慢向左转"
            }
            return (neededAngle, phrase)
        }
        return nil
    }

    mutating func markHonestStopDelivered() {
        honestStopDelivered = true
    }

    func honestStopExplanation(for target: Destination, insideRoom: Bool) -> String {
        var saw: [String] = []
        if seenForkWithoutClue { saw.append("岔路口") }
        if seenClosedDoors { saw.append("关着的门") }
        if seenFurniture { saw.append("桌椅障碍") }
        if seenWallsOrDeadEnd { saw.append("墙面或尽头") }
        if seenRestriction { saw.append("封闭或限制提示") }
        if seenStairs { saw.append("台阶") }
        if seenUnreadableSign { saw.append("看不清的标牌") }

        let observedText = saw.isEmpty ? "当前周围环境" : saw.prefix(3).joined(separator: "和")
        let goal = target.text
        if insideRoom {
            return "停！未找到出口，只识别到\(observedText)，请向身边人求助。"
        }
        if seenForkWithoutClue {
            return "停！岔路口未找到「\(goal)」路牌，请向身边人询问。"
        }
        if seenUnreadableSign {
            return "停！标牌太模糊且无「\(goal)」线索，请向身边人求助。"
        }
        return "停！未找到「\(goal)」线索（周边为\(observedText)），请向身边人求助。"
    }
}

/// Lightweight motion detector for single-step completion, rotation tracking, and settled-frame gating.
struct OfflineStepMotion: Equatable {
    private var samples: [FramePose] = []
    private(set) var moving = false
    private(set) var turning = false
    private(set) var settled = true
    private(set) var yawRateDegPerSec: Double = 0
    var steadyForVision: Bool { !moving && !turning && settled }
    /// Slow smooth panning during a 360° "环绕四周" sweep produces usable snapshots for VLM.
    var acceptableForSweepVision: Bool { !moving && yawRateDegPerSec <= 48.0 }

    mutating func reset() {
        samples.removeAll()
        moving = false
        turning = false
        settled = true
        yawRateDegPerSec = 0
    }

    mutating func sample(_ p: FramePose) {
        guard p.normal else { reset(); return }
        if let last = samples.last {
            if !p.id.sameWorld(last.id) || p.time - last.time > 0.65 { reset() }
            else if p.time <= last.time || p.id.frame <= last.id.frame { return }
        }
        samples.append(p)
        samples.removeAll { p.time - $0.time > 0.60 }
        let window = samples.filter { p.time - $0.time <= 0.42 }
        guard window.count >= 3, let first = window.first, p.time - first.time >= 0.18 else {
            moving = false
            turning = false
            settled = true
            yawRateDegPerSec = 0
            return
        }
        let dt = max(0.18, p.time - first.time)
        let span = first.position.groundDistance(p.position)
        let legs = zip(window, window.dropFirst()).map { $0.position.groundDistance($1.position) }
        let path = legs.reduce(0, +)
        let maxYawSpan = window.map { abs(turnAngle($0.heading - first.heading)) }.max() ?? 0
        yawRateDegPerSec = abs(turnAngle(p.heading - first.heading)) / dt
        turning = maxYawSpan >= 10.0
        moving = !turning && span >= 0.12 && span >= 0.72 * path
        settled = window.count >= 3
            && p.time - first.time >= 0.25
            && !turning
            && window.allSatisfy { $0.position.groundDistance(p.position) <= 0.075 }
    }
}

struct OfflineStepPermit: Equatable, Codable {
    enum Status: String, Codable { case active, moving, completed, revoked, expired }
    enum Pace: String, Codable { case singleCautiousStep, continuousCorridor }
    let id: UUID
    let originPose: FramePose
    var corridorOriginPose: FramePose
    var leaseOriginPose: FramePose
    var targetHeading: Double
    var wallAxisLocked: Bool = false
    var sceneTime: Double
    var spokenAt: Double
    var leaseRenewedAt: Double
    var startedMovingAt: Double?
    var pace: Pace = .singleCautiousStep
    var status: Status = .active
}

enum StepRevocationReason: String, Equatable, Codable {
    case person, drop, obstacle, stairs, restriction, trackingLost, turnedAway, leftStrip, stepCompleted, stepLimitReached, expired, paused, targetChanged
}

enum MonocularStepReadiness: Equatable {
    case ready
    case moving
    case activeStepInProgress
    case trackingUnavailable
    case pitchOutOfRange(Double)
    case misaligned(Double)
    case hazard(FrontHazard)
    case restricted
    case needFreshNearField
    case needFreshScene
    case sceneBlocked(String)
}

/// Enforces fresh visual re-verification and instant revocation on monocular devices (iPhone Air).
struct WalkingDriftCorrection: Equatable {
    enum Kind: String { case veerRight, veerLeft, lateralRight, lateralLeft, nearLeftWall, nearRightWall, nearLeftObstacle, nearRightObstacle, alignedStraight }
    let kind: Kind
    let degrees: Int
}

/// Supports BOTH single cautious steps (closed doors / rooms / approaching signs) AND smooth
/// continuous walking in wide-open straight corridors with rolling live VLM lease renewal
/// and real-time heading/lane/wall/side-door drift correction + instant "正了，保持直走！" confirmation.
struct MonocularStepGate {
    private(set) var stepBarrier: Double = -.infinity
    private(set) var activePermit: OfflineStepPermit?
    private(set) var motion = OfflineStepMotion()
    private var recentNear: [NearField] = []
    private var lastPose: FramePose?
    private var monocularObstacleStreak = 0
    private var monocularDropStreak = 0
    private var frontPlaneBlockStreak = 0
    private(set) var approachingWallStreak = 0
    private(set) var approachingWallVisualStreak = 0
    private var smoothedVisualWallStop: (dist: Double, time: Double)? = nil
    private var leftWallStreak = 0
    private var rightWallStreak = 0
    private var leftObstacleStreak = 0
    private var rightObstacleStreak = 0
    private var wallHeadingCandidate: Double?
    private var wallHeadingStreak = 0
    private var driftSign = 0
    private var driftStartedAt: Double?
    private var lastDriftCorrectionAt: Double = -.infinity
    private var lastLateralCorrectionAt: Double = -.infinity
    private var awaitingStraightConfirm = false
    private var awaitingStraightSince: Double = -.infinity
    private var awaitingPeakAbsYaw: Double = 0
    private var alignedSince: Double?
    private(set) var lastRevocationDriftSign = 0
    private(set) var lastRevocationYawDiff: Double = 0

    var isMoving: Bool { motion.moving }

    mutating func noteDriftAlertIssued(at time: Double, currentYawDrift: Double) {
        awaitingStraightConfirm = true
        awaitingStraightSince = time
        awaitingPeakAbsYaw = max(awaitingPeakAbsYaw, abs(currentYawDrift))
        alignedSince = nil
    }

    mutating func invalidate(at time: Double, reason: StepRevocationReason) -> OfflineStepPermit? {
        stepBarrier = max(stepBarrier, time)
        driftSign = 0
        driftStartedAt = nil
        leftWallStreak = 0
        rightWallStreak = 0
        leftObstacleStreak = 0
        rightObstacleStreak = 0
        resetHazardStreaks()
        wallHeadingCandidate = nil
        wallHeadingStreak = 0
        awaitingStraightConfirm = false
        awaitingPeakAbsYaw = 0
        alignedSince = nil
        guard var permit = activePermit else { return nil }
        permit.status = reason == .stepCompleted ? .completed : (reason == .expired ? .expired : .revoked)
        activePermit = nil
        return permit
    }

    mutating func resetHazardStreaks() {
        monocularObstacleStreak = 0
        monocularDropStreak = 0
        frontPlaneBlockStreak = 0
        approachingWallStreak = 0
        approachingWallVisualStreak = 0
        smoothedVisualWallStop = nil
    }

    /// Hysteresis-smoothed upcoming front-wall distance (`<= 6.80m`) for the AR floor stop bar so single-frame
    /// ARKit plane/feature jitter NEVER causes the transverse stop line to blink on/off!
    func stableVisualWallStopMeters(at pose: FramePose) -> Double? {
        guard let last = smoothedVisualWallStop,
              pose.time - last.time <= 1.25,
              (0.95...6.80).contains(last.dist) else { return nil }
        return last.dist
    }

    mutating func renewContinuousPermit(at pose: FramePose, sceneTime: Double) {
        guard var permit = activePermit, permit.pace == .continuousCorridor else { return }
        permit.leaseOriginPose = pose
        // NEVER chase a crooked walk by overwriting `targetHeading`! Keep the straight corridor axis locked;
        // only explicit visual corridor-axis correction (`nudgeCorridorHeading`) adjusts the locked axis.
        permit.leaseRenewedAt = pose.time
        permit.spokenAt = pose.time
        permit.sceneTime = sceneTime
        activePermit = permit
    }

    mutating func upgradeToContinuousCorridor(at pose: FramePose, sceneTime: Double) {
        guard var permit = activePermit, permit.pace == .singleCautiousStep, pose.normal else { return }
        permit.pace = .continuousCorridor
        permit.corridorOriginPose = pose
        permit.leaseOriginPose = pose
        permit.targetHeading = pose.heading
        permit.leaseRenewedAt = pose.time
        permit.spokenAt = pose.time
        permit.sceneTime = sceneTime
        activePermit = permit
    }

    /// Shift the locked corridor axis only when visual VLM (`straightAimedLeft`/`Right`) proves
    /// the true physical corridor axis is offset from the user's initial heading.
    mutating func nudgeCorridorHeading(by deltaDegrees: Double, anchorPose: FramePose? = nil) {
        guard var permit = activePermit, permit.pace == .continuousCorridor else { return }
        let clamped = max(-14.0, min(14.0, deltaDegrees))
        permit.targetHeading = turnAngle(permit.targetHeading + clamped)
        if let anchorPose { permit.corridorOriginPose = anchorPose }
        activePermit = permit
    }

    mutating func worldReset(at time: Double) {
        stepBarrier = time
        activePermit = nil
        motion.reset()
        recentNear.removeAll()
        lastPose = nil
        monocularObstacleStreak = 0
        monocularDropStreak = 0
        leftWallStreak = 0
        rightWallStreak = 0
        leftObstacleStreak = 0
        rightObstacleStreak = 0
        frontPlaneBlockStreak = 0
        approachingWallStreak = 0
        approachingWallVisualStreak = 0
        smoothedVisualWallStop = nil
        wallHeadingCandidate = nil
        wallHeadingStreak = 0
        driftSign = 0
        driftStartedAt = nil
        awaitingStraightConfirm = false
        awaitingPeakAbsYaw = 0
        alignedSince = nil
        lastRevocationDriftSign = 0
        lastRevocationYawDiff = 0
    }

    var latestLeftWallMeters: Double? { recentNear.last?.leftWallMeters }
    var latestRightWallMeters: Double? { recentNear.last?.rightWallMeters }
    var latestLeftSideObstacleMeters: Double? { recentNear.last?.leftSideObstacleMeters }
    var latestRightSideObstacleMeters: Double? { recentNear.last?.rightSideObstacleMeters }
    var latestApproachingWallMeters: Double? { recentNear.last?.approachingFrontWallMeters }
    var latestFrontBlockingPlaneMeters: Double? { recentNear.last?.frontBlockingPlaneMeters }
    var latestOpenForwardDepthMeters: Double? { recentNear.last?.openForwardDepthMeters }
    var latestCorridorWallHeading: Double? { recentNear.last?.corridorWallHeading }
    var latestHasDepthMap: Bool { recentNear.last?.hasDepthMap ?? false }
    var latestPreferredDetourSide: SceneRegion { recentNear.last?.preferredDetourSide ?? .none }
    var latestFloorY: Double? { recentNear.reversed().compactMap(\.floorY).first }
    var latestFloorYEntry: (y: Double, time: Double)? {
        recentNear.reversed().compactMap { f in f.floorY.map { ($0, f.pose.time) } }.first
    }

    /// Resolve the clearest immediate 3D obstacle-detour side (`.left` or `.right`) from recent `NearField` frames.
    func openDetourSide(at pose: FramePose) -> SceneRegion {
        let fresh = recentNear.filter { $0.pose.id.sameWorld(pose.id) && (0...1.5).contains(pose.time - $0.pose.time) }
        guard let latest = fresh.last else { return .none }
        if latest.preferredDetourSide != .none { return latest.preferredDetourSide }
        let leftFree = latest.sectors.filter { $0.angle < 0 && $0.state == .free }.count
        let rightFree = latest.sectors.filter { $0.angle > 0 && $0.state == .free }.count
        if leftFree > rightFree { return .left }
        if rightFree > leftFree { return .right }
        let lRoom = min(latest.leftWallMeters ?? 2.4, latest.leftSideObstacleMeters ?? 2.4)
        let rRoom = min(latest.rightWallMeters ?? 2.4, latest.rightSideObstacleMeters ?? 2.4)
        if lRoom >= rRoom + 0.35 { return .left }
        if rRoom >= lRoom + 0.35 { return .right }
        return .none
    }

    /// Lock the corridor walking axis onto the true physical flanking wall heading from ARKit `.vertical` planes
    /// (works monocularly on iPhone Air without LiDAR, catching crooked walking even from `t = 0`!).
    /// Strictly rejects angled open door leaves / pillars (`> 12°` off walking heading) so a side doorway NEVER
    /// twists the user `22°` into the corridor wall (`184525` t=327s!).
    @discardableResult
    mutating func updateCorridorWallAlignment(from field: NearField) -> Double? {
        guard var permit = activePermit, permit.pace == .continuousCorridor, field.pose.normal else {
            wallHeadingCandidate = nil; wallHeadingStreak = 0; return nil
        }
        guard let wallH = field.corridorWallHeading, abs(turnAngle(wallH - permit.targetHeading)) <= 16.0 else {
            wallHeadingCandidate = nil; wallHeadingStreak = 0; return nil
        }
        if let prev = wallHeadingCandidate, abs(turnAngle(wallH - prev)) <= 5.0 {
            wallHeadingStreak += 1
            wallHeadingCandidate = turnAngle(prev + turnAngle(wallH - prev) * 0.35)
        } else {
            wallHeadingCandidate = wallH
            wallHeadingStreak = 1
        }
        let hasParallelPair = field.leftWallMeters != nil && field.rightWallMeters != nil
        let requiredStreak = hasParallelPair ? 3 : 5
        guard wallHeadingStreak >= requiredStreak, let locked = wallHeadingCandidate else { return nil }
        let diff = turnAngle(locked - permit.targetHeading)
        if !permit.wallAxisLocked {
            permit.wallAxisLocked = true
            permit.targetHeading = locked
            permit.corridorOriginPose = field.pose
            activePermit = permit
            return locked
        } else if abs(diff) >= 2.0 && abs(diff) <= 8.0 {
            permit.targetHeading = turnAngle(permit.targetHeading + diff * 0.35)
            activePermit = permit
            return permit.targetHeading
        }
        return nil
    }

    /// Live real-time steering correction while walking continuously straight down a corridor.
    /// Measures true heading skew (`yawDrift`) against the corridor axis (never false-alarming on arbitrary old
    /// `corridorOriginPose` lateral coordinates!) and confirms immediately with "正了，直走！" once straightened.
    mutating func evaluateWalkingDrift(at p: FramePose) -> WalkingDriftCorrection? {
        guard let permit = activePermit, permit.pace == .continuousCorridor, p.normal else {
            driftSign = 0; driftStartedAt = nil; alignedSince = nil; return nil
        }
        let a = permit.targetHeading * .pi / 180
        let deltaFromOrigin = p.position - permit.originPose.position
        let totalForward = deltaFromOrigin.x * sin(a) - deltaFromOrigin.z * cos(a)
        let deltaCorridor = p.position - permit.corridorOriginPose.position
        let lateral = deltaCorridor.x * cos(a) + deltaCorridor.z * sin(a)
        let yawDrift = turnAngle(p.heading - permit.targetHeading)

        if awaitingStraightConfirm {
            awaitingPeakAbsYaw = max(awaitingPeakAbsYaw, abs(yawDrift))
            if abs(yawDrift) <= 4.2 && awaitingPeakAbsYaw >= 6.0 && p.time - awaitingStraightSince >= 0.30 {
                if alignedSince == nil { alignedSince = p.time }
                if let since = alignedSince, p.time - since >= 0.18 {
                    awaitingStraightConfirm = false
                    awaitingPeakAbsYaw = 0
                    alignedSince = nil
                    driftSign = 0
                    driftStartedAt = nil
                    return WalkingDriftCorrection(kind: .alignedStraight, degrees: 0)
                }
            } else {
                alignedSince = nil
            }
        }

        guard permit.wallAxisLocked || totalForward >= 0.30 || permit.startedMovingAt != nil else { return nil }

        // Require true heading skew (`>= 10.0°`, or `>= 8.0°` sustained while actually drifting laterally `>= 0.24m`),
        // NEVER firing bogus standalone `lateralLeft/Right` alerts when walking straight down a hallway!
        if abs(yawDrift) >= 10.0 || (abs(yawDrift) >= 8.0 && abs(lateral) >= 0.24) {
            let sign = yawDrift > 0 ? 1 : -1
            if driftSign != sign {
                driftSign = sign
                driftStartedAt = p.time
            }
            let sustained = driftStartedAt.map { p.time - $0 >= 0.28 } ?? false
            if sustained, p.time - lastDriftCorrectionAt >= 3.2 {
                lastDriftCorrectionAt = p.time
                noteDriftAlertIssued(at: p.time, currentYawDrift: yawDrift)
                return WalkingDriftCorrection(kind: sign > 0 ? .veerRight : .veerLeft, degrees: Int(abs(yawDrift).rounded()))
            }
            return nil
        }
        driftSign = 0
        driftStartedAt = nil
        return nil
    }

    /// 5Hz near-field & ARKit vertical-wall / protruding side-door proximity nudge while walking straight in a corridor.
    /// Defers to heading-skew correction whenever the user is already angled >= 8.5° so crooked walking ("走歪了")
    /// is never misreported as "靠墙近"!
    mutating func evaluateSideWallDrift(in field: NearField) -> WalkingDriftCorrection? {
        guard let permit = activePermit, permit.pace == .continuousCorridor, field.pose.normal else {
            leftWallStreak = 0; rightWallStreak = 0; leftObstacleStreak = 0; rightObstacleStreak = 0; return nil
        }
        let a = permit.targetHeading * .pi / 180
        let deltaFromOrigin = field.pose.position - permit.originPose.position
        let totalForward = deltaFromOrigin.x * sin(a) - deltaFromOrigin.z * cos(a)
        guard permit.wallAxisLocked || permit.startedMovingAt != nil || totalForward >= 0.30 else {
            leftWallStreak = 0; rightWallStreak = 0; leftObstacleStreak = 0; rightObstacleStreak = 0; return nil
        }
        let curYaw = turnAngle(field.pose.heading - permit.targetHeading)
        // If heading is already skewed >= 8.5° ("走歪了"), let heading correction speak ("向左微调"/"向右微调")
        // instead of misreporting side-wall proximity!
        guard abs(curYaw) < 8.5 else {
            leftWallStreak = 0; rightWallStreak = 0; leftObstacleStreak = 0; rightObstacleStreak = 0
            return nil
        }
        // Protruding side door leaves, doorframes, X-banners, and corridor pillars (<= 0.60m laterally):
        let obsLeftClose = field.leftSideObstacleMeters.map { $0 <= 0.60 } ?? false
        let obsRightClose = field.rightSideObstacleMeters.map { $0 <= 0.60 } ?? false
        let leftIsObstacleNotWall = obsLeftClose && (field.leftWallMeters == nil || (field.leftSideObstacleMeters ?? 9) < (field.leftWallMeters ?? 9) - 0.14)
        let rightIsObstacleNotWall = obsRightClose && (field.rightWallMeters == nil || (field.rightSideObstacleMeters ?? 9) < (field.rightWallMeters ?? 9) - 0.14)
        leftObstacleStreak = (leftIsObstacleNotWall && !rightIsObstacleNotWall) ? (leftObstacleStreak + 1) : 0
        rightObstacleStreak = (rightIsObstacleNotWall && !leftIsObstacleNotWall) ? (rightObstacleStreak + 1) : 0
        if leftObstacleStreak >= 2, field.pose.time - lastDriftCorrectionAt >= 3.5 {
            lastDriftCorrectionAt = field.pose.time
            leftObstacleStreak = 0
            noteDriftAlertIssued(at: field.pose.time, currentYawDrift: curYaw)
            return WalkingDriftCorrection(kind: .nearLeftObstacle, degrees: 0)
        }
        if rightObstacleStreak >= 2, field.pose.time - lastDriftCorrectionAt >= 3.5 {
            lastDriftCorrectionAt = field.pose.time
            rightObstacleStreak = 0
            noteDriftAlertIssued(at: field.pose.time, currentYawDrift: curYaw)
            return WalkingDriftCorrection(kind: .nearRightObstacle, degrees: 0)
        }

        let planeLeftClose = field.leftWallMeters.map { $0 <= 0.56 } ?? false
        let planeRightClose = field.rightWallMeters.map { $0 <= 0.56 } ?? false
        let asymLeft = (field.leftWallMeters ?? 9) <= 0.60 && (field.rightWallMeters ?? 0) >= (field.leftWallMeters ?? 0) + 0.70
        let asymRight = (field.rightWallMeters ?? 9) <= 0.60 && (field.leftWallMeters ?? 0) >= (field.rightWallMeters ?? 0) + 0.70
        let sectorLeftClose = field.hasDepthMap && field.sectors.contains { ($0.angle == -30 || $0.angle == -15) && $0.state == .occupied && ($0.nearest.map { $0 <= 0.58 } ?? false) }
        let sectorRightClose = field.hasDepthMap && field.sectors.contains { ($0.angle == 15 || $0.angle == 30) && $0.state == .occupied && ($0.nearest.map { $0 <= 0.58 } ?? false) }
        let leftClose = planeLeftClose || asymLeft || sectorLeftClose
        let rightClose = planeRightClose || asymRight || sectorRightClose
        leftWallStreak = (leftClose && !rightClose) ? (leftWallStreak + 1) : 0
        rightWallStreak = (rightClose && !leftClose) ? (rightWallStreak + 1) : 0
        let needed = field.hasDepthMap ? 2 : 3
        if leftWallStreak >= needed, field.pose.time - lastDriftCorrectionAt >= 4.0 {
            lastDriftCorrectionAt = field.pose.time
            leftWallStreak = 0
            noteDriftAlertIssued(at: field.pose.time, currentYawDrift: curYaw)
            return WalkingDriftCorrection(kind: .nearLeftWall, degrees: 0)
        }
        if rightWallStreak >= needed, field.pose.time - lastDriftCorrectionAt >= 4.0 {
            lastDriftCorrectionAt = field.pose.time
            rightWallStreak = 0
            noteDriftAlertIssued(at: field.pose.time, currentYawDrift: curYaw)
            return WalkingDriftCorrection(kind: .nearRightWall, degrees: 0)
        }
        return nil
    }

    /// Update motion and check whether an in-flight step/walk must be revoked or completed.
    mutating func samplePose(_ p: FramePose) -> StepRevocationReason? {
        if let prev = lastPose, !prev.id.sameWorld(p.id) {
            let hadPermit = activePermit != nil
            worldReset(at: p.time)
            lastPose = p
            return hadPermit ? .trackingLost : nil
        }
        lastPose = p
        motion.sample(p)

        guard var permit = activePermit else { return nil }
        if !p.normal {
            lastRevocationDriftSign = 0
            lastRevocationYawDiff = 0
            _ = invalidate(at: p.time, reason: .trackingLost)
            return .trackingLost
        }
        let yawDiff = turnAngle(p.heading - permit.targetHeading)
        let yawLimit: Double = permit.pace == .continuousCorridor ? 28 : 20
        if abs(yawDiff) > yawLimit {
            lastRevocationDriftSign = yawDiff > 0 ? 1 : -1
            lastRevocationYawDiff = yawDiff
            _ = invalidate(at: p.time, reason: .turnedAway)
            return .turnedAway
        }
        let a = permit.targetHeading * .pi / 180
        let delta = p.position - permit.leaseOriginPose.position
        let forward = delta.x * sin(a) - delta.z * cos(a)
        let lateral = delta.x * cos(a) + delta.z * sin(a)

        let lateralLimit: Double = permit.pace == .continuousCorridor ? 1.50 : 0.32
        let backwardLimit: Double = permit.pace == .continuousCorridor ? -0.65 : -0.25
        if forward < backwardLimit || abs(lateral) > lateralLimit {
            lastRevocationDriftSign = abs(lateral) > lateralLimit ? (lateral > 0 ? 1 : -1) : 0
            lastRevocationYawDiff = yawDiff
            _ = invalidate(at: p.time, reason: .leftStrip)
            return .leftStrip
        }
        let distanceLimit: Double = permit.pace == .continuousCorridor ? 20.00 : 1.10
        if forward >= distanceLimit {
            _ = invalidate(at: p.time, reason: .stepLimitReached)
            return .stepLimitReached
        }
        if permit.startedMovingAt == nil {
            if motion.moving && forward >= 0.11 {
                permit.startedMovingAt = p.time
                permit.status = .moving
                activePermit = permit
            } else if p.time - permit.spokenAt > 9.5 {
                _ = invalidate(at: p.time, reason: .expired)
                return .expired
            }
        } else if let started = permit.startedMovingAt {
            // Single cautious steps stop once settled; continuous corridor walks keep flowing smoothly!
            if permit.pace == .singleCautiousStep,
               p.time - started >= 0.30 && motion.settled && forward >= 0.16 {
                _ = invalidate(at: p.time, reason: .stepCompleted)
                return .stepCompleted
            }
            let leaseTimeout: Double = permit.pace == .continuousCorridor ? 18.0 : 4.2
            if p.time - permit.leaseRenewedAt > leaseTimeout {
                _ = invalidate(at: p.time, reason: .expired)
                return .expired
            }
        }
        return nil
    }

    /// Ingest a fresh near-field frame (~4.5–10 Hz) and detect genuine front hazards.
    /// Suppresses single-point monocular ARKit floor reflections on visually verified empty corridors.
    mutating func sampleNear(_ field: NearField, visuallyEmptyCorridor: Bool = false, approachingClosedDoor: Bool = false) -> FrontHazard? {
        if let prev = recentNear.last, !prev.pose.id.sameWorld(field.pose.id) {
            recentNear.removeAll()
            monocularObstacleStreak = 0
            monocularDropStreak = 0
            frontPlaneBlockStreak = 0
            approachingWallStreak = 0
            approachingWallVisualStreak = 0
            smoothedVisualWallStop = nil
        }
        recentNear.removeAll { field.pose.time - $0.pose.time > 1.05 || $0.pose.id.frame >= field.pose.id.frame }
        recentNear.append(field)
        if recentNear.count > 5 { recentNear.removeFirst() }

        let planeBlocked = field.frontBlockingPlaneMeters.map { $0 >= 0.28 && $0 <= 1.25 } ?? false
        frontPlaneBlockStreak = planeBlocked ? (frontPlaneBlockStreak + 1) : 0
        let approachingWall = field.approachingFrontWallMeters.map { $0 <= 2.45 } ?? false
        approachingWallStreak = approachingWall ? (approachingWallStreak + 1) : 0
        if let wallM = field.approachingFrontWallMeters, (0.95...6.80).contains(wallM) {
            approachingWallVisualStreak += 1
            if approachingWallVisualStreak >= 2 || wallM <= 3.10 {
                let smoothDist: Double
                if let prev = smoothedVisualWallStop, field.pose.time - prev.time <= 1.5 {
                    smoothDist = prev.dist * 0.65 + wallM * 0.35
                } else {
                    smoothDist = wallM
                }
                smoothedVisualWallStop = (smoothDist, field.pose.time)
            }
        } else {
            approachingWallVisualStreak = 0
        }

        let center = field.sectors.first(where: { $0.angle == 0 })
        if !field.hasDepthMap {
            // Reject physically impossible < 0.30m monocular lens/noise outliers and suppress raw feature-point
            // streaks while actively rotating in place (monocular triangulation spikes heavily during yaw turns!).
            let rawCloseOcc = !motion.turning
                && center?.state == .occupied
                && (center?.nearest.map { $0 >= 0.30 && $0 <= 0.78 } ?? false)
            monocularObstacleStreak = rawCloseOcc ? (monocularObstacleStreak + 1) : 0
            monocularDropStreak = 0
        } else {
            monocularObstacleStreak = 0
            monocularDropStreak = 0
        }

        let hazard = frontHazard(in: field, visuallyEmptyCorridor: visuallyEmptyCorridor, approachingClosedDoor: approachingClosedDoor)
        if let hazard, activePermit != nil {
            let reason: StepRevocationReason = hazard == .person ? .person : (hazard == .drop ? .drop : .obstacle)
            _ = invalidate(at: field.pose.time, reason: reason)
        }
        return hazard
    }

    enum PersonAvoidance: Equatable {
        case keepLeft
        case keepRight
        case stopAndWait
    }

    /// Classify nearby foreground people into passable sidestep (`.keepLeft` / `.keepRight`) vs truly blocking (`.stopAndWait`).
    /// Distant lounge/hallway bystanders (`height < 0.24` or `bottom < 0.48`) are ignored completely so open corridors never freeze.
    func evaluatePersonAvoidance(in field: NearField) -> PersonAvoidance? {
        guard field.pose.normal else { return nil }
        let nearbyPeople = field.hazards.filter { sighting in
            guard sighting.kind == .person,
                  sighting.confidence >= 0.62,
                  (sighting.box.bottom - sighting.box.top) >= 0.24,
                  sighting.box.bottom >= 0.48 else { return false }
            return true
        }
        guard !nearbyPeople.isEmpty else { return nil }

        // Evaluate the closest (tallest) foreground person first.
        let closest = nearbyPeople.max(by: { ($0.box.bottom - $0.box.top) < ($1.box.bottom - $1.box.top) })!
        let box = closest.box
        let height = box.bottom - box.top
        let cx = box.center.0
        let leftClear = box.left
        let rightClear = 1.0 - box.right

        // Very close person right in the center path (filling >= 48% height and overlapping center) -> pause briefly.
        if height >= 0.48 && box.left < 0.56 && box.right > 0.44 && closest.confidence >= 0.72 {
            return .stopAndWait
        }
        // Person clearly on the left side with ample room on the right -> slow down & keep right!
        if box.right < 0.60 && cx < 0.46 && rightClear >= 0.34 {
            return .keepRight
        }
        // Person clearly on the right side with ample room on the left -> slow down & keep left!
        if box.left > 0.40 && cx > 0.54 && leftClear >= 0.34 {
            return .keepLeft
        }
        // Moderate-distance person near center yet clearly passable on one wide side -> slow down & sidestep!
        if height < 0.44 && max(leftClear, rightClear) >= 0.30 {
            return rightClear >= leftClear ? .keepRight : .keepLeft
        }
        // Otherwise only hard-stop if they intersect the center walking strip with strong confidence.
        if closest.confidence >= 0.72 && height >= 0.28 && box.bottom >= 0.56 && field.pose.stripIntersects(box, at: 0) {
            return .stopAndWait
        }
        return nil
    }

    /// Cross-check whether Apple Vision's real-time human detector (`VNDetectHumanRectanglesRequest`) saw ANY foreground
    /// human in the last `window` seconds. Returns `nil` if no fresh near-field frame exists, `false` if clear of nearby humans.
    func hasRecentVisionHuman(at pose: FramePose, within window: Double = 1.4) -> Bool? {
        let fresh = recentNear.filter { field in
            field.pose.id.sameWorld(pose.id) && (0...window).contains(pose.time - field.pose.time) && field.visible
        }
        guard !fresh.isEmpty else { return nil }
        return fresh.contains { field in
            field.hazards.contains { s in
                s.kind == .person && s.confidence >= 0.48 && (s.box.bottom - s.box.top) >= 0.22
            }
        }
    }

    func frontHazard(in field: NearField, maxObstacleMeters: Double = 1.20,
                     visuallyEmptyCorridor: Bool = false, approachingClosedDoor: Bool = false) -> FrontHazard? {
        guard field.pose.normal else { return nil }
        // 1. RGB human detector (works identically with or without LiDAR): only hard-stop when a close person
        // genuinely blocks the center path with no safe side clearance (passable side people trigger sidestep cues!).
        if evaluatePersonAvoidance(in: field) == .stopAndWait {
            return .person
        }
        // 1B. Direct ARKit 3D perpendicular vertical-plane obstacle check (dead-end walls, closed doors, glass partitions):
        // works even when transparent glass fools VLM into reporting `visuallyEmptyCorridor == true`.
        // When actively walking (`activePermit != nil`), stop immediately at <= 0.78m; otherwise require >= 2 consecutive frames
        // so single-frame monocular ARKit plane jitter never traps open hallways!
        if let planeDist = field.frontBlockingPlaneMeters, planeDist >= 0.28 {
            if (activePermit != nil && planeDist <= 0.78)
                || (frontPlaneBlockStreak >= 2 && (planeDist <= 0.75 || (!visuallyEmptyCorridor && planeDist <= 0.92))) {
                return .obstacle
            }
        }
        guard let center = field.sectors.first(where: { $0.angle == 0 }) else { return nil }

        // 2. LiDAR device (`hasDepthMap == true`): direct metric trust.
        if field.hasDepthMap {
            if center.hasMeasuredDrop { return .drop }
            if center.state == .occupied {
                if center.nearest == nil || center.nearest! <= maxObstacleMeters { return .obstacle }
            }
            return nil
        }

        // 3. Monocular device (iPhone Air, no LiDAR): combine RGB humans, ARKit vertical planes (above),
        // and cluster-verified close feature points. NEVER override a visually confirmed empty straight corridor
        // with raw monocular feature points, and NEVER trigger noisy monocular plane-jitter `nearDrop` on flat floors!
        if center.hasMeasuredDrop {
            if center.stepEvidence == .systemClassification {
                return .drop
            }
        }
        if center.state == .occupied {
            if let nearest = center.nearest {
                if approachingClosedDoor && nearest >= 0.30 && nearest <= 1.15 {
                    return .obstacle
                }
                if !visuallyEmptyCorridor && !motion.turning && nearest >= 0.30 && nearest <= 0.68 && monocularObstacleStreak >= 5 {
                    return .obstacle
                }
            }
        }
        return nil
    }

    func latestHazard(at pose: FramePose, maxObstacleMeters: Double = 1.20,
                      visuallyEmptyCorridor: Bool = false, approachingClosedDoor: Bool = false) -> FrontHazard? {
        guard let latest = recentNear.last,
              latest.pose.id.sameWorld(pose.id),
              (0...0.95).contains(pose.time - latest.pose.time) else { return nil }
        return frontHazard(in: latest, maxObstacleMeters: maxObstacleMeters,
                           visuallyEmptyCorridor: visuallyEmptyCorridor, approachingClosedDoor: approachingClosedDoor)
    }

    func nearestCenterMeters(at pose: FramePose) -> Double? {
        guard let latest = recentNear.last,
              latest.pose.id.sameWorld(pose.id),
              (0...0.95).contains(pose.time - latest.pose.time),
              let center = latest.sectors.first(where: { $0.angle == 0 }),
              center.state == .occupied else { return nil }
        return center.nearest
    }

    func readiness(at pose: FramePose, targetHeading: Double, scene: OfflineSceneFact?, scenePose: FramePose?,
                   restricted: Bool, allowClosedDoorApproach: Bool = false, sceneReceivedAt: Double? = nil) -> MonocularStepReadiness {
        guard pose.normal else { return .trackingUnavailable }
        if restricted { return .restricted }
        if activePermit != nil { return .activeStepInProgress }

        let emptyVerified: Bool = {
            guard let scene, let scenePose, scenePose.normal, scenePose.id.sameWorld(pose.id) else { return false }
            let received = sceneReceivedAt ?? scenePose.time
            guard (0...6.5).contains(pose.time - received),
                  (0...14.0).contains(pose.time - scenePose.time),
                  scenePose.sameView(as: pose, within: 26) else { return false }
            return scene.confirmsEmptyStraightCorridor
        }()
        // In a visually verified open straight corridor, allow starting/resuming continuous walking smoothly
        // while stepping gently forward (still block turning, doors, signs, and cautious single steps).
        if motion.turning || (motion.moving && (!emptyVerified || allowClosedDoorApproach)) {
            return .moving
        }
        if let hazard = latestHazard(at: pose, visuallyEmptyCorridor: emptyVerified, approachingClosedDoor: allowClosedDoorApproach) {
            return .hazard(hazard)
        }

        let angleError = turnAngle(targetHeading - pose.heading)
        if abs(angleError) > 26 { return .misaligned(angleError) }
        if !(-12...52).contains(pose.pitchDown) { return .pitchOutOfRange(pose.pitchDown) }

        // Require at least 2 recent near-field checks (person + framing) after the step barrier.
        let freshNear = recentNear.filter { field in
            field.pose.id.sameWorld(pose.id)
                && field.pose.time > stepBarrier
                && (0...0.95).contains(pose.time - field.pose.time)
                && field.visible && field.canCoachFraming
                && (field.hasDepthMap ? field.sectors.first(where: { $0.angle == 0 })?.stepEvidence != .conflictingPlanes : true)
        }
        guard freshNear.count >= 2 else { return .needFreshNearField }
        for field in freshNear {
            if let hazard = frontHazard(in: field, visuallyEmptyCorridor: emptyVerified, approachingClosedDoor: allowClosedDoorApproach) {
                return .hazard(hazard)
            }
        }

        // Require a fresh post-barrier VLM scene observation of this SAME view.
        // Straight open corridors tolerate up to 1.80m of smooth forward travel while VLM runs;
        // cautious single steps / doors / signs strictly require <= 0.35m stationary alignment.
        guard let scene, let scenePose, scenePose.normal, scenePose.id.sameWorld(pose.id) else {
            return .needFreshScene
        }
        let received = sceneReceivedAt ?? scenePose.time
        let maxSceneDrift: Double = (emptyVerified && !allowClosedDoorApproach) ? 5.20 : 0.45
        guard (scenePose.time > stepBarrier || received > stepBarrier),
              (0...6.5).contains(pose.time - received),
              (0...14.0).contains(pose.time - scenePose.time),
              scenePose.sameView(as: pose, within: 26),
              scenePose.position.groundDistance(pose.position) <= maxSceneDrift else {
            return .needFreshScene
        }
        if scene.stepsVisible { return .sceneBlocked("前方有台阶") }
        if scene.hasClosureOrWarning { return .restricted }
        if scene.obstacle != .none && (scene.obstacleRegion == .center || scene.obstacleRegion == .none) {
            return .sceneBlocked("前方有障碍")
        }
        if (scene.doorStatus == .closedDoor || scene.doorStatus == .glassDoor) && scene.doorRegion == .center {
            // A closed door far down an explicitly straight open corridor (e.g. T-junction door 6m ahead)
            // must NOT block straight corridor walking until we actually approach it!
            let farEndOpenCorridor = scene.doorStatus == .closedDoor
                && scene.confirmsEmptyStraightCorridor
                && !allowClosedDoorApproach
                && (nearestCenterMeters(at: pose).map { $0 > 1.60 } ?? true)
            if farEndOpenCorridor {
                return .ready
            }
            if allowClosedDoorApproach,
               scene.passableAisle == .center,
               scene.environment != .doorwayThreshold,
               (nearestCenterMeters(at: pose).map { $0 > 1.25 } ?? true) {
                return .ready
            }
            return .sceneBlocked(scene.doorStatus == .glassDoor ? "前方是玻璃门" : "前方门关着")
        }
        if scene.corridorLayout == .deadEndOrWall { return .sceneBlocked("前方是墙面") }
        guard scene.confirmsClearCenterAhead else { return .sceneBlocked("前方通道还不明确") }
        return .ready
    }

    mutating func issuePermit(at pose: FramePose, targetHeading: Double, sceneTime: Double,
                              pace: OfflineStepPermit.Pace = .singleCautiousStep) -> OfflineStepPermit {
        let permit = OfflineStepPermit(id: UUID(), originPose: pose, corridorOriginPose: pose, leaseOriginPose: pose,
                                       targetHeading: turnAngle(targetHeading), sceneTime: sceneTime,
                                       spokenAt: pose.time, leaseRenewedAt: pose.time,
                                       startedMovingAt: nil, pace: pace, status: .active)
        activePermit = permit
        return permit
    }
}

/// Output guidance produced by the offline coordinator.
struct OfflineCue: Equatable {
    enum Kind: String, Codable, Equatable {
        case emergencyStop, verifyArrival, restriction, routeClue, turn, advanceStep, inspect, honestStop, status
    }

    let kind: Kind
    let text: String
    let speech: String
    let interrupt: Bool
    let haptic: String?
    let permitID: UUID?

    init(kind: Kind, text: String, speech: String? = nil, interrupt: Bool = false, haptic: String? = nil, permitID: UUID? = nil) {
        self.kind = kind
        self.text = text
        self.speech = speech ?? SignReading.spoken(text)
        self.interrupt = interrupt
        self.haptic = haptic
        self.permitID = permitID
    }
}

/// Pure, deterministic, REAL-TIME speech priority arbiter shared by `OfflineNavigationSession`
/// AND offline real-walk replay tests.
/// Combined with single-instance `AVSpeechSynthesizer` + ultra-short action-first sentences (1.0–2.2s),
/// newer actionable navigation commands ALWAYS preempt stale speech immediately so guidance is never late:
/// - Tier 4 (safety stops, arrival, "到位，停！", "停！...", warnings): ALWAYS interrupts immediately when busy!
/// - Tier 3 (turn / routeClue / sweepStart / honestStop): IMMEDIATELY interrupts Tier 1/2/older Tier 3
///   (only protects a brand-new Tier 4 safety stop < 1.8s or "到位，停！" < 0.8s!).
/// - Tier 2 (`advanceStep` / fresh `inspect`): immediately interrupts Tier 1 chatter or older Tier 2/3 (>= 1.2s).
/// - Tier 1 (live steering "向左微调" / "向右微调" / "正了，直走！"): immediately supersedes stale Tier 1 steering
///   so real-time steering never lags behind; never interrupts Tier 3/4!
struct OfflineSpeechArbiter: Equatable {
    enum Decision: Equatable {
        case drop(reason: String)
        case speak(interrupt: Bool, tier: Int)
    }

    private(set) var lastDeliveredText = ""
    private(set) var lastDeliveredAt: Double = -.infinity
    private(set) var lastSpokenKind: OfflineCue.Kind = .status
    private(set) var lastSpokenTier: Int = 1
    private(set) var lastSpokenAt: Double = -.infinity
    private(set) var lastSpokenWasTurnStop = false
    private(set) var lastGentleCoachingAt: Double = -.infinity

    mutating func reset(at now: Double = -.infinity) {
        lastDeliveredText = ""
        lastDeliveredAt = -.infinity
        lastSpokenKind = .status
        lastSpokenTier = 1
        lastSpokenAt = now
        lastSpokenWasTurnStop = false
        lastGentleCoachingAt = -.infinity
    }

    mutating func noteExternalSpeech(text: String, kind: OfflineCue.Kind = .status, tier: Int = 1, at now: Double) {
        lastDeliveredText = text
        lastDeliveredAt = now
        lastSpokenKind = kind
        lastSpokenTier = tier
        lastSpokenAt = now
        lastSpokenWasTurnStop = text.hasPrefix("到位")
    }

    static func tier(for cue: OfflineCue) -> Int {
        if cue.kind == .emergencyStop || cue.kind == .restriction || cue.kind == .verifyArrival {
            return 4
        }
        if cue.haptic == "emergency" || cue.haptic == "warning" {
            return 4
        }
        if cue.text.hasPrefix("到位") || cue.text.hasPrefix("停！") || cue.text.hasPrefix("停步") {
            return 4
        }
        switch cue.kind {
        case .turn, .routeClue, .honestStop:
            return 3
        case .inspect:
            if cue.text.contains("慢转一圈") || cue.text.contains("环绕四周") {
                return 3
            }
            return 2
        case .advanceStep:
            return 2
        case .status:
            return 1
        case .emergencyStop, .restriction, .verifyArrival:
            return 4
        }
    }

    mutating func decide(for cue: OfflineCue, at now: Double, isBusy: Bool) -> Decision {
        let newTier = Self.tier(for: cue)
        let repeatGap: Double = (newTier == 1) ? 2.4 : 2.8
        if cue.text == lastDeliveredText && now - lastDeliveredAt < repeatGap {
            return .drop(reason: "duplicate")
        }

        let curTier = lastSpokenTier
        let age = now - lastSpokenAt
        let isAlignedConfirm = cue.text.hasPrefix("正了")
        let isUrgentStop = cue.kind == .emergencyStop || cue.text.hasPrefix("到位")

        let effectiveInterrupt: Bool
        if newTier >= 4 {
            // Tier 4 safety stop / "到位，停！" / arrival / warning: ALWAYS immediate!
            // Only avoid stomping another brand-new non-emergency Tier 4 alert < 0.8s old.
            if isBusy && curTier >= 4 && age < 0.8 && !isUrgentStop {
                effectiveInterrupt = false
            } else {
                effectiveInterrupt = isBusy
            }
        } else if newTier == 3 {
            // Fresh actionable turn / routeClue / sweepStart / honestStop:
            // Preempt stale Tier 1/2/3 immediately so directions are NEVER late!
            // Only let a brand-new Tier 4 safety stop (< 1.8s) or crisp "到位，停！" (< 0.8s) finish first.
            if !isBusy {
                effectiveInterrupt = false
            } else if lastSpokenWasTurnStop && age < 0.85 {
                effectiveInterrupt = false
            } else if curTier >= 4 && age < 1.8 {
                effectiveInterrupt = false
            } else if curTier == 3 && age < 0.7 {
                effectiveInterrupt = false
            } else {
                effectiveInterrupt = true
            }
        } else if newTier == 2 {
            // Fresh walking command (`advanceStep`) or `.inspect`:
            // Immediately preempt stale Tier 1 chatter or older Tier 2/3 (>= 1.2s); never stomp fresh Tier 4!
            if !isBusy {
                effectiveInterrupt = false
            } else if curTier >= 4 && age < 1.8 {
                effectiveInterrupt = false
            } else if curTier <= 1 || age >= 1.2 {
                effectiveInterrupt = true
            } else {
                effectiveInterrupt = false
            }
        } else {
            // Tier 1: live steering ("向左微调" / "向右微调" / "正了，直走！") & status.
            // Never interrupt Tier 3/4 turns or safety alerts; DO preempt stale Tier 1 steering immediately
            // so "正了，直走！" or a steering change has 0ms lag!
            if isBusy && !isAlignedConfirm && curTier >= 2 && age < 2.2 {
                return .drop(reason: "busyHigherTier")
            }
            if !isAlignedConfirm && cue.text == lastDeliveredText && now - lastGentleCoachingAt < 2.8 {
                return .drop(reason: "gentleCooldown")
            }
            if !isAlignedConfirm && now - lastGentleCoachingAt < 2.2 {
                return .drop(reason: "gentleCooldown")
            }
            if !isAlignedConfirm {
                lastGentleCoachingAt = now
            }
            effectiveInterrupt = isBusy && (curTier <= 1)
        }

        lastDeliveredText = cue.text
        lastDeliveredAt = now
        lastSpokenKind = cue.kind
        lastSpokenTier = newTier
        lastSpokenAt = now
        lastSpokenWasTurnStop = cue.text.hasPrefix("到位")
        return .speak(interrupt: effectiveInterrupt, tier: newTier)
    }
}

struct OfflineWalkEvent: Codable, Equatable {
    let time: Double
    let category: String
    let detail: String
}

/// Complete structured snapshot of the coordinator's active spatial & deductive reasoning state for walk logs.
struct OfflineReasoningSnapshot: Codable, Equatable {
    let destination: String
    let inferredBuildingPrefix: String?
    let effectiveTargetRoom: String?
    let confirmedFloor: String?
    let crossFloorSummary: String
    let seenRooms: [String]
    let lastTrailVerdict: String?
    let seenRanges: [String]
    let activeGoal: String?
    let pendingTurn: String?
    let isSweeping: Bool
    let stepPace: String?
    let doorApproachStage: String?
}

/// Complete offline wayfinding brain for same-floor room finding without a pre-built map.
/// Connects on-device multimodal scene understanding, Apple Vision OCR, room-number progression,
/// dynamic obstacle/restriction re-routing, unreadable-sign approach, honest stopping, and
/// fresh per-step re-verification.
struct OfflineRouteCoordinator {
    enum TargetGoalKind: String, Equatable {
        case exitDoor, closedExitDoor, exitAisle, corridorDirection, roomTrailTurnBack, unreadableSign, targetPlaque, detourAroundObstacle
    }

    struct ActiveGoal: Equatable {
        var heading: Double
        var kind: TargetGoalKind
        var label: String
        var setAt: FramePose
    }

    enum TurnDirection: String, Equatable {
        case left, right, around
    }

    enum CrossFloorPhase: Equatable {
        case sameFloor
        case seekingTransfer(from: String, to: String, goingUp: Bool)
        case atTransfer(to: String, goingUp: Bool, via: String)
    }

    enum DoorApproachStage: String, Codable, Equatable {
        case aligningToDoor
        case walkingToDoor
        case turningIntoDoorway
        case atDoorThreshold
        case enteredDoorway
    }

    /// 5-stage last-meter blind doorway & entry state anchored in 3D ARKit world space.
    /// Supports fine real-time directional coaching (`±6.5°`), meter countdowns, and turning perpendicular
    /// into side-wall corridor doorways before guiding the user through the actual doorway!
    struct TargetDoorApproachState: Equatable {
        var stage: DoorApproachStage
        var anchorWorldPos: V3
        var approachNormal: V3
        var doorHeading: Double
        var firstSightingPose: FramePose?
        var firstSightingRay: V3?
        var firstSightingScale: Double? = nil
        var lastSightingPose: FramePose? = nil
        var lastSightingBoxH: Double? = nil
        var lastSightingBoxW: Double? = nil
        var lastSightingBoxTop: Double? = nil
        var lastSightingAt: Double = -.infinity
        var peakBoxH: Double = 0
        var peakBoxW: Double = 0
        var didOffsetDoorAlign: Bool = false
        var triangulated: Bool = false
        var doorStatus: DoorVisibility = .none
        var sideWall: SceneRegion = .none
        var corridorApproachHeading: Double? = nil
        var turnedIntoSideDoorway: Bool = false
        var lastFineCoachAt: Double = -.infinity
        var lastFineBiasSign: Int = 0
        var lastAnnouncedMeterBucket: Int = 99
        var announcedHalfway: Bool = false
        var thresholdReachedAt: Double = -.infinity
        var thresholdPose: FramePose? = nil
        var reconfirmedAtThreshold: Bool = false
    }

    enum DetourStage: String, Equatable {
        case turningOut
        case walkingAround
        case rejoiningGoal
    }

    /// World-space 2-leg obstacle bypass plan (`turningOut -> walkingAround -> rejoiningGoal`)
    /// so glass partitions, pillars, furniture, and blocked doorways actively route around obstacles
    /// and rejoin the corridor or locked destination doorway instead of freezing in place!
    struct ObstacleDetourState: Equatable {
        var stage: DetourStage
        var obstacleWorldPos: V3
        var originalHeading: Double
        var detourSide: TurnDirection
        var detourHeading: Double
        var startedAt: Double
        var startedPos: V3
        var clearedDistanceMeters: Double
        var isGlassBarrier: Bool = false
        var shouldRejoinOriginalHeading: Bool = true
        var triedLeft: Bool = false
        var triedRight: Bool = false
    }

    /// World-space 3D trajectory & spatial anchors synthesized directly from deductive wayfinding state.
    struct ReasonedRoutePlan: Equatable {
        enum Kind: String, Equatable {
            case targetDoorLocked
            case signDirectedTurn
            case corridorExploration
            case scanningAround
            case blockedStop
        }
        struct WaypointLabel: Equatable {
            let worldPos: V3
            let text: String
            let isDestination: Bool
        }
        let kind: Kind
        let worldPath: [V3]
        let floorY: Double
        let waypoints: [WaypointLabel]
        let reasoningTag: String
        let remainingMeters: Double?
        /// Proactive junction/obstacle floor stop-line distance (meters ahead along path); draws a crisp 3D stop bar on the floor BEFORE the wall!
        var stopLineDistanceMeters: Double? = nil
    }

    /// Blind-friendly guided turn with live "到位了，请停住！" callout WHILE turning.
    /// Fires slightly before `targetDegrees` (`stopDegrees`) to absorb natural human turning momentum,
    /// warns once if turning the wrong way or stopping too early, and NEVER ping-pongs micro-degrees.
    struct PendingTurn: Equatable {
        var originPosition: V3 = V3(0, 0, 0)
        var originHeading: Double
        var direction: TurnDirection
        var targetDegrees: Double
        var stopDegrees: Double
        var lastHeading: Double = 0
        var lastTime: Double = -.infinity
        var smoothedYawRate: Double = 28.0
        var reachedNotified: Bool = false
        var fineAdjusting: Bool = false
        var fineAdjustStartedAt: Double = -.infinity
        var fineAdjustAlignedAt: Double? = nil
        var fineAdjustTargetHeading: Double = 0
        var midwayHapticSent: Bool = false
        var nudgedWrongWay: Bool = false
        var nudgedTooEarly: Bool = false
        var startedAt: Double
        var lastProgressAt: Double
        var maxProgress: Double = 0
        var label: String
        var setsCorridorGoalOnFinish: Bool
        var isAimingAtSighting: Bool
        var locksOnOpenCorridor: Bool = false
        var isReturnFromDrift: Bool = false
        var minDegrees: Double { stopDegrees }
    }

    enum SweepMode: String, Equatable {
        case anyPassageOrClue
        case clueFirst
        case targetEntranceOnly
    }

    /// Explicit 360° "环绕四周" scan mode: user slowly pans around while both fast Vision (0.55s)
    /// and non-blocking VLM watch for any door, plaque, directory, or passable aisle.
    struct SweepScan: Equatable {
        var startPosition: V3
        var startHeading: Double
        var lastHeading: Double
        var cumulativeDegrees: Double = 0
        var signedYawDegrees: Double = 0
        var lastProgressAnchorYaw: Double = 0
        var visitedSectors: Set<Int> = []
        var startedAt: Double
        var lastHintAt: Double
        var lastProgressAt: Double = 0
        var lastProgressDegrees: Double = 0
        var clearSceneSamples: Int = 0
        var warnedTooFast: Bool = false
        var midwayPrompted: Bool = false
        var lookingFor: String
        var mode: SweepMode = .anyPassageOrClue
        var fallbackCorridorHeading: Double? = nil
        var candidateCorridorHeadings: [Double] = []
        /// 30Hz ARKit 3D geometric open-corridor headings seen during this sweep (eliminates 2–3s VLM blind gaps!).
        var geometricCorridorHeadings: [Double] = []
        var backtrackHeading: Double? = nil

        var spinSign: Int { abs(signedYawDegrees) < 15.0 ? 1 : (signedYawDegrees >= 0 ? 1 : -1) }

        static func sectorIndex(for heading: Double) -> Int {
            let norm = (turnAngle(heading) + 180.0).truncatingRemainder(dividingBy: 360.0)
            let wrapped = norm < 0 ? norm + 360.0 : norm
            return min(11, max(0, Int(floor(wrapped / 30.0))))
        }

        mutating func recordArc(to newHeading: Double, at time: Double? = nil) {
            let delta = turnAngle(newHeading - lastHeading)
            let absDelta = abs(delta)
            if absDelta <= 95.0 {
                cumulativeDegrees += absDelta
                signedYawDegrees += delta
                // 60Hz-safe cumulative 6° anchor prevents false pause nudges during smooth slow turns!
                if let time, abs(signedYawDegrees - lastProgressAnchorYaw) >= 6.0 {
                    lastProgressAnchorYaw = signedYawDegrees
                    lastProgressDegrees = cumulativeDegrees
                    lastProgressAt = time
                }
            }
            if absDelta > 0.01 {
                let steps = max(1, Int(ceil(absDelta / 10.0)))
                for i in 0...steps {
                    let frac = Double(i) / Double(steps)
                    visitedSectors.insert(Self.sectorIndex(for: turnAngle(lastHeading + delta * frac)))
                }
            } else {
                visitedSectors.insert(Self.sectorIndex(for: newHeading))
            }
            lastHeading = newHeading
        }

        mutating func addCandidateCorridor(_ heading: Double) {
            let h = turnAngle(heading)
            if fallbackCorridorHeading == nil {
                fallbackCorridorHeading = h
            }
            if !candidateCorridorHeadings.contains(where: { abs(turnAngle($0 - h)) <= 24.0 }) {
                candidateCorridorHeadings.append(h)
            }
        }

        mutating func addGeometricCorridor(_ heading: Double) {
            let h = turnAngle(heading)
            if !geometricCorridorHeadings.contains(where: { abs(turnAngle($0 - h)) <= 24.0 }) {
                geometricCorridorHeadings.append(h)
            }
        }

        var completedFullCircle: Bool {
            visitedSectors.count >= 11 && abs(signedYawDegrees) >= 300.0
        }
    }

    /// Memory of the ONE completed 360° clue scan at the current physical station so we NEVER spin in circles forever:
    /// if the first chosen branch turns out blocked, we immediately explore the next untried corridor branch!
    private struct CompletedStationSweep {
        var position: V3
        var time: Double
        var candidates: [Double]
        var triedHeadings: [Double]
        var backtrack: Double?
    }

    let proactiveClueHunting: Bool
    let initialDepartureClueScan: Bool
    private(set) var journey: WayfindingJourney
    private(set) var roomTrail = RoomTrail()
    private(set) var station = StationClueTracker()
    private(set) var stepGate = MonocularStepGate()
    private(set) var latestScene: (fact: OfflineSceneFact, pose: FramePose)?
    private(set) var activeGoal: ActiveGoal?
    private(set) var pendingTurn: PendingTurn?
    private(set) var activeSweep: SweepScan?
    private(set) var arrivalHoldPose: FramePose?
    private(set) var targetDoorApproach: TargetDoorApproachState?
    private(set) var obstacleDetour: ObstacleDetourState?
    private(set) var honestStopped = false
    private(set) var confirmedFloor: String?
    private(set) var confirmedFloorAuthoritative = false
    private(set) var confirmedTargetOnCurrentFloor = false
    private(set) var targetFloorHint: String?
    private(set) var inferredBuildingPrefix: String?
    private(set) var crossFloorPhase: CrossFloorPhase = .sameFloor
    private(set) var seenRangeSummaries: [String] = []
    private(set) var lastDeliveredCue: OfflineCue?
    private(set) var events: [OfflineWalkEvent] = []

    private var needsInitialClueSweep: Bool
    private var lastCluePose: FramePose?
    private var lastProactiveSweepAt: Double = -.infinity
    private var lastMentionAt: Double = -.infinity
    private var arrivalHoldSetAt: Double = -.infinity
    private var sentArrivalSecondConfirm = false
    private var environmentHistory: [OfflineEnvironment] = []
    private var announcedWrongBlock: String?
    private var announcedWallBlockLetters: Set<String> = []
    private var lastNearbyPlaqueSighting: (code: String, pose: FramePose, time: Double)?
    private var latestSceneReceivedAt: Double?
    private var lastPose: FramePose?
    private var lastCueAt: Double = -.infinity
    private var lastEmergencyAt: Double = -.infinity
    private var pendingTurnTickHaptic = false
    private var lastHazardLogAt: Double = -.infinity
    private var lastTurnCueAt: Double = -.infinity
    private var lastDecodedSignAt: Double = -.infinity
    private var lastWaitLogAt: Double = -.infinity
    private var activeFastPedestrian: (side: Int, isCloseStop: Bool, seenAt: Double)? = nil
    private var lastFastPedestrianSpeechAt: Double = -.infinity
    private var lastFastDoorAt: Double = -.infinity
    private var lastFastDoorHeading: (heading: Double, time: Double)?
    private var rejectedDoorHeadings: [(heading: Double, time: Double)] = []
    private var announcedFloors: [(floor: String, heading: Double, position: V3, time: Double)] = []
    private var announcedIrrelevantDirectories: [(heading: Double, position: V3, time: Double)] = []
    private var announcedListedRanges: [(range: String, heading: Double, position: V3, time: Double)] = []
    private var checkedIrrelevantSigns: [(heading: Double, position: V3, time: Double)] = []
    private var checkedIrrelevantBoardFingerprints: [(fingerprint: String, position: V3, time: Double)] = []
    private var recentOpenCorridorHeadings: [(heading: Double, position: V3, time: Double)] = []
    private var excludedCorridorHeadings: [(heading: Double, position: V3, time: Double)] = []
    private var rememberedDirectoryClue: (arrow: SignArrow, rangeText: String, heading: Double, position: V3, time: Double)? = nil
    private var lastKnownCorridor: (heading: Double, pose: FramePose, time: Double)? = nil
    private var lastCorridorOriginPosition: V3? = nil
    private var scannedJunctionSpots: [(position: V3, time: Double)] = []
    private var lastSignDirectedJunction: (position: V3, time: Double)? = nil
    private var lastOutsideTargetPlaqueAt: Double = -.infinity
    private var lastTargetPlateSighting: (heading: Double, position: V3, time: Double)? = nil
    private var activeRestrictionHeading: (heading: Double, pose: FramePose)?
    private var lastCompletedCorridorTurn: (direction: TurnDirection, originHeading: Double, finishedHeading: Double, time: Double)?
    private var gaveCaneReminder = false
    private var crossingDoorPose: FramePose?
    private var needsFreshScene = false
    private var cautiousStepsUntil: Double = -.infinity
    private var lastStepWarning: (pose: FramePose, time: Double)?
    private var lastWrongGenderAlert: (pose: FramePose, time: Double)?
    private var lastPersonPassCueAt: Double = -.infinity
    private var lastGlassDoorWarnAt: Double = -.infinity
    private var lastGlassBarrierSpot: (position: V3, time: Double)?
    private var lastBlockedObstacleSpot: (position: V3, time: Double)?
    private var lastDetourStartedAt: Double = -.infinity
    private var lastTurnCompletedAt: Double = -.infinity
    private var lastStraightenedAt: Double = -.infinity
    private var completedStationSweep: CompletedStationSweep? = nil
    private var recentClueSweepStations: [(position: V3, time: Double)] = []
    private var pendingBoardReadout: (heading: Double, position: V3, until: Double)? = nil
    private var needsTargetSignCheck = false
    private var blindUnscannedTurnCountAtStation: (position: V3, count: Int, time: Double)? = nil
    private var walkingDeadEndStreak: Int = 0
    private var upcomingJunctionStopPos: (position: V3, time: Double)? = nil
    private var turnOpenCorridorNearStreak: Int = 0

    init(target: Destination, proactiveClueHunting: Bool = false, initialDepartureClueScan: Bool? = nil) {
        self.proactiveClueHunting = proactiveClueHunting
        let enableInitialScan = initialDepartureClueScan ?? proactiveClueHunting
        self.initialDepartureClueScan = enableInitialScan
        self.needsInitialClueSweep = enableInitialScan && !target.isClassroomDoor
        self.journey = WayfindingJourney(target: target)
        if case .room(let code) = target {
            self.targetFloorHint = SignParser.inferredFloor(forRoom: code)
        }
        if target.isClassroomDoor {
            self.journey.confirmedInsideRoom()
        }
    }

    var destinationText: String { journey.searchTarget.text }
    var effectiveTargetRoomCode: String? {
        guard case .room(let code) = journey.searchTarget else { return nil }
        if let p = inferredBuildingPrefix, !p.isEmpty, SignParser.roomParts(code)?.prefix.isEmpty == true {
            return "\(p)\(code)"
        }
        return code
    }

    func reasoningSnapshot() -> OfflineReasoningSnapshot {
        let turnDesc = pendingTurn.map { "\($0.direction.rawValue)(\(Int($0.targetDegrees))°)" }
        return OfflineReasoningSnapshot(
            destination: destinationText,
            inferredBuildingPrefix: inferredBuildingPrefix,
            effectiveTargetRoom: effectiveTargetRoomCode,
            confirmedFloor: confirmedFloor,
            crossFloorSummary: crossFloorSummary,
            seenRooms: roomTrail.seen.map(\.code),
            lastTrailVerdict: roomTrail.lastVerdictSummary,
            seenRanges: Array(seenRangeSummaries.suffix(4)),
            activeGoal: activeGoal.map { "\($0.kind.rawValue)@\(Int($0.heading.rounded()))°" },
            pendingTurn: turnDesc,
            isSweeping: isSweeping,
            stepPace: stepGate.activePermit?.pace.rawValue,
            doorApproachStage: targetDoorApproach?.stage.rawValue
        )
    }
    var isSeekingFloorTransfer: Bool {
        if case .seekingTransfer = crossFloorPhase { return true }
        return false
    }
    var pendingConfirmAction: WayfindingJourney.Action? {
        if case .atTransfer = crossFloorPhase { return .atTransfer }
        if targetDoorApproach?.stage == .atDoorThreshold || targetDoorApproach?.stage == .enteredDoorway {
            return journey.action ?? .atDestination
        }
        return journey.action
    }
    var effectiveSearchTarget: Destination {
        if case .seekingTransfer = crossFloorPhase { return .facility(.lift) }
        return journey.searchTarget
    }
    var crossFloorSummary: String {
        switch crossFloorPhase {
        case .sameFloor:
            return ""
        case .seekingTransfer(let from, let to, let goingUp):
            return "跨楼层：当前\(SignParser.floorDisplayZh(from)) → 目标\(SignParser.floorDisplayZh(to))（先找电梯或楼梯\(goingUp ? "上" : "下")楼）"
        case .atTransfer(let to, let goingUp, let via):
            return "跨楼层：请乘\(via)\(goingUp ? "上" : "下")到\(SignParser.floorDisplayZh(to))，到达后继续找「\(destinationText)」"
        }
    }
    var activeStepPermit: OfflineStepPermit? { stepGate.activePermit }
    var isTurning: Bool { stepGate.motion.turning }
    var isSteadyForVision: Bool { stepGate.motion.steadyForVision }
    var yawRateDegPerSec: Double { stepGate.motion.yawRateDegPerSec }
    var isSweeping: Bool { activeSweep != nil }
    var isAcceptableForSweepVision: Bool { stepGate.motion.acceptableForSweepVision }
    var isWalkingStraightForVision: Bool {
        stepGate.activePermit?.pace == .continuousCorridor
            && !stepGate.motion.turning
            && stepGate.motion.yawRateDegPerSec <= 25.0
    }
    /// Allows smooth rolling VLM scanning while walking steadily down a known corridor (not turning),
    /// preventing "stop completely like a statue" deadlocks between corridor segments.
    var isAcceptableForCorridorVision: Bool {
        !journey.requiresExit
            && !journey.searchTarget.isClassroomDoor
            && pendingTurn == nil
            && activeSweep == nil
            && !stepGate.motion.turning
            && stepGate.motion.yawRateDegPerSec <= 25.0
            && (stepGate.activePermit?.pace == .continuousCorridor
                || activeGoal?.kind == .corridorDirection
                || latestScene?.fact.environment == .corridorOrLobby)
    }

    mutating func consumeTurnTickHaptic() -> Bool {
        guard pendingTurnTickHaptic else { return false }
        pendingTurnTickHaptic = false
        return true
    }

    func liveTurnProgress(at pose: FramePose) -> (direction: TurnDirection, progress: Int, target: Int, reached: Bool)? {
        guard let turn = pendingTurn else { return nil }
        let rawProgress = max(0, Int(turnProgress(turn, at: pose.heading).rounded()))
        return (turn.direction, rawProgress, Int(turn.targetDegrees.rounded()), turn.reachedNotified)
    }

    var latestLeftWallMeters: Double? { stepGate.latestLeftWallMeters }
    var latestRightWallMeters: Double? { stepGate.latestRightWallMeters }
    var sweepFraction: Double {
        activeSweep.map { min(1.0, max(Double($0.visitedSectors.count) / 11.0, $0.cumulativeDegrees / 315.0)) } ?? 0
    }

    func calibratedFloorY(at pose: FramePose) -> Double {
        if let fy = stepGate.latestFloorYEntry,
           pose.time - fy.time <= 2.0,
           (1.00...1.42).contains(pose.position.y - fy.y) {
            return fy.y
        }
        return pose.position.y - 1.24
    }

    func autopilotGuidanceHeading(at pose: FramePose) -> Double {
        if let approach = targetDoorApproach {
            let rem = pose.position.groundDistance(approach.anchorWorldPos)
            if rem >= 0.25 { return (approach.anchorWorldPos - pose.position).heading }
            return approach.doorHeading
        }
        if let permit = stepGate.activePermit { return permit.targetHeading }
        if let turn = pendingTurn {
            let signedTurn: Double = turn.direction == .around ? 165 : (turn.direction == .left ? -turn.targetDegrees : turn.targetDegrees)
            return turnAngle(turn.originHeading + signedTurn)
        }
        if let goal = activeGoal { return goal.heading }
        return pose.heading
    }

    /// Synthesizes a perspective-true 3D world-space trajectory (`[V3]` on `floorY`) and spatial anchors
    /// directly from deductive wayfinding state — never faking a road while scanning or unlocalized.
    func reasonedRoutePlan(at pose: FramePose) -> ReasonedRoutePlan {
        let floorY = calibratedFloorY(at: pose)
        let userFoot = V3(pose.position.x, floorY, pose.position.z)
        let camRad = pose.heading * .pi / 180.0
        let camFwd = V3(sin(camRad), 0, -cos(camRad))

        func cubicBezier(_ p0: V3, _ p1: V3, _ p2: V3, _ p3: V3, steps: Int = 18) -> [V3] {
            (0...steps).map { i in
                let t = Double(i) / Double(max(1, steps))
                let u = 1.0 - t
                return p0 * (u * u * u)
                    + p1 * (3.0 * u * u * t)
                    + p2 * (3.0 * u * t * t)
                    + p3 * (t * t * t)
            }
        }

        // 0. Active world-space obstacle detour -> smooth S-curve bypass Bezier curving around obstacle & rejoining goal!
        if let detour = obstacleDetour,
           targetDoorApproach?.stage != .atDoorThreshold,
           targetDoorApproach?.stage != .enteredDoorway {
            let sideSign: Double = detour.detourSide == .left ? -1.0 : 1.0
            let origRad = detour.originalHeading * .pi / 180.0
            let origFwd = V3(sin(origRad), 0, -cos(origRad))
            let origRight = V3(cos(origRad), 0, sin(origRad))
            let p0 = userFoot + camFwd * 0.65
            let detourRad = detour.detourHeading * .pi / 180.0
            let detourFwd = V3(sin(detourRad), 0, -cos(detourRad))
            let bypassApex = detour.stage == .turningOut
                ? (userFoot + detourFwd * 1.45)
                : (userFoot + origFwd * 1.35 + origRight * (sideSign * 1.15))
            let rejoinTarget: V3 = {
                if let approach = targetDoorApproach {
                    return V3(approach.anchorWorldPos.x, floorY, approach.anchorWorldPos.z)
                }
                return bypassApex + origFwd * 2.60
            }()
            let p2 = bypassApex + (rejoinTarget - bypassApex).unit * min(1.5, bypassApex.groundDistance(rejoinTarget) * 0.55)
            let path = cubicBezier(p0, bypassApex, p2, rejoinTarget, steps: 36)
            let arrowGlyph = detour.detourSide == .left ? "↰" : "↱"
            let sideWord = detour.detourSide == .left ? "向左绕行" : "向右绕行"
            let wp = ReasonedRoutePlan.WaypointLabel(
                worldPos: V3(bypassApex.x, floorY + 0.88, bypassApex.z),
                text: "\(arrowGlyph) \(sideWord)",
                isDestination: false
            )
            return ReasonedRoutePlan(
                kind: .signDirectedTurn,
                worldPath: path,
                floorY: floorY,
                waypoints: [wp],
                reasoningTag: detour.isGlassBarrier ? "绕开玻璃隔断 · \(sideWord)" : "障碍绕行规划 · \(sideWord)",
                remainingMeters: targetDoorApproach.map { pose.position.groundDistance($0.anchorWorldPos) }
            )
        }

        // 1. Target doorway locked in 3D world space (`TargetDoorApproachState` or confirmed arrival).
        if let approach = targetDoorApproach {
            let anchor = V3(approach.anchorWorldPos.x, floorY, approach.anchorWorldPos.z)
            let rem = pose.position.groundDistance(anchor)
            let doorTag: String = switch approach.doorStatus {
            case .openWalkable: "敞开门 · 可迈入"
            case .closedDoor: "关着的门 · 探把手"
            case .glassDoor: "玻璃门 · 小心探框"
            case .none: "门口已锁定"
            }
            let badgeText: String = switch approach.stage {
            case .aligningToDoor:
                "\(destinationText) · 转向门口 \(String(format: "%.1fm", rem))"
            case .walkingToDoor:
                "\(destinationText) · 距门口 \(String(format: "%.1fm", rem))"
            case .turningIntoDoorway:
                "\(destinationText) · 转正面对门口"
            case .atDoorThreshold:
                "\(destinationText) · \(doorTag)"
            case .enteredDoorway:
                "已迈入 \(destinationText)"
            }
            let endPt: V3 = (approach.doorStatus == .openWalkable && approach.stage != .enteredDoorway)
                ? anchor + V3(approach.approachNormal.x * 0.35, 0, approach.approachNormal.z * 0.35)
                : anchor
            let startDist = min(0.72, max(0.28, rem * 0.22))
            let p0 = userFoot + camFwd * startDist
            let span = max(0.35, p0.groundDistance(endPt))
            let p1 = p0 + camFwd * (span * 0.38)
            let p2 = endPt - V3(approach.approachNormal.x, 0, approach.approachNormal.z) * (span * 0.32)
            let path = approach.stage == .enteredDoorway ? [anchor] : cubicBezier(p0, p1, p2, endPt, steps: 36)
            let wp = ReasonedRoutePlan.WaypointLabel(
                worldPos: V3(anchor.x, floorY + 1.08, anchor.z),
                text: badgeText,
                isDestination: true
            )
            let tag: String = switch approach.stage {
            case .aligningToDoor: "门牌空间锁定 · 原地转向对准门口"
            case .walkingToDoor: "门牌空间锁定 · 精细引导走向门口 (\(String(format: "%.1f", rem))m)"
            case .turningIntoDoorway: "已到门口旁 · 转身正对侧墙门口"
            case .atDoorThreshold: "正对门口 · \(doorTag)"
            case .enteredDoorway: "已顺利进门 · 导航完成"
            }
            return ReasonedRoutePlan(
                kind: .targetDoorLocked,
                worldPath: path,
                floorY: floorY,
                waypoints: [wp],
                reasoningTag: tag,
                remainingMeters: rem
            )
        }

        if journey.stage == .arrived || arrivalHoldPose != nil {
            let hold = arrivalHoldPose ?? pose
            let hRad = hold.heading * .pi / 180.0
            let anchor = V3(hold.position.x + sin(hRad) * 0.85, floorY, hold.position.z - cos(hRad) * 0.85)
            let wp = ReasonedRoutePlan.WaypointLabel(
                worldPos: V3(anchor.x, floorY + 1.08, anchor.z),
                text: "\(destinationText) · 已到入口",
                isDestination: true
            )
            return ReasonedRoutePlan(
                kind: .targetDoorLocked,
                worldPath: [userFoot + camFwd * 0.35, anchor],
                floorY: floorY,
                waypoints: [wp],
                reasoningTag: "已到达目标入口",
                remainingMeters: pose.position.groundDistance(anchor)
            )
        }

        // 2. Active 360° clue scan — NEVER render a fake forward path while scanning!
        // Keep the wide blue FSD corridor ribbon steady during brief stationary sign-check pauses (`testV21`).
        if isSweeping {
            return ReasonedRoutePlan(
                kind: .scanningAround,
                worldPath: [],
                floorY: floorY,
                waypoints: [],
                reasoningTag: "原地环视找线索 · 未确认方向前不盲目引路",
                remainingMeters: nil
            )
        }

        // 3. Active front hazard or honest stop — short clipped stop boundary in 3D world space.
        if honestStopped || hasActiveFrontHazard(at: pose) {
            let stopDist = max(0.65, min(1.45, (stepGate.nearestCenterMeters(at: pose) ?? 1.25) - 0.15))
            let p0 = userFoot + camFwd * 0.40
            let pEnd = userFoot + camFwd * stopDist
            let wp = ReasonedRoutePlan.WaypointLabel(
                worldPos: V3(pEnd.x, floorY + 0.55, pEnd.z),
                text: honestStopped ? "线索不足 · 安全停步" : "前方受阻 · 请停步",
                isDestination: false
            )
            return ReasonedRoutePlan(
                kind: .blockedStop,
                worldPath: [p0, (p0 + pEnd) * 0.5, pEnd],
                floorY: floorY,
                waypoints: [wp],
                reasoningTag: honestStopped ? "四周无线索 · 安全停步" : "障碍/限制保护 · 已停步",
                remainingMeters: stopDist,
                stopLineDistanceMeters: stopDist
            )
        }

        // 4. Deductive turn clothoid anchored on the real 3D floor plane from feet into target direction!
        if let turn = pendingTurn {
            let signedDeg: Double = turn.direction == .around ? 165 : (turn.direction == .left ? -turn.targetDegrees : turn.targetDegrees)
            let goalHeading = turnAngle(turn.originHeading + signedDeg)
            let goalRad = goalHeading * .pi / 180.0
            let goalFwd = V3(sin(goalRad), 0, -cos(goalRad))
            let remainingDelta = turnAngle(goalHeading - pose.heading)
            let p0 = userFoot + camFwd * 0.72
            let bendReach = abs(remainingDelta) > 45 ? 2.15 : 1.75
            let apex = userFoot + camFwd * bendReach
            let p2 = apex + goalFwd * 1.90
            let p3 = apex + goalFwd * 5.20
            let path = cubicBezier(p0, apex, p2, p3, steps: 36)
            let arrowGlyph = turn.direction == .around ? "↶" : (turn.direction == .left ? "↰" : "↱")
            let wp = ReasonedRoutePlan.WaypointLabel(
                worldPos: V3((apex.x + p2.x) * 0.5, floorY + 0.92, (apex.z + p2.z) * 0.5),
                text: "\(arrowGlyph) \(turn.label)",
                isDestination: false
            )
            return ReasonedRoutePlan(
                kind: .signDirectedTurn,
                worldPath: path,
                floorY: floorY,
                waypoints: [wp],
                reasoningTag: "推理转向 · \(turn.label)",
                remainingMeters: nil
            )
        }

        // 5. Verified corridor / step route anchored to ARKit wall axis & corridor centerline (0.72m..9.5m floor carpet).
        // Keep `corridorInertiaHeading` alive across brief VLM sign checks & post-turn transitions so the wide blue FSD ribbon NEVER blinks off!
        let corridorInertiaHeading: Double? = {
            if let corr = lastKnownCorridor,
               corr.pose.id.sameWorld(pose.id),
               pose.time - corr.time <= 25.0,
               abs(turnAngle(corr.heading - pose.heading)) <= 42.0 {
                return corr.heading
            }
            return bestRememberedOpenCorridor(near: pose.heading, maxAbsDelta: 36.0, at: pose)
        }()
        let hasConfirmedCorridor = stepGate.activePermit != nil
            || activeGoal != nil
            || corridorInertiaHeading != nil
            || (latestScene.map { pose.time - $0.pose.time <= 18.0 && $0.fact.confirmsClearCenterAhead } ?? false)
        guard hasConfirmedCorridor else {
            return ReasonedRoutePlan(
                kind: .scanningAround,
                worldPath: [],
                floorY: floorY,
                waypoints: [],
                reasoningTag: "正在识别前方通道与路牌…",
                remainingMeters: nil
            )
        }

        let corridorHeading: Double = stepGate.activePermit?.targetHeading
            ?? activeGoal?.heading
            ?? corridorInertiaHeading
            ?? pose.heading
        let corrRad = corridorHeading * .pi / 180.0
        let corrFwd = V3(sin(corrRad), 0, -cos(corrRad))
        let corrRight = V3(cos(corrRad), 0, sin(corrRad))
        let lateralCenterShift: Double = {
            let wallShift: Double = {
                if let lw = stepGate.latestLeftWallMeters, let rw = stepGate.latestRightWallMeters,
                   lw >= 0.30 && lw <= 2.8, rw >= 0.30 && rw <= 2.8, (lw + rw) >= 1.2 && (lw + rw) <= 4.4 {
                    return max(-0.60, min(0.60, (rw - lw) * 0.45))
                }
                if let lw = stepGate.latestLeftWallMeters, lw < 0.72 { return min(0.36, 0.80 - lw) }
                if let rw = stepGate.latestRightWallMeters, rw < 0.72 { return -min(0.36, 0.80 - rw) }
                return 0
            }()
            if let ped = activeFastPedestrian, pose.time - ped.seenAt <= 1.8, !ped.isCloseStop {
                let pedBias = ped.side < 0 ? 0.36 : -0.36
                return max(-0.65, min(0.65, wallShift + pedBias))
            }
            return wallShift
        }()
        // Rock-solid forward reach for the FSD corridor carpet:
        // NEVER let a single noisy monocular floor-reflection feature point clamp an open corridor ribbon down to a 2.2m stub!
        let maxClear: Double = {
            if let blockingPlane = stepGate.latestFrontBlockingPlaneMeters, blockingPlane >= 0.45 {
                return max(1.10, min(8.5, blockingPlane - 0.25))
            }
            if stepGate.latestHasDepthMap {
                return max(2.4, min(9.5, (stepGate.nearestCenterMeters(at: pose) ?? 9.5) - 0.35))
            }
            if let openD = stepGate.latestOpenForwardDepthMeters, openD >= 4.5 {
                return min(9.5, max(5.5, openD))
            }
            return 8.5
        }()
        let isSingleStep = stepGate.activePermit?.pace == .singleCautiousStep && activeGoal?.kind != .corridorDirection
        // Early proactive junction / end-wall stop-line clamping:
        // Anchor the thin red stop line directly at the true physical stopped position (cross-corridor center,
        // compensating +0.35m for human braking & camera-to-floor perspective) and NEVER paint prematurely beyond 6.5m!
        let upcomingWallStopDist: Double? = {
            var best: Double? = nil
            if let wallDist = stepGate.stableVisualWallStopMeters(at: pose) {
                let anchored = wallDist - 0.90
                if anchored <= 6.5 {
                    best = max(1.05, anchored)
                }
            }
            if let jStop = upcomingJunctionStopPos, pose.time - jStop.time <= 10.0 {
                let rel = jStop.position - pose.position
                let ahead = rel.x * corrFwd.x + rel.z * corrFwd.z + 0.35
                if (0.95...6.5).contains(ahead) {
                    best = best.map { min($0, ahead) } ?? ahead
                }
            }
            if best == nil, let latest = latestScene,
               latest.pose.id.sameWorld(pose.id),
               pose.time - latest.pose.time <= 4.5,
               abs(turnAngle(latest.pose.heading - pose.heading)) <= 26.0,
               (latest.fact.corridorLayout == .forkOrJunction
                || latest.fact.corridorLayout == .turnLeft
                || latest.fact.corridorLayout == .turnRight
                || latest.fact.corridorLayout == .deadEndOrWall) {
                best = min(3.45, max(1.25, maxClear - 0.25))
            }
            return best
        }()
        let baseReach = isSingleStep ? min(2.6, maxClear) : maxClear
        let reach = upcomingWallStopDist.map { min(baseReach, $0) } ?? baseReach

        let p0 = userFoot + camFwd * 0.72
        let centerAnchor = userFoot + corrRight * lateralCenterShift
        let p1 = centerAnchor + corrFwd * min(2.4, reach * 0.32)
        let p2 = centerAnchor + corrFwd * (reach * 0.68)
        let p3 = centerAnchor + corrFwd * reach
        let path = cubicBezier(p0, p1, p2, p3, steps: 36)

        var labels: [ReasonedRoutePlan.WaypointLabel] = []
        let reasonText = upcomingWallStopDist != nil ? "前方路口 · 此处停步观察" : (roomTrail.lastVerdictSummary ?? activeGoal?.label ?? "沿走廊探索线索")
        if reach >= 2.2 {
            let midPt = centerAnchor + corrFwd * min(3.1, reach * 0.75)
            labels.append(.init(worldPos: V3(midPt.x, floorY + 0.82, midPt.z), text: reasonText, isDestination: false))
        }
        return ReasonedRoutePlan(
            kind: .corridorExploration,
            worldPath: path,
            floorY: floorY,
            waypoints: labels,
            reasoningTag: upcomingWallStopDist != nil ? "前方路口停止线 · 到线停步观察" : "通道已核验 · \(reasonText)",
            remainingMeters: upcomingWallStopDist,
            stopLineDistanceMeters: upcomingWallStopDist
        )
    }

    func hasActiveFrontHazard(at pose: FramePose) -> Bool {
        if let h = stepGate.latestHazard(at: pose, visuallyEmptyCorridor: visuallyEmptyCorridor(at: pose)), h != .drop { return true }
        if restrictionBlocks(pose) { return true }
        // Never flash red `.blockedStop` over a live walking corridor on a single stale VLM frame!
        if stepGate.activePermit == nil,
           let latest = latestScene, latest.pose.id.sameWorld(pose.id), pose.time - latest.pose.time <= 4.5,
           abs(turnAngle(latest.pose.heading - pose.heading)) <= 26 {
            // Corridor steps allow cautious white-cane traversal — keep the blue guidance line instead of a red stop wall!
            return latest.fact.hasClosureOrWarning || latest.fact.corridorLayout == .deadEndOrWall
        }
        return false
    }

    func isInCautiousStepsZone(at pose: FramePose) -> Bool {
        pose.time <= cautiousStepsUntil
    }

    /// Unified early step/stair caution handler invoked by instant OCR floor strips (`小心台阶 / WATCH THE STEP`),
    /// fast 18ms Apple Vision stairs classification, VLM `stepsVisible`, and near-field `.drop`.
    /// NEVER forces a 360° "扫到平坦通道" sweep and NEVER forbids walking — warns immediately and lets the user
    /// traverse corridor steps carefully with their white cane!
    mutating func ingestStepWarning(source: String, at pose: FramePose) -> OfflineCue? {
        guard journey.stage != .arrived, pose.normal, !checkArrivalHold(at: pose) else { return nil }
        if case .seekingTransfer = crossFloorPhase {
            return enterTransferArrival(via: "楼梯", at: pose)
        }
        let alreadyWarnedHere: Bool = {
            guard let prev = lastStepWarning else { return false }
            let recent = (pose.time - prev.time) < 9.0
            let samePlace = prev.pose.id.sameWorld(pose.id) && prev.pose.position.groundDistance(pose.position) < 3.5
            return recent && samePlace
        }()
        cautiousStepsUntil = max(cautiousStepsUntil, pose.time + 9.5)
        if alreadyWarnedHere {
            return nil
        }
        // Gently pause fast auto-cruise permit on FIRST sight of a new stair edge so the user slows down,
        // while keeping `activeGoal` and forward corridor orientation intact (NEVER spin into a 360° sweep!).
        _ = stepGate.invalidate(at: pose.time, reason: .stairs)
        lastStepWarning = (pose, pose.time)
        log(pose.time, "steps.caution", "source=\(source)")
        return emit(
            OfflineCue(
                kind: .inspect,
                text: "小心台阶，慢走用白杖探边。",
                interrupt: true,
                haptic: "warning"
            ),
            at: pose.time,
            cooldown: 3.5,
            force: true
        )
    }

    private mutating func recordOpenCorridor(heading: Double, at pose: FramePose) {
        guard pose.normal else { return }
        recentOpenCorridorHeadings.removeAll {
            pose.time - $0.time > 40.0 || pose.position.groundDistance($0.position) > 3.2
        }
        if let idx = recentOpenCorridorHeadings.firstIndex(where: { abs(turnAngle($0.heading - heading)) <= 16.0 && pose.position.groundDistance($0.position) <= 1.8 }) {
            recentOpenCorridorHeadings[idx] = (heading, pose.position, pose.time)
        } else {
            recentOpenCorridorHeadings.append((heading, pose.position, pose.time))
        }
    }

    private mutating func recordExcludedWingArrow(_ arrow: SignArrow, boardHeading: Double, at pose: FramePose) {
        guard pose.normal else { return }
        let offset: Double? = switch arrow {
        case .left, .upperLeft, .lowerLeft: -80
        case .right, .upperRight, .lowerRight: 80
        default: nil
        }
        guard let offset else { return }
        let excludedH = turnAngle(boardHeading + offset)
        excludedCorridorHeadings.removeAll {
            pose.time - $0.time > 50.0 || pose.position.groundDistance($0.position) > 3.5
        }
        if !excludedCorridorHeadings.contains(where: { abs(turnAngle($0.heading - excludedH)) <= 22.0 && pose.position.groundDistance($0.position) <= 2.5 }) {
            excludedCorridorHeadings.append((excludedH, pose.position, pose.time))
        }
    }

    private mutating func recordExcludedCorridorHeading(_ heading: Double, at pose: FramePose) {
        let excludedH = turnAngle(heading)
        excludedCorridorHeadings.removeAll {
            pose.time - $0.time > 65.0 || pose.position.groundDistance($0.position) > 3.5
        }
        if !excludedCorridorHeadings.contains(where: { abs(turnAngle($0.heading - excludedH)) <= 22.0 && pose.position.groundDistance($0.position) <= 2.5 }) {
            excludedCorridorHeadings.append((excludedH, pose.position, pose.time))
        }
    }

    private mutating func clearExcludedCorridorHeading(near heading: Double, radius: Double = 24.0) {
        excludedCorridorHeadings.removeAll { abs(turnAngle($0.heading - heading)) <= radius }
    }

    private mutating func clearRestrictionHeading(near heading: Double, radius: Double = 28.0) {
        if let rest = activeRestrictionHeading, abs(turnAngle(rest.heading - heading)) <= radius {
            activeRestrictionHeading = nil
        }
    }

    private static func hasCorridorClosureWording(in lines: [SignLine]) -> Bool {
        let joined = SignParser.normalize(lines.filter { $0.confidence >= 0.28 }.map(\.text).joined(separator: " "))
        guard !joined.isEmpty else { return false }
        return joined.range(
            of: #"临时封闭|暂不开放|暂停开放|封闭施工|正在施工|前方施工|禁止通行|请勿通行|此路不通|请绕行|施工围挡|\b(?:UNDER\s+CONSTRUCTION|TEMPORARILY\s+CLOSED|AREA\s+CLOSED|ROAD\s+CLOSED|CORRIDOR\s+CLOSED|DO\s+NOT\s+CROSS|NO\s+THOROUGHFARE|DETOUR)\b"#,
            options: .regularExpression
        ) != nil
    }

    private func isExcludedCorridorHeading(_ heading: Double, at pose: FramePose) -> Bool {
        excludedCorridorHeadings.contains { item in
            pose.time - item.time <= 65.0
                && pose.position.groundDistance(item.position) <= 3.2
                && abs(turnAngle(item.heading - heading)) <= 18.0
        }
    }

    private func bestRememberedOpenCorridor(near referenceHeading: Double, maxAbsDelta: Double = 85.0, at pose: FramePose) -> Double? {
        let valid = recentOpenCorridorHeadings.filter { item in
            pose.time - item.time <= 40.0
                && pose.position.groundDistance(item.position) <= 2.8
                && abs(turnAngle(item.heading - referenceHeading)) <= maxAbsDelta
                && abs(turnAngle(item.heading - pose.heading)) >= 16.0
        }
        let nonExcluded = valid.filter { !isExcludedCorridorHeading($0.heading, at: pose) }
        let pool = nonExcluded.isEmpty ? valid : nonExcluded
        return pool.min(by: { abs(turnAngle($0.heading - referenceHeading)) < abs(turnAngle($1.heading - referenceHeading)) })?.heading
    }

    private mutating func markClueFound(at pose: FramePose) {
        needsInitialClueSweep = false
        lastCluePose = pose
        honestStopped = false
    }

    private func visuallyEmptyCorridor(at pose: FramePose) -> Bool {
        guard let scene = latestScene,
              scene.pose.normal, scene.pose.id.sameWorld(pose.id) else { return false }
        let received = latestSceneReceivedAt ?? scene.pose.time
        guard (0...6.5).contains(pose.time - received),
              (0...14.0).contains(pose.time - scene.pose.time),
              scene.pose.sameView(as: pose, within: 26) else { return false }
        return scene.fact.confirmsEmptyStraightCorridor
    }

    /// Canonical content fingerprint for a multi-item wall signboard (e.g. `"SC231|SC236|SC238-SC248"` or `"BLOCK:B|D"`),
    /// so an already-checked irrelevant wall board is recognized instantly even from oblique angles or 5m away!
    static func boardContentFingerprint(from ocrLines: [SignLine]) -> String? {
        let usable = ocrLines.filter { $0.confidence >= 0.30 && !SignParser.isNoiseOrPosterLine($0.text) }
        guard !usable.isEmpty else { return nil }
        var tokens: Set<String> = []
        for line in usable {
            for r in SignParser.extractRoomRanges(in: line.text, arrow: nil, for: .room("000"), flexiblePrefix: true) {
                tokens.insert(SignParser.normalize(r.text))
            }
            for code in SignParser.plausibleWayfindingRoomCodes(in: [line.text]) {
                tokens.insert(SignParser.normalize(code))
            }
        }
        if !tokens.isEmpty {
            return tokens.sorted().prefix(4).joined(separator: "|")
        }
        return nil
    }

    private func matchesCheckedBoardFingerprint(_ ocrLines: [SignLine], at pose: FramePose) -> Bool {
        guard !ocrLines.isEmpty, let fp = Self.boardContentFingerprint(from: ocrLines) else { return false }
        let fpTokens = Set(fp.split(separator: "|").map(String.init))
        guard !fpTokens.isEmpty else { return false }
        return checkedIrrelevantBoardFingerprints.contains { item in
            guard pose.time - item.time <= 180.0,
                  pose.position.groundDistance(item.position) <= 8.0 else { return false }
            if item.fingerprint == fp { return true }
            let itemTokens = Set(item.fingerprint.split(separator: "|").map(String.init))
            // Partial clipped re-sighting of the exact same board (e.g. seeing `SC238-SC248` or `SC236` on the right edge!).
            return !fpTokens.intersection(itemTokens).isEmpty
        }
    }

    func isInPostTurnOrSignQuietWindow(at pose: FramePose) -> Bool {
        (pose.time - lastTurnCompletedAt < 4.5) || (pose.time - lastDecodedSignAt < 5.5)
    }

    func alreadyCheckedIrrelevantSign(at pose: FramePose, ocrLines: [SignLine] = []) -> Bool {
        if matchesCheckedBoardFingerprint(ocrLines, at: pose) { return true }
        if checkedIrrelevantSigns.contains(where: { item in
            pose.time - item.time <= 60.0
                && abs(turnAngle(item.heading - pose.heading)) <= 42.0
                && pose.position.groundDistance(item.position) <= 2.4
        }) { return true }
        if announcedIrrelevantDirectories.contains(where: { item in
            pose.time - item.time <= 120.0
                && abs(turnAngle(item.heading - pose.heading)) <= 55.0
                && pose.position.groundDistance(item.position) <= 4.5
        }) { return true }
        return false
    }

    /// True when a board/directory at this heading & position (or with the same printed room-range fingerprint!)
    /// has ALREADY been read, reported irrelevant, or listed without an arrow — preventing infinite `sign.boardFocus`
    /// and `[clipped]` re-focus loops!
    private func alreadyProcessedBoardOrSign(at pose: FramePose, ocrLines: [SignLine] = []) -> Bool {
        if alreadyCheckedIrrelevantSign(at: pose, ocrLines: ocrLines) { return true }
        if announcedListedRanges.contains(where: { item in
            pose.time - item.time <= 45.0
                && abs(turnAngle(item.heading - pose.heading)) <= 40.0
                && pose.position.groundDistance(item.position) <= 2.5
        }) { return true }
        return false
    }

    private static func looksLikeMultiItemDirectionalSign(_ ocrLines: [SignLine], for target: Destination) -> Bool {
        let usable = ocrLines.filter { $0.confidence >= 0.35 && !SignParser.isNoiseOrPosterLine($0.text) }
        guard !usable.isEmpty else { return false }
        let joined = SignParser.normalize(usable.map(\.text).joined(separator: " "))
        if joined.range(of: #"[←→↑⬅➡⬆]"#, options: .regularExpression) != nil { return true }
        if joined.range(of: #"\b(?:DIRECTORY|DIRECTORIES|FLOOR\s*PLAN|STAFF\s+OFFICES|MEETING\s+ROOM|CLASSROOM|CLASSROOMS|COMPUTER\s+LABORATORY|TECHNICIAN\s+OFFICE)\b|目录|目錄|导览|導覽|平面图|会议室|办公室|实验室"#, options: .regularExpression) != nil {
            return true
        }
        if SignParser.distinctRoomCodes(in: usable.map(\.text)).count >= 2 { return true }
        if usable.contains(where: { !SignParser.extractRoomRanges(in: $0.text, arrow: nil, for: target, flexiblePrefix: true).isEmpty }) {
            return true
        }
        let ceilingNonTarget = usable.filter { line in
            guard !line.bounds.isEmpty, line.bounds.minY >= 0.68, line.bounds.height <= 0.14 else { return false }
            let repaired = SignParser.repairOfflineOCRText(line.text, for: target)
            return !SignParser.analyze([SignLine(repaired, confidence: 1)], for: target).isMatch
        }
        return ceilingNonTarget.count >= 2
    }

    mutating func consumeFreshSceneRequest() -> Bool {
        guard needsFreshScene else { return false }
        needsFreshScene = false
        return true
    }

    mutating func consumeTargetSignRequest() -> Bool {
        guard needsTargetSignCheck else { return false }
        needsTargetSignCheck = false
        return true
    }

    private func isAwaitingBoardReadout(at pose: FramePose) -> Bool {
        guard let pb = pendingBoardReadout else { return false }
        return pose.time <= pb.until
            && pose.position.groundDistance(pb.position) <= 1.8
            && abs(turnAngle(pb.heading - pose.heading)) <= 35.0
    }

    private func turnProgress(_ turn: PendingTurn, at heading: Double) -> Double {
        let delta = turnAngle(heading - turn.originHeading)
        switch turn.direction {
        case .left: return -delta
        case .right: return delta
        case .around: return abs(delta)
        }
    }

    private mutating func checkArrivalHold(at pose: FramePose) -> Bool {
        guard journey.action?.confirmsDestination == true, let hold = arrivalHoldPose else {
            return false
        }
        let maxHoldRadius: Double = (targetDoorApproach?.stage == .atDoorThreshold || targetDoorApproach?.stage == .enteredDoorway) ? 3.5 : 2.5
        if !hold.id.sameWorld(pose.id) || hold.position.groundDistance(pose.position) > maxHoldRadius {
            arrivalHoldPose = nil
            targetDoorApproach = nil
            return false
        }
        return true
    }

    /// Resolve the best available detour side (`.left` or `.right`) using explicit visual hints, 3D NearField clearance,
    /// VLM passable aisle, and previously-failed detour memory so we NEVER freeze in front of an obstacle!
    private func resolveDetourSide(at pose: FramePose, explicit: SceneRegion = .none, excluding: TurnDirection? = nil) -> TurnDirection {
        func pick(_ region: SceneRegion) -> TurnDirection? {
            if region == .left && excluding != .left { return .left }
            if region == .right && excluding != .right { return .right }
            return nil
        }
        if let s = pick(explicit) { return s }
        if let s = pick(stepGate.openDetourSide(at: pose)) { return s }
        if let scene = latestScene, pose.time - scene.pose.time <= 4.5,
           abs(turnAngle(scene.pose.heading - pose.heading)) <= 32,
           let s = pick(scene.fact.passableAisle) {
            return s
        }
        // If we are actively approaching a locked destination doorway (`125606_301.3.jpg`: open restroom on left,
        // blank white wall on right), NEVER detour AWAY from the doorway into a featureless wall!
        if let approach = targetDoorApproach {
            let doorBearing = turnAngle((approach.anchorWorldPos - pose.position).heading - pose.heading)
            if doorBearing <= -12.0 && excluding != .left { return .left }
            if doorBearing >= 12.0 && excluding != .right { return .right }
        }
        let lRoom = min(stepGate.latestLeftWallMeters ?? 2.4, stepGate.latestLeftSideObstacleMeters ?? 2.4)
        let rRoom = min(stepGate.latestRightWallMeters ?? 2.4, stepGate.latestRightSideObstacleMeters ?? 2.4)
        if lRoom >= rRoom + 0.15 && excluding != .left { return .left }
        if rRoom >= lRoom + 0.15 && excluding != .right { return .right }
        if excluding == .left { return .right }
        return .left
    }

    /// Initiate a 2-leg world-space detour around a blocking glass partition, pillar, furniture, or wall corner
    /// (`turningOut -> walkingAround -> rejoiningGoal`) while preserving any locked `targetDoorApproach`!
    private mutating func beginObstacleDetour(
        side: TurnDirection,
        obstacleDist: Double,
        isGlass: Bool,
        at pose: FramePose,
        priorTriedLeft: Bool = false,
        priorTriedRight: Bool = false,
        allowImmediateSideFlip: Bool = false
    ) -> OfflineCue? {
        guard pendingTurn == nil, activeSweep == nil,
              obstacleDetour?.stage != .turningOut,
              obstacleDetour?.stage != .rejoiningGoal else { return nil }
        if !allowImmediateSideFlip && pose.time - lastDetourStartedAt < 4.0 {
            return nil
        }
        let chosen: TurnDirection = (side == .right) ? .right : .left
        let wasWalkingVerifiedCorridor = activeGoal?.kind == .corridorDirection
            && stepGate.activePermit?.pace == .continuousCorridor
        let shouldRejoin = (targetDoorApproach != nil) || wasWalkingVerifiedCorridor
        _ = stepGate.invalidate(at: pose.time, reason: .obstacle)
        activeSweep = nil
        honestStopped = false
        lastDetourStartedAt = pose.time
        lastEmergencyAt = pose.time
        let floorY = calibratedFloorY(at: pose)
        let hRad = pose.heading * .pi / 180.0
        let obsPos = V3(pose.position.x + sin(hRad) * max(0.55, obstacleDist), floorY, pose.position.z - cos(hRad) * max(0.55, obstacleDist))
        let originalHeading = targetDoorApproach.map {
            pose.position.groundDistance($0.anchorWorldPos) >= 0.35
                ? ($0.anchorWorldPos - pose.position).heading
                : $0.doorHeading
        } ?? activeGoal?.heading ?? pose.heading
        let closeGlass = isGlass && obstacleDist <= 1.00
        let turnDeg: Double = closeGlass ? 60.0 : (isGlass ? 46.0 : 42.0)
        let stopDeg: Double = closeGlass ? 46.0 : (isGlass ? 34.0 : 30.0)
        let detourHeading = turnAngle(pose.heading + (chosen == .left ? -turnDeg : turnDeg))
        obstacleDetour = ObstacleDetourState(
            stage: .turningOut,
            obstacleWorldPos: obsPos,
            originalHeading: originalHeading,
            detourSide: chosen,
            detourHeading: detourHeading,
            startedAt: pose.time,
            startedPos: pose.position,
            clearedDistanceMeters: isGlass ? 1.55 : 1.35,
            isGlassBarrier: isGlass,
            shouldRejoinOriginalHeading: shouldRejoin,
            triedLeft: priorTriedLeft || chosen == .left,
            triedRight: priorTriedRight || chosen == .right
        )
        let sideWord = chosen == .left ? "左" : "右"
        beginGuidedTurn(
            chosen,
            from: pose,
            targetDegrees: turnDeg,
            stopDegrees: stopDeg,
            label: isGlass ? "绕开玻璃墙找门" : "向\(sideWord)绕开障碍",
            setsCorridorGoalOnFinish: false,
            isAimingAtSighting: true,
            forceOverride: true
        )
        log(pose.time, "detour.start", "side=\(chosen.rawValue) glass=\(isGlass) dist=\(String(format: "%.2f", obstacleDist)) rejoin=\(shouldRejoin)")
        let text: String
        if isGlass && obstacleDist <= 0.90 {
            text = "停！前方玻璃墙，先退半步向\(sideWord)转找门，到位叫停。"
        } else if isGlass {
            text = "停！前方玻璃墙，向\(sideWord)转找旁边的门，到位叫停。"
        } else {
            text = "停！前方有障碍，向\(sideWord)转绕开，到位叫停。"
        }
        return emit(OfflineCue(kind: .turn, text: text, interrupt: true, haptic: "warning"), at: pose.time, cooldown: 0, force: true)
    }

    /// Instant 0ms warning & smart detour planner when eye-level glass door / partition safety decals fill the frame.
    /// Immediately plans a bypass turn when an open doorway side is visible OR when a fixed glass partition stays blocked!
    mutating func ingestGlassDoorWarning(region: SceneRegion, openSide: SceneRegion = .none, at pose: FramePose) -> OfflineCue? {
        guard journey.stage != .arrived, pose.normal, !checkArrivalHold(at: pose),
              pendingTurn == nil, activeSweep == nil, obstacleDetour == nil,
              pose.time - lastGlassDoorWarnAt >= 3.2 else { return nil }
        lastGlassDoorWarnAt = pose.time
        if region == .center {
            _ = stepGate.invalidate(at: pose.time, reason: .obstacle)
            log(pose.time, "hazard.glassDoor", "region=center openSide=\(openSide.rawValue)")
            let knownOpen = openSide != .none ? openSide : stepGate.openDetourSide(at: pose)
            // 1. Open doorway clearly visible beside this glass partition (e.g. left open double door) -> detour immediately!
            if knownOpen == .left || knownOpen == .right {
                lastGlassBarrierSpot = nil
                return beginObstacleDetour(side: knownOpen == .left ? .left : .right, obstacleDist: 1.15, isGlass: true, at: pose)
            }
            // 2. Second hit at the SAME glass barrier (>= 3.0s later, moved < 0.80m) -> it's a FIXED glass wall, NEVER loop "轻探推开"!
            if let prev = lastGlassBarrierSpot,
               pose.time - prev.time >= 3.0,
               pose.time - prev.time <= 25.0,
               prev.position.groundDistance(pose.position) <= 0.80 {
                lastGlassBarrierSpot = nil
                let side = resolveDetourSide(at: pose, explicit: knownOpen)
                return beginObstacleDetour(side: side, obstacleDist: 0.95, isGlass: true, at: pose)
            }
            lastGlassBarrierSpot = (pose.position, pose.time)
            let hintSide = resolveDetourSide(at: pose) == .left ? "左" : "右"
            if targetDoorApproach != nil {
                return emit(
                    OfflineCue(
                        kind: .emergencyStop,
                        text: "停！前方玻璃门，轻探能否推开，打不开向\(hintSide)绕过。",
                        interrupt: true,
                        haptic: "warning"
                    ),
                    at: pose.time,
                    cooldown: 3.5,
                    force: true
                )
            }
            return emit(
                OfflineCue(
                    kind: .emergencyStop,
                    text: "停！前方玻璃门，轻探门框向\(hintSide)绕过。",
                    interrupt: true,
                    haptic: "warning"
                ),
                at: pose.time,
                cooldown: 3.5,
                force: true
            )
        }
        let avoidWord = region == .left ? "向右" : "向左"
        let sideWord = region == .left ? "左侧" : "右侧"
        log(pose.time, "hazard.glassDoor", "region=\(region.rawValue)")
        return emit(
            OfflineCue(
                kind: .status,
                text: "\(avoidWord)避让，\(sideWord)玻璃门。",
                interrupt: false,
                haptic: nil
            ),
            at: pose.time,
            cooldown: 4.0
        )
    }

    private func doorThresholdGuidanceText(doorStatus: DoorVisibility, label: String? = nil) -> String {
        let name = label ?? destinationText
        if journey.searchTarget == .facility(.lift) && doorStatus != .openWalkable {
            return "正前方是「\(name)」门外，请停步按呼梯键，等门开后再进。"
        }
        switch doorStatus {
        case .openWalkable:
            return "正前方就是「\(name)」敞开的门，请用白杖轻探左右门框，向前迈两步真正进门。"
        case .closedDoor:
            return "正前方就是「\(name)」关着的门，还没进门，请轻探门把手推门进入。"
        case .glassDoor:
            return "正前方是「\(name)」玻璃门，还没进门，请先用白杖轻探门框与把手后再进。"
        case .none:
            return "正前方就是「\(name)」门口位置，还没进门，请用白杖轻探左右门框确认门开着再迈步进门。"
        }
    }

    /// Hard visual proximity check preventing premature far-away arrival declarations when dead-reckoned distance
    /// runs out while the camera is STILL seeing a small distant plaque (e.g. `SC336` at 4.5m with `h=0.02, w=0.06`).
    private func isTargetPlaqueVisuallyStillFar(
        _ approach: TargetDoorApproachState,
        at pose: FramePose,
        entrance: EntranceProximity? = nil
    ) -> Bool {
        if case .nearby = entrance { return false }
        // Overhead/blade plaque rising to the very top edge (`top <= 0.15`) means the user stepped right underneath it.
        if let top = approach.lastSightingBoxTop, top <= 0.15 { return false }
        // Close centered VLM doorway corroborated by close NearField distance proves true door reach.
        if let s = latestScene, pose.time - s.pose.time <= 3.5,
           s.fact.doorStatus != .none, s.fact.doorRegion == .center,
           let nearM = stepGate.nearestCenterMeters(at: pose), nearM <= 1.45 {
            return false
        }
        // 1. Fresh nearby sighting still small -> definitely still far away!
        if pose.time - approach.lastSightingAt <= 4.5,
           let lastPose = approach.lastSightingPose,
           lastPose.id.sameWorld(pose.id),
           lastPose.position.groundDistance(pose.position) <= 1.35,
           let h = approach.lastSightingBoxH,
           let w = approach.lastSightingBoxW {
            let maxW = max(w, approach.peakBoxW)
            let maxH = max(h, approach.peakBoxH)
            return maxW < 0.105 || (maxH < 0.038 && maxW < 0.115)
        }
        // 2. Even if OCR dropped frames while walking down a long hallway, NEVER blindly declare arrival
        // on a straight-ahead doorway when we have NEVER seen a door (`doorStatus == .none`) AND the plaque was ONLY ever seen tiny!
        if approach.firstSightingScale != nil,
           approach.doorStatus == .none,
           approach.sideWall == .none,
           approach.peakBoxW < 0.075,
           approach.peakBoxH < 0.028 {
            return true
        }
        return false
    }

    /// 4-stage last-meter doorway approach & entry engine (`aligningToDoor -> walkingToDoor -> atDoorThreshold -> enteredDoorway`).
    /// Uses scale-free pinhole growth (`D2 = d * s1 / (s2 - s1)`), calibrated metric bounds, 2-view ARKit triangulation,
    /// and a hard visual-proximity gate so far plaques (like 8m classroom signs) NEVER prematurely declare arrival!
    mutating func beginOrUpdateTargetDoorApproach(
        box: ImageBox?,
        entrance: EntranceProximity?,
        doorHint: DoorVisibility,
        labelOverride: String? = nil,
        capturePose: FramePose,
        nowPose: FramePose
    ) -> OfflineCue? {
        lastOutsideTargetPlaqueAt = nowPose.time
        let name = labelOverride ?? destinationText
        let freshCenteredDoor: DoorVisibility = {
            if let s = latestScene,
               s.fact.doorStatus != .none,
               s.fact.doorRegion == .center,
               nowPose.time - s.pose.time <= 4.0,
               abs(turnAngle(s.pose.heading - nowPose.heading)) <= 32 {
                return s.fact.doorStatus
            }
            return .none
        }()
        let resolvedDoor: DoorVisibility = doorHint != .none
            ? doorHint
            : (targetDoorApproach?.doorStatus ?? freshCenteredDoor)
        let floorY = calibratedFloorY(at: nowPose)
        let confirmedEntrance: EntranceProximity = {
            if case .unmeasured(let id) = entrance { return .unmeasured(id) }
            if case .nearby(let id) = entrance { return .nearby(id) }
            return .nearby(0)
        }()

        // Case A: Point-blank / pre-confirmed nearby entrance without image box (e.g. close-up icon or synthetic test).
        if box == nil {
            if case .distant = entrance {
                _ = stepGate.invalidate(at: nowPose.time, reason: .targetChanged)
                let fwdRad = nowPose.heading * .pi / 180.0
                let fwd = V3(sin(fwdRad), 0, -cos(fwdRad))
                let anchor = V3(nowPose.position.x + fwd.x * 2.3, floorY, nowPose.position.z + fwd.z * 2.3)
                targetDoorApproach = TargetDoorApproachState(
                    stage: .walkingToDoor,
                    anchorWorldPos: anchor,
                    approachNormal: fwd,
                    doorHeading: nowPose.heading,
                    firstSightingPose: capturePose,
                    firstSightingRay: nil,
                    triangulated: false,
                    doorStatus: resolvedDoor
                )
                journey.observe(WayfindingSigns(target: .plate), entrance: entrance)
                activeGoal = ActiveGoal(heading: nowPose.heading, kind: .targetPlaque, label: "走向\(name)门口", setAt: nowPose)
                needsFreshScene = true
                let text = "正前方约两米是「\(name)」，请向前靠近。"
                return emit(OfflineCue(kind: .routeClue, text: text, interrupt: false, haptic: "guidance"), at: nowPose.time, cooldown: 4.0)
            }
            _ = stepGate.invalidate(at: nowPose.time, reason: .targetChanged)
            let fwdRad = nowPose.heading * .pi / 180.0
            let fwd = V3(sin(fwdRad), 0, -cos(fwdRad))
            let anchor = V3(nowPose.position.x + fwd.x * 0.85, floorY, nowPose.position.z + fwd.z * 0.85)
            targetDoorApproach = TargetDoorApproachState(
                stage: .atDoorThreshold,
                anchorWorldPos: anchor,
                approachNormal: fwd,
                doorHeading: nowPose.heading,
                firstSightingPose: capturePose,
                firstSightingRay: nil,
                triangulated: false,
                doorStatus: resolvedDoor,
                announcedHalfway: true,
                thresholdReachedAt: nowPose.time,
                thresholdPose: nowPose
            )
            journey.observe(WayfindingSigns(target: .plate), entrance: confirmedEntrance)
            activeGoal = nil
            pendingTurn = nil
            activeSweep = nil
            arrivalHoldPose = nowPose
            arrivalHoldSetAt = nowPose.time
            sentArrivalSecondConfirm = false
            log(nowPose.time, "doorApproach.threshold", "target=\(name) box=nil door=\(resolvedDoor.rawValue)")
            return emit(OfflineCue(kind: .verifyArrival, text: doorThresholdGuidanceText(doorStatus: resolvedDoor, label: name), interrupt: true, haptic: "arrival"), at: nowPose.time, cooldown: 4.5)
        }

        // Case B: Real camera observation with normalized `ImageBox` -> compute 3D ray + stereo / calibrated metric anchor!
        if targetDoorApproach?.stage == .turningIntoDoorway {
            return nil
        }
        let validBox = box!
        let (u, v) = validBox.center
        let ray = capturePose.ray(u, v)
        let signHeading = ray.heading
        let inCorridorNow = journey.plannerScene == .publicCorridor
            || latestScene?.fact.environment == .corridorOrLobby
            || stepGate.activePermit?.pace == .continuousCorridor
        let resolvedSideWall: SceneRegion = {
            if let existing = targetDoorApproach?.sideWall, existing != .none { return existing }
            if inCorridorNow {
                if u < 0.34 { return .left }
                if u > 0.66 { return .right }
            }
            return .none
        }()
        let resolvedCorridorHeading: Double? = {
            if let existing = targetDoorApproach?.corridorApproachHeading { return existing }
            return resolvedSideWall != .none ? capturePose.heading : nil
        }()

        var triangulatedHit: V3? = nil
        if let prev = targetDoorApproach,
           let p0 = prev.firstSightingPose,
           let r0 = prev.firstSightingRay,
           p0.id.sameWorld(capturePose.id),
           p0.position.groundDistance(capturePose.position) >= 0.32,
           let hit = Landmark.intersection(p0.position, r0, capturePose.position, ray) {
            triangulatedHit = V3(hit.x, floorY, hit.z)
        }

        let boxH = max(0.008, validBox.bottom - validBox.top)
        let boxW = max(0.018, validBox.right - validBox.left)
        let boxTop = validBox.top
        let boxScale = max(boxW, boxH * 2.6)
        let prevPeakH = max(targetDoorApproach?.peakBoxH ?? 0, boxH)
        let prevPeakW = max(targetDoorApproach?.peakBoxW ?? 0, boxW)
        let firstScale = targetDoorApproach?.firstSightingScale ?? boxScale

        // Scale-free pinhole-growth metric ranging (`D2 = Δd * s1 / (s2 - s1)`):
        // Works for ANY physical sign font size (tiny door sticker OR giant wall sign!) as soon as the user walks >= 0.85m!
        var opticalGrowthDist: Double? = nil
        var opticalFarFloor: Double? = nil
        if let prev = targetDoorApproach,
           let p0 = prev.firstSightingPose,
           let s0 = prev.firstSightingScale,
           p0.id.sameWorld(capturePose.id) {
            let rayH = V3(ray.x, 0, ray.z)
            if rayH.length >= 0.5 {
                let deltaForward = (capturePose.position - p0.position).dot(rayH.unit)
                if deltaForward >= 0.85 {
                    if boxScale >= s0 * 1.18 {
                        opticalGrowthDist = max(0.85, min(10.5, (deltaForward * s0) / (boxScale - s0)))
                    } else if deltaForward >= 1.35 && boxScale < s0 * 1.15 {
                        // Walked >= 1.35m straight toward the sign yet its angular size barely grew -> still far away!
                        opticalFarFloor = max(4.8, min(9.5, deltaForward * 2.4))
                    }
                }
            }
        }

        let boxEstDist: Double = {
            if case .nearby = entrance { return 0.92 }
            let hDist = max(0.85, min(9.5, 0.056 / boxH))
            let wDist = max(0.85, min(9.5, 0.170 / boxW))
            var est = 0.60 * hDist + 0.40 * wDist
            if ray.y > 0.10 {
                let elevDist = max(0.85, min(6.5, 0.85 / ray.y))
                est = 0.68 * est + 0.32 * elevDist
            }
            if let opt = opticalGrowthDist {
                est = 0.78 * opt + 0.22 * est
            }
            if let floorD = opticalFarFloor {
                est = max(est, floorD)
            }
            if case .distant = entrance { est = max(est, 1.85) }
            return est
        }()

        let anchor: V3
        let isTriangulated: Bool
        if let hit = triangulatedHit {
            let triDist = nowPose.position.groundDistance(hit)
            if let opt = opticalGrowthDist, triDist < opt * 0.65 && prevPeakW < 0.105 {
                let hRad = signHeading * .pi / 180.0
                anchor = V3(capturePose.position.x + sin(hRad) * boxEstDist, floorY, capturePose.position.z - cos(hRad) * boxEstDist)
                isTriangulated = false
            } else {
                anchor = hit
                isTriangulated = true
            }
        } else {
            let hRad = signHeading * .pi / 180.0
            let rawAnchor = V3(capturePose.position.x + sin(hRad) * boxEstDist, floorY, capturePose.position.z - cos(hRad) * boxEstDist)
            if let prev = targetDoorApproach,
               prev.stage == .walkingToDoor,
               nowPose.position.groundDistance(prev.anchorWorldPos) > 1.75,
               boxH < 0.032 && boxW < 0.11,
               boxEstDist < nowPose.position.groundDistance(prev.anchorWorldPos) - 1.1 {
                // Never snap a locked 3m+ doorway anchor down to <1m on a non-close-up VLM or noisy frame!
                anchor = prev.anchorWorldPos
            } else if targetDoorApproach != nil, opticalGrowthDist != nil || opticalFarFloor != nil {
                // Trust scale-free optical growth immediately so an underestimated initial anchor pushes back accurately!
                anchor = rawAnchor
            } else if let prev = targetDoorApproach, !prev.triangulated, prev.anchorWorldPos.groundDistance(rawAnchor) <= 1.8 {
                anchor = V3(
                    prev.anchorWorldPos.x * 0.35 + rawAnchor.x * 0.65,
                    floorY,
                    prev.anchorWorldPos.z * 0.35 + rawAnchor.z * 0.65
                )
            } else {
                anchor = rawAnchor
            }
            isTriangulated = targetDoorApproach?.triangulated ?? false
        }

        let remDist = nowPose.position.groundDistance(anchor)
        let targetHeading = remDist >= 0.25 ? (anchor - nowPose.position).heading : signHeading
        let bearing = turnAngle(targetHeading - nowPose.heading)
        let normRad = targetHeading * .pi / 180.0
        let approachNormal = V3(sin(normRad), 0, -cos(normRad))
        let firstPose = targetDoorApproach?.firstSightingPose ?? capturePose
        let firstRay = targetDoorApproach?.firstSightingRay ?? ray
        let distStr = String(format: "%.1f", max(1.0, remDist))

        // If actively detouring around an obstacle (e.g. fixed glass wall blocking the destination!),
        // silently keep the 3D doorway anchor updated WITHOUT cancelling the detour or steering back into the obstacle!
        if obstacleDetour != nil {
            targetDoorApproach = TargetDoorApproachState(
                stage: .walkingToDoor,
                anchorWorldPos: anchor,
                approachNormal: approachNormal,
                doorHeading: targetHeading,
                firstSightingPose: firstPose,
                firstSightingRay: firstRay,
                firstSightingScale: firstScale,
                lastSightingPose: capturePose,
                lastSightingBoxH: boxH,
                lastSightingBoxW: boxW,
                lastSightingBoxTop: boxTop,
                lastSightingAt: nowPose.time,
                peakBoxH: prevPeakH,
                peakBoxW: prevPeakW,
                didOffsetDoorAlign: targetDoorApproach?.didOffsetDoorAlign ?? false,
                triangulated: isTriangulated,
                doorStatus: resolvedDoor,
                sideWall: resolvedSideWall,
                corridorApproachHeading: resolvedCorridorHeading,
                turnedIntoSideDoorway: targetDoorApproach?.turnedIntoSideDoorway ?? false,
                lastFineCoachAt: targetDoorApproach?.lastFineCoachAt ?? nowPose.time,
                lastFineBiasSign: targetDoorApproach?.lastFineBiasSign ?? 0,
                lastAnnouncedMeterBucket: targetDoorApproach?.lastAnnouncedMeterBucket ?? Int(remDist.rounded()),
                announcedHalfway: targetDoorApproach?.announcedHalfway ?? false
            )
            return nil
        }

        // Stage 3: Within 1.20m AND reasonably facing the doorway -> verify visual proximity & door alignment first!
        let needsSideTurnHere: Bool = {
            guard resolvedSideWall == .left || resolvedSideWall == .right,
                  resolvedDoor != .openWalkable,
                  targetDoorApproach?.turnedIntoSideDoorway != true,
                  let corrH = resolvedCorridorHeading else { return false }
            let turned = turnAngle(nowPose.heading - corrH)
            return resolvedSideWall == .left ? (turned > -38) : (turned < 38)
        }()
        let visuallyStillFarNow: Bool = {
            if case .nearby = entrance { return false }
            if boxTop <= 0.15 { return false }
            if let s = latestScene, nowPose.time - s.pose.time <= 3.5,
               s.fact.doorStatus != .none, s.fact.doorRegion == .center,
               let nearM = stepGate.nearestCenterMeters(at: nowPose), nearM <= 1.45 {
                return false
            }
            return prevPeakW < 0.105 || (prevPeakH < 0.038 && prevPeakW < 0.115)
        }()
        if remDist <= 1.20 && abs(bearing) <= 18.0 && !visuallyStillFarNow {
            _ = stepGate.invalidate(at: nowPose.time, reason: .targetChanged)
            if needsSideTurnHere {
                let isLeftWall = resolvedSideWall == .left
                targetDoorApproach = TargetDoorApproachState(
                    stage: .turningIntoDoorway,
                    anchorWorldPos: anchor,
                    approachNormal: approachNormal,
                    doorHeading: targetHeading,
                    firstSightingPose: firstPose,
                    firstSightingRay: firstRay,
                    firstSightingScale: firstScale,
                    lastSightingPose: capturePose,
                    lastSightingBoxH: boxH,
                    lastSightingBoxW: boxW,
                    lastSightingBoxTop: boxTop,
                    lastSightingAt: nowPose.time,
                    peakBoxH: prevPeakH,
                    peakBoxW: prevPeakW,
                    didOffsetDoorAlign: targetDoorApproach?.didOffsetDoorAlign ?? false,
                    triangulated: isTriangulated,
                    doorStatus: resolvedDoor,
                    sideWall: resolvedSideWall,
                    corridorApproachHeading: resolvedCorridorHeading,
                    turnedIntoSideDoorway: false,
                    announcedHalfway: true
                )
                activeGoal = nil
                activeSweep = nil
                beginGuidedTurn(isLeftWall ? .left : .right, from: nowPose, targetDegrees: 75, stopDegrees: 58,
                                label: "转正面对\(name)门口", setsCorridorGoalOnFinish: false, isAimingAtSighting: true, forceOverride: true)
                let sideWord = isLeftWall ? "左" : "右"
                log(nowPose.time, "doorApproach.turnIntoSideDoor", "target=\(name) side=\(resolvedSideWall.rawValue) dist=\(String(format: "%.2f", remDist))")
                return emit(OfflineCue(kind: .turn, text: "停！向\(sideWord)转正对「\(name)」门口，到位叫停。", interrupt: true, haptic: "arrival"), at: nowPose.time, cooldown: 0, force: true)
            }
            targetDoorApproach = TargetDoorApproachState(
                stage: .atDoorThreshold,
                anchorWorldPos: anchor,
                approachNormal: approachNormal,
                doorHeading: targetHeading,
                firstSightingPose: firstPose,
                firstSightingRay: firstRay,
                firstSightingScale: firstScale,
                lastSightingPose: capturePose,
                lastSightingBoxH: boxH,
                lastSightingBoxW: boxW,
                lastSightingBoxTop: boxTop,
                lastSightingAt: nowPose.time,
                peakBoxH: prevPeakH,
                peakBoxW: prevPeakW,
                didOffsetDoorAlign: targetDoorApproach?.didOffsetDoorAlign ?? false,
                triangulated: isTriangulated,
                doorStatus: resolvedDoor,
                sideWall: resolvedSideWall,
                corridorApproachHeading: resolvedCorridorHeading,
                turnedIntoSideDoorway: targetDoorApproach?.turnedIntoSideDoorway ?? false,
                announcedHalfway: true,
                thresholdReachedAt: nowPose.time,
                thresholdPose: nowPose
            )
            journey.observe(WayfindingSigns(target: .plate), entrance: confirmedEntrance)
            activeGoal = nil
            pendingTurn = nil
            activeSweep = nil
            arrivalHoldPose = nowPose
            arrivalHoldSetAt = nowPose.time
            sentArrivalSecondConfirm = false
            log(nowPose.time, "doorApproach.threshold", "target=\(name) dist=\(String(format: "%.2f", remDist)) tri=\(isTriangulated) door=\(resolvedDoor.rawValue)")
            return emit(OfflineCue(kind: .verifyArrival, text: doorThresholdGuidanceText(doorStatus: resolvedDoor, label: name), interrupt: true, haptic: "arrival"), at: nowPose.time, cooldown: 4.5)
        }

        // Stage 1: Off-center (`> 13.5°` left or right, e.g. side-wall projecting blade sign) -> align onto doorway first!
        if abs(bearing) > 13.5 {
            let wasAlreadyAligning = targetDoorApproach?.stage == .aligningToDoor && pendingTurn != nil
            targetDoorApproach = TargetDoorApproachState(
                stage: .aligningToDoor,
                anchorWorldPos: anchor,
                approachNormal: approachNormal,
                doorHeading: targetHeading,
                firstSightingPose: firstPose,
                firstSightingRay: firstRay,
                firstSightingScale: firstScale,
                lastSightingPose: capturePose,
                lastSightingBoxH: boxH,
                lastSightingBoxW: boxW,
                lastSightingBoxTop: boxTop,
                lastSightingAt: nowPose.time,
                peakBoxH: prevPeakH,
                peakBoxW: prevPeakW,
                didOffsetDoorAlign: targetDoorApproach?.didOffsetDoorAlign ?? false,
                triangulated: isTriangulated,
                doorStatus: resolvedDoor,
                sideWall: resolvedSideWall,
                corridorApproachHeading: resolvedCorridorHeading,
                turnedIntoSideDoorway: targetDoorApproach?.turnedIntoSideDoorway ?? false,
                announcedHalfway: targetDoorApproach?.announcedHalfway ?? false
            )
            if wasAlreadyAligning { return nil }
            _ = stepGate.invalidate(at: nowPose.time, reason: .targetChanged)
            activeSweep = nil
            let isLeft = bearing < 0
            let deg = min(140, max(20, abs(bearing)))
            let stopDeg = max(12, deg - 9)
            beginGuidedTurn(isLeft ? .left : .right, from: nowPose, targetDegrees: deg, stopDegrees: stopDeg,
                            label: "正对\(name)门口", setsCorridorGoalOnFinish: false, isAimingAtSighting: true, forceOverride: true)
            log(nowPose.time, "doorApproach.align", "target=\(name) bearing=\(Int(bearing.rounded())) dist=\(distStr)")
            let turnWord = isLeft ? "向左" : "向右"
            return emit(OfflineCue(kind: .turn, text: "停！慢慢\(turnWord)正对「\(name)」，距\(distStr)米，到位叫停。", interrupt: true, haptic: "arrival"), at: nowPose.time, cooldown: 3.5)
        }

        // Stage 2: Centered on doorway & `> 1.20m` away -> walk up to threshold!
        // Once already in `.walkingToDoor`, silently refine the triangulated 3D anchor & sideWall — NEVER re-spam distance prompts!
        let alreadyWalkingToDoor = targetDoorApproach?.stage == .walkingToDoor
        let updatedSideWall: SceneRegion = {
            if resolvedSideWall != .none { return resolvedSideWall }
            if remDist <= 2.6 && inCorridorNow {
                if u < 0.28 { return .left }
                if u > 0.72 { return .right }
            }
            return .none
        }()
        let updatedCorridorH = resolvedCorridorHeading ?? (updatedSideWall != .none ? capturePose.heading : nil)
        targetDoorApproach = TargetDoorApproachState(
            stage: .walkingToDoor,
            anchorWorldPos: anchor,
            approachNormal: approachNormal,
            doorHeading: targetHeading,
            firstSightingPose: firstPose,
            firstSightingRay: firstRay,
            firstSightingScale: firstScale,
            lastSightingPose: capturePose,
            lastSightingBoxH: boxH,
            lastSightingBoxW: boxW,
            lastSightingBoxTop: boxTop,
            lastSightingAt: nowPose.time,
            peakBoxH: prevPeakH,
            peakBoxW: prevPeakW,
            didOffsetDoorAlign: targetDoorApproach?.didOffsetDoorAlign ?? false,
            triangulated: isTriangulated,
            doorStatus: resolvedDoor,
            sideWall: updatedSideWall,
            corridorApproachHeading: updatedCorridorH,
            turnedIntoSideDoorway: targetDoorApproach?.turnedIntoSideDoorway ?? false,
            lastFineCoachAt: targetDoorApproach?.lastFineCoachAt ?? nowPose.time,
            lastFineBiasSign: targetDoorApproach?.lastFineBiasSign ?? 0,
            lastAnnouncedMeterBucket: targetDoorApproach?.lastAnnouncedMeterBucket ?? Int(remDist.rounded()),
            announcedHalfway: targetDoorApproach?.announcedHalfway ?? false
        )
        journey.observe(WayfindingSigns(target: .plate), entrance: .distant(0))
        if alreadyWalkingToDoor { return nil }

        pendingTurn = nil
        activeSweep = nil
        let goal = ActiveGoal(heading: targetHeading, kind: .targetPlaque, label: "走向\(name)门口", setAt: nowPose)
        activeGoal = goal
        needsFreshScene = true
        log(nowPose.time, "doorApproach.walk", "target=\(name) dist=\(distStr) tri=\(isTriangulated)")
        if let scene = latestScene, !scene.fact.blocksCenterForward,
           let stepCue = evaluateStepOrTurn(at: nowPose, goal: goal, scene: scene.fact, scenePose: scene.pose, reasonPrefix: "前方\(distStr)米是「\(name)」门口，") {
            return stepCue
        }
        return emit(OfflineCue(kind: .routeClue, text: "直走，前方\(distStr)米是「\(name)」门口。", interrupt: true, haptic: nil), at: nowPose.time, cooldown: 4.0)
    }

    /// Gently pause a continuous corridor walk when a fresh scene scan spots a sign worth zooming in at 768px,
    /// preventing the user from walking 3–5 meters past the sign before it is decoded!
    mutating func pauseWalkForSignCheck(label: String, region: SceneRegion, at pose: FramePose) -> OfflineCue? {
        guard journey.stage != .arrived, !checkArrivalHold(at: pose),
              stepGate.activePermit?.pace == .continuousCorridor,
              pendingTurn == nil, activeSweep == nil else { return nil }
        _ = stepGate.invalidate(at: pose.time, reason: .targetChanged)
        activeGoal = nil
        pendingBoardReadout = (pose.heading, pose.position, pose.time + 6.5)
        needsTargetSignCheck = true
        if region == .left || region == .right {
            let isLeft = region == .left
            beginGuidedTurn(isLeft ? .left : .right, from: pose, targetDegrees: 24, stopDegrees: 14, label: "微调读\(label)", isAimingAtSighting: true)
            return emit(OfflineCue(kind: .turn, text: "停！向\(isLeft ? "左" : "右")微调，\(region.labelZh)有\(label)，到位叫停。", interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 3.0)
        }
        return emit(OfflineCue(kind: .inspect, text: "停！前方有\(label)，稳住读牌。", interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 3.0)
    }

    @discardableResult
    private mutating func beginGuidedTurn(_ direction: TurnDirection, from pose: FramePose,
                                          targetDegrees: Double, stopDegrees: Double? = nil,
                                          label: String, setsCorridorGoalOnFinish: Bool = false,
                                          isAimingAtSighting: Bool = true,
                                          forceOverride: Bool = false,
                                          isReturnFromDrift: Bool = false) -> Bool {
        // Never reset `originHeading` mid-turn AND never let a single noisy opposite directional
        // sign flip-flop `left <-> right` while the user is actively turning!
        if !forceOverride, let existing = pendingTurn, !existing.reachedNotified,
           pose.time - existing.startedAt < 6.0 {
            if existing.direction == direction { return false }
            if (existing.direction == .left && direction == .right)
                || (existing.direction == .right && direction == .left) {
                return false
            }
        }
        // Always invalidate any stale forward walking permit before turning so obeying a turn
        // instruction can NEVER trigger a bogus `step.turnedAway` revocation!
        _ = stepGate.invalidate(at: pose.time, reason: .targetChanged)
        activeGoal = nil
        activeSweep = nil
        lastCompletedCorridorTurn = nil
        if setsCorridorGoalOnFinish && !isReturnFromDrift {
            needsInitialClueSweep = false
        }
        let target = max(20, min(175, targetDegrees))
        let stop = stopDegrees ?? max(14, target - (target >= 75 ? 16 : 11))
        let signedTarget: Double = direction == .around ? 170.0 : (direction == .left ? -target : target)
        let targetH = turnAngle(pose.heading + signedTarget)
        pendingTurn = PendingTurn(
            originPosition: pose.position,
            originHeading: pose.heading,
            direction: direction,
            targetDegrees: target,
            stopDegrees: stop,
            lastHeading: pose.heading,
            lastTime: pose.time,
            fineAdjustTargetHeading: targetH,
            startedAt: pose.time,
            lastProgressAt: pose.time,
            label: label,
            setsCorridorGoalOnFinish: setsCorridorGoalOnFinish,
            isAimingAtSighting: isAimingAtSighting,
            locksOnOpenCorridor: setsCorridorGoalOnFinish && !isReturnFromDrift,
            isReturnFromDrift: isReturnFromDrift
        )
        log(pose.time, "turn.start", "\(direction.rawValue) target=\(Int(target)) stop=\(Int(stop)) lock=\(setsCorridorGoalOnFinish && !isReturnFromDrift) label=\(label)")
        return true
    }

    private mutating func beginCoarseTurn(_ direction: TurnDirection, from pose: FramePose, minDegrees: Double = 20,
                                          label: String, setsCorridorGoalOnFinish: Bool = false,
                                          isAimingAtSighting: Bool = true) {
        let target = direction == .around ? max(155, minDegrees + 25) : max(30, minDegrees + 12)
        beginGuidedTurn(direction, from: pose, targetDegrees: target, stopDegrees: minDegrees,
                        label: label, setsCorridorGoalOnFinish: setsCorridorGoalOnFinish,
                        isAimingAtSighting: isAimingAtSighting)
    }

    private mutating func recordJunctionScan(at pose: FramePose) {
        scannedJunctionSpots.removeAll { pose.time - $0.time > 120.0 }
        scannedJunctionSpots.append((pose.position, pose.time))
    }

    private func hasScannedJunctionNear(_ pose: FramePose) -> Bool {
        scannedJunctionSpots.contains {
            pose.time - $0.time <= 90.0 && pose.position.groundDistance($0.position) <= 3.8
        }
    }

    private func hasRecentSignDirection(near pose: FramePose) -> Bool {
        guard let last = lastSignDirectedJunction else { return false }
        return pose.time - last.time <= 14.0 && pose.position.groundDistance(last.position) <= 6.0
    }

    private mutating func noteCorridorTravel(heading: Double, at pose: FramePose) {
        if let prev = lastKnownCorridor {
            if !prev.pose.id.sameWorld(pose.id) || abs(turnAngle(prev.heading - heading)) > 45.0 {
                lastCorridorOriginPosition = pose.position
            }
        } else {
            lastCorridorOriginPosition = pose.position
        }
        lastKnownCorridor = (heading, pose, pose.time)
    }

    private mutating func startSweepIfNeeded(at pose: FramePose, lookingFor: String,
                                             mode: SweepMode = .anyPassageOrClue,
                                             fallbackCorridorHeading: Double? = nil) {
        // NEVER launch a random 360° clue sweep while already locked onto the destination doorway!
        if targetDoorApproach != nil && mode != .targetEntranceOnly {
            return
        }
        if var existing = activeSweep {
            if mode != .anyPassageOrClue && existing.mode == .anyPassageOrClue {
                existing.mode = mode
                if let fallbackCorridorHeading { existing.addCandidateCorridor(fallbackCorridorHeading) }
                existing.lookingFor = lookingFor
                activeSweep = existing
            }
            return
        }
        // HARD ANTI-INFINITE-SPIN GUARD: at the exact same physical station (`<= 2.4m`, within `150s`),
        // NEVER start a 2nd `clueFirst` 360° sweep once one has already run here — immune to 1-frame ARKit position glitches!
        if mode == .clueFirst {
            recentClueSweepStations.removeAll { pose.time - $0.time > 150.0 }
            if let cs = completedStationSweep,
               pose.position.groundDistance(cs.position) <= 2.4,
               pose.time - cs.time <= 150.0 {
                return
            }
            if recentClueSweepStations.contains(where: { pose.position.groundDistance($0.position) <= 2.4 }) {
                return
            }
        }
        activeGoal = nil
        pendingTurn = nil
        obstacleDetour = nil
        let inferredBacktrack: Double? = {
            guard let corr = lastKnownCorridor,
                  corr.pose.id.sameWorld(pose.id),
                  pose.time - corr.time <= 35.0,
                  let origin = lastCorridorOriginPosition,
                  pose.position.groundDistance(origin) >= 2.2 else { return nil }
            return turnAngle(corr.heading + 180.0)
        }()
        var initialCandidates: [Double] = []
        if let fb = fallbackCorridorHeading {
            initialCandidates.append(turnAngle(fb))
        }
        activeSweep = SweepScan(
            startPosition: pose.position,
            startHeading: pose.heading,
            lastHeading: pose.heading,
            visitedSectors: [SweepScan.sectorIndex(for: pose.heading)],
            startedAt: pose.time,
            lastHintAt: pose.time,
            lastProgressAt: pose.time,
            lookingFor: lookingFor,
            mode: mode,
            fallbackCorridorHeading: fallbackCorridorHeading,
            candidateCorridorHeadings: initialCandidates,
            backtrackHeading: inferredBacktrack
        )
        if mode == .clueFirst {
            recentClueSweepStations.append((pose.position, pose.time))
        }
        log(pose.time, "sweep.start", "mode=\(mode.rawValue) lookingFor=\(lookingFor)")
    }

    private mutating func finishClueFirstSweep(_ sweep: SweepScan, at pose: FramePose) -> OfflineCue? {
        activeSweep = nil
        lastCluePose = pose
        lastProactiveSweepAt = pose.time
        station.resetForNewStation(at: pose)
        honestStopped = false

        func appendUnique(_ h: Double, to list: inout [Double]) {
            let norm = turnAngle(h)
            if !list.contains(where: { abs(turnAngle($0 - norm)) <= 24.0 }) {
                list.append(norm)
            }
        }

        // Pool 1: Visually confirmed open corridors seen during this sweep or right at this station (strictly excluding dead-end walls!).
        var visualCandidates: [Double] = []
        for h in sweep.candidateCorridorHeadings where !isExcludedCorridorHeading(h, at: pose) {
            appendUnique(h, to: &visualCandidates)
        }
        if let fb = sweep.fallbackCorridorHeading, !isExcludedCorridorHeading(fb, at: pose) {
            appendUnique(fb, to: &visualCandidates)
        }
        for recent in recentOpenCorridorHeadings where pose.time - recent.time <= 60.0 && pose.position.groundDistance(recent.position) <= 3.5 {
            if !isExcludedCorridorHeading(recent.heading, at: pose) {
                appendUnique(recent.heading, to: &visualCandidates)
            }
        }

        // Pool 2: 30Hz ARKit 3D geometric open-corridor headings (eliminates 2–3s VLM blind gaps during spins!).
        var geoCandidates: [Double] = []
        for h in sweep.geometricCorridorHeadings where !isExcludedCorridorHeading(h, at: pose) {
            appendUnique(h, to: &geoCandidates)
        }

        // Pool 3: Previous corridor heading (ONLY if NOT an excluded dead-end wall!) and backtrack heading.
        var fallbackPool: [Double] = []
        if let corr = lastKnownCorridor,
           corr.pose.id.sameWorld(pose.id),
           pose.time - corr.time <= 60.0,
           pose.position.groundDistance(corr.pose.position) <= 4.0,
           !isExcludedCorridorHeading(corr.heading, at: pose) {
            appendUnique(corr.heading, to: &fallbackPool)
        }
        if let back = sweep.backtrackHeading, !isExcludedCorridorHeading(back, at: pose) {
            appendUnique(back, to: &fallbackPool)
        }

        func pickBest(from pool: [Double]) -> Double? {
            guard !pool.isEmpty else { return nil }
            if let back = sweep.backtrackHeading {
                let forwardBranches = pool.filter { abs(turnAngle($0 - back)) > 38.0 }
                if !forwardBranches.isEmpty {
                    return forwardBranches.min(by: { abs(turnAngle($0 - pose.heading)) < abs(turnAngle($1 - pose.heading)) })
                }
            }
            if let fb = sweep.fallbackCorridorHeading,
               pool.contains(where: { abs(turnAngle($0 - fb)) <= 24.0 }) {
                return fb
            }
            return pool.min(by: { abs(turnAngle($0 - pose.heading)) < abs(turnAngle($1 - pose.heading)) })
        }

        var allCandidates: [Double] = []
        for h in visualCandidates + geoCandidates + fallbackPool {
            appendUnique(h, to: &allCandidates)
        }

        let chosenHeading: Double? = pickBest(from: visualCandidates)
            ?? pickBest(from: geoCandidates)
            ?? pickBest(from: fallbackPool)

        guard let corridorH = chosenHeading else {
            // Even when zero clear corridors were captured during this spin, NEVER spin 360° forever!
            // If VLM had < 3 clear frames (user spun faster than VLM cadence) and we haven't already swept here, allow ONE slower scan;
            // otherwise try an unexcluded perpendicular exploration direction or honest-stop cleanly!
            let alreadySweptHere = completedStationSweep.map {
                pose.position.groundDistance($0.position) <= 2.2 && pose.time - $0.time <= 75.0
            } ?? false
            if sweep.clearSceneSamples < 3 && !alreadySweptHere {
                completedStationSweep = CompletedStationSweep(position: pose.position, time: pose.time, candidates: [], triedHeadings: [pose.heading], backtrack: sweep.backtrackHeading)
                startSweepIfNeeded(at: pose, lookingFor: sweep.lookingFor, mode: .anyPassageOrClue)
                log(pose.time, "sweep.retrySlow", "clearSamples=\(sweep.clearSceneSamples)")
                return emit(OfflineCue(kind: .inspect, text: "慢点顺时针再转一圈，刚才转太快。", interrupt: false, haptic: nil), at: pose.time, cooldown: 3.5)
            }
            return deliverHonestStop(at: pose)
        }

        // Remember ALL candidate branches from this completed 360° scan so if `corridorH` turns out blocked,
        // we IMMEDIATELY explore the next untried branch instead of spinning 360° a second time!
        completedStationSweep = CompletedStationSweep(
            position: pose.position,
            time: pose.time,
            candidates: allCandidates,
            triedHeadings: [corridorH],
            backtrack: sweep.backtrackHeading
        )

        let diff = turnAngle(corridorH - pose.heading)
        log(pose.time, "sweep.clueFirstDone", "fallbackHeading=\(Int(corridorH.rounded())) diff=\(Int(diff.rounded())) cands=\(allCandidates.count) geo=\(geoCandidates.count)")
        if abs(diff) <= 14 {
            activeGoal = ActiveGoal(heading: corridorH, kind: .corridorDirection, label: "沿走廊探索新线索", setAt: pose)
            noteCorridorTravel(heading: corridorH, at: pose)
            needsFreshScene = true
            return emit(OfflineCue(kind: .routeClue, text: "直走找线索，已扫完一圈，前方畅通。", interrupt: false, haptic: "arrival"), at: pose.time, cooldown: 0, force: true)
        }
        // Continue smoothly in the user's spin momentum when turning 115°–180° instead of forcing a backward reversal!
        let dir: TurnDirection
        let targetDeg: Double
        if abs(diff) >= 115.0 {
            dir = sweep.spinSign >= 0 ? .right : .left
            var span = dir == .right ? (corridorH - pose.heading) : (pose.heading - corridorH)
            span = span.truncatingRemainder(dividingBy: 360.0)
            if span < 0 { span += 360.0 }
            targetDeg = min(175.0, max(30.0, span > 210.0 ? abs(diff) : span))
        } else {
            dir = diff < 0 ? .left : .right
            targetDeg = max(20.0, abs(diff))
        }
        let stopDeg = max(12.0, targetDeg - 11.0)
        beginGuidedTurn(dir, from: pose, targetDegrees: targetDeg, stopDegrees: stopDeg, label: "转回畅通走廊找线索", setsCorridorGoalOnFinish: true, isAimingAtSighting: true, forceOverride: true)
        let turnWord = dir == .around ? "掉头向后转" : (dir == .left ? "向左转" : "向右转")
        return emit(OfflineCue(kind: .turn, text: "\(turnWord)对准走廊，已扫完一圈，到位叫停。", interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 0, force: true)
    }

    /// Anti-infinite-spin corridor explorer: when we ALREADY ran a 360° scan at this station
    /// and the chosen branch turned out blocked, IMMEDIATELY pivot to the next untried branch (or backtrack /
    /// perpendicular branch) to explore instead of launching another endless 360° spin!
    /// Returns `handled = true` whenever this station already had a 360° scan (so callers NEVER fall through to re-spin!).
    private mutating func exploreNextUntriedCorridorAtStation(at pose: FramePose) -> (handled: Bool, cue: OfflineCue?) {
        guard var cs = completedStationSweep,
              pose.position.groundDistance(cs.position) <= 2.4,
              pose.time - cs.time <= 150.0 else {
            return (false, nil)
        }
        recordExcludedCorridorHeading(pose.heading, at: pose)
        if !cs.triedHeadings.contains(where: { abs(turnAngle($0 - pose.heading)) <= 28.0 }) {
            cs.triedHeadings.append(pose.heading)
        }
        func isUntried(_ h: Double) -> Bool {
            !isExcludedCorridorHeading(h, at: pose)
                && !cs.triedHeadings.contains(where: { abs(turnAngle($0 - h)) <= 32.0 })
                && abs(turnAngle(h - pose.heading)) >= 30.0
        }
        // 1. Try remaining VLM/geometric candidates from the completed sweep (preferring non-backtrack first).
        let untriedCands = cs.candidates.filter(isUntried)
        var nextHeading: Double? = nil
        if let back = cs.backtrack {
            let forwardUntried = untriedCands.filter { abs(turnAngle($0 - back)) > 38.0 }
            nextHeading = forwardUntried.min(by: { abs(turnAngle($0 - pose.heading)) < abs(turnAngle($1 - pose.heading)) })
        }
        if nextHeading == nil {
            nextHeading = untriedCands.min(by: { abs(turnAngle($0 - pose.heading)) < abs(turnAngle($1 - pose.heading)) })
        }
        // 2. Try fresh open corridors observed nearby.
        if nextHeading == nil {
            let nearbyOpen = recentOpenCorridorHeadings
                .filter { pose.time - $0.time <= 65.0 && pose.position.groundDistance($0.position) <= 3.5 }
                .map(\.heading)
                .filter(isUntried)
            nextHeading = nearbyOpen.min(by: { abs(turnAngle($0 - pose.heading)) < abs(turnAngle($1 - pose.heading)) })
        }
        // 3. Try the verified backtrack corridor we actually walked in from (NEVER fabricate blind ±90° wall turns!).
        if nextHeading == nil, let back = cs.backtrack, isUntried(back) {
            nextHeading = back
        }

        guard let targetH = nextHeading else {
            completedStationSweep = cs
            log(pose.time, "explore.allBranchesBlocked", "tried=\(cs.triedHeadings.count)")
            return (true, deliverHonestStop(at: pose))
        }

        cs.triedHeadings.append(targetH)
        completedStationSweep = cs
        let diff = turnAngle(targetH - pose.heading)
        let dir: TurnDirection = abs(diff) >= 145 ? .around : (diff < 0 ? .left : .right)
        let targetDeg = min(170, max(35, abs(diff)))
        let stopDeg = max(20, targetDeg - 13)
        beginGuidedTurn(dir, from: pose, targetDegrees: targetDeg, stopDegrees: stopDeg, label: "探另一条走廊找线索", setsCorridorGoalOnFinish: true, isAimingAtSighting: true, forceOverride: true)
        log(pose.time, "explore.nextBranch", "hdg=\(Int(targetH.rounded())) diff=\(Int(diff.rounded())) tried=\(cs.triedHeadings.count)")
        let turnWord = dir == .around ? "掉头向后转" : (dir == .left ? "向左转" : "向右转")
        return (true, emit(OfflineCue(kind: .turn, text: "此方向不通，\(turnWord)探另一条走廊，到位叫停。", interrupt: true, haptic: "guidance"), at: pose.time, cooldown: 0, force: true))
    }

    mutating func recordExternalEvent(_ category: String, _ detail: String, at time: Double) {
        log(time, category, detail)
    }

    private mutating func log(_ time: Double, _ category: String, _ detail: String) {
        events.append(.init(time: time, category: category, detail: detail))
        if events.count > 600 { events.removeFirst() }
    }

    private mutating func emit(_ cue: OfflineCue, at time: Double, cooldown: Double = 2.6, force: Bool = false) -> OfflineCue? {
        // UNBYPASSABLE duplicate & anti-storm gate (applies even to emergencyStop / interrupt!):
        // Only `force: true` (a brand-new active walking step revocation) can bypass cooldown.
        if !force {
            let duplicateWindow = (cue.kind == .status && cue.haptic == "alignment") ? max(cooldown, 2.2) : max(cooldown, 4.0)
            if let last = lastDeliveredCue, last.text == cue.text, time - lastCueAt < duplicateWindow {
                return nil
            }
            if cue.kind == .emergencyStop && time - lastEmergencyAt < max(cooldown, 4.0) {
                return nil
            }
        }
        let urgent = force || cue.interrupt || cue.kind == .emergencyStop || cue.kind == .verifyArrival || cue.kind == .restriction || cue.kind == .advanceStep
        if !urgent {
            // Never swallow a freshly decoded sign/routeClue, a new directional turn, or the first scene cue right after a status message.
            let isFreshRouteClue = cue.kind == .routeClue && lastDeliveredCue?.kind != .routeClue
            let isFreshTurnAfterInspect = cue.kind == .turn && lastDeliveredCue?.kind != .turn
            let isFirstCueAfterStatus = lastDeliveredCue?.kind == .status && cue.kind != .status
            let isSteeringAfterWalk = lastDeliveredCue?.kind == .advanceStep && cue.kind == .status
            if !isFreshRouteClue && !isFreshTurnAfterInspect && !isFirstCueAfterStatus && !isSteeringAfterWalk && time - lastCueAt < 2.2 {
                return nil
            }
            if cue.kind == .turn && time - lastTurnCueAt < 4.5 {
                return nil
            }
            if cue.kind == .inspect, let last = lastDeliveredCue, last.kind == .inspect, time - lastCueAt < 3.2 {
                return nil
            }
        }
        lastDeliveredCue = cue
        lastCueAt = time
        if cue.kind == .turn { lastTurnCueAt = time }
        if cue.kind == .emergencyStop { lastEmergencyAt = time }
        log(time, "cue.\(cue.kind.rawValue)", cue.text)
        return cue
    }

    mutating func invalidateActiveStep(at time: Double, reason: StepRevocationReason) -> OfflineCue? {
        guard stepGate.invalidate(at: time, reason: reason) != nil else { return nil }
        log(time, "step.revoked", reason.rawValue)
        return emit(
            OfflineCue(kind: .emergencyStop, text: "相机画面中断，请先停下。", interrupt: true, haptic: "emergency"),
            at: time,
            cooldown: 2.0,
            force: true
        )
    }

    mutating func pause(at time: Double) {
        _ = stepGate.invalidate(at: time, reason: .paused)
        pendingTurn = nil
        activeSweep = nil
        latestScene = nil
        latestSceneReceivedAt = nil
        log(time, "lifecycle", "paused; destination=\(destinationText)")
    }

    mutating func resume(at time: Double) -> OfflineCue {
        _ = stepGate.invalidate(at: time, reason: .paused)
        pendingTurn = nil
        activeSweep = nil
        latestScene = nil
        latestSceneReceivedAt = nil
        lastCompletedCorridorTurn = nil
        cautiousStepsUntil = -.infinity
        lastStepWarning = nil
        lastWrongGenderAlert = nil
        lastPersonPassCueAt = -.infinity
        honestStopped = false
        needsFreshScene = true
        let stageNote = journey.searchTarget.isClassroomDoor ? "继续帮您找门口" : (journey.requiresExit ? "先找通往走廊的出口" : "继续为您寻找路线")
        let text = "继续寻找「\(destinationText)」，\(stageNote)。请先把手机举稳朝向正前方，我马上为您识别。"
        let cue = OfflineCue(kind: .status, text: text, interrupt: true, haptic: "start")
        lastDeliveredCue = cue
        lastCueAt = time
        log(time, "lifecycle", "resumed; destination=\(destinationText)")
        return cue
    }

    mutating func requestRescan(at pose: FramePose?) -> OfflineCue {
        let t = pose?.time ?? (lastPose?.time ?? 0)
        _ = stepGate.invalidate(at: t, reason: .targetChanged)
        station.resetForNewStation(at: pose)
        rejectedDoorHeadings.removeAll()
        announcedFloors.removeAll()
        announcedIrrelevantDirectories.removeAll()
        announcedListedRanges.removeAll()
        checkedIrrelevantSigns.removeAll()
        checkedIrrelevantBoardFingerprints.removeAll()
        recentOpenCorridorHeadings.removeAll()
        excludedCorridorHeadings.removeAll()
        rememberedDirectoryClue = nil
        lastKnownCorridor = nil
        lastCorridorOriginPosition = nil
        scannedJunctionSpots.removeAll()
        lastSignDirectedJunction = nil
        lastOutsideTargetPlaqueAt = -.infinity
        lastTargetPlateSighting = nil
        activeRestrictionHeading = nil
        arrivalHoldPose = nil
        targetDoorApproach = nil
        obstacleDetour = nil
        completedStationSweep = nil
        recentClueSweepStations.removeAll()
        pendingBoardReadout = nil
        needsTargetSignCheck = false
        blindUnscannedTurnCountAtStation = nil
        walkingDeadEndStreak = 0
        upcomingJunctionStopPos = nil
        turnOpenCorridorNearStreak = 0
        lastStraightenedAt = -.infinity
        announcedWallBlockLetters.removeAll()
        arrivalHoldSetAt = -.infinity
        sentArrivalSecondConfirm = false
        lastCompletedCorridorTurn = nil
        cautiousStepsUntil = -.infinity
        lastStepWarning = nil
        lastWrongGenderAlert = nil
        lastPersonPassCueAt = -.infinity
        honestStopped = false
        activeGoal = nil
        pendingTurn = nil
        activeSweep = nil
        latestScene = nil
        latestSceneReceivedAt = nil
        needsInitialClueSweep = initialDepartureClueScan && !journey.requiresExit && !journey.searchTarget.isClassroomDoor
        needsFreshScene = true
        let text = "已重新开始扫描，请把手机平举朝向正前方，我马上为您主动寻找「\(destinationText)」的线索。"
        let cue = OfflineCue(kind: .status, text: text, interrupt: true, haptic: "start")
        lastDeliveredCue = cue
        lastCueAt = t
        log(t, "lifecycle", "userRescan")
        return cue
    }

    mutating func markInsideRoom(at pose: FramePose?) -> OfflineCue {
        let t = pose?.time ?? (lastPose?.time ?? 0)
        journey.confirmedInsideRoom()
        arrivalHoldPose = nil
        targetDoorApproach = nil
        lastCompletedCorridorTurn = nil
        cautiousStepsUntil = -.infinity
        lastStepWarning = nil
        lastWrongGenderAlert = nil
        lastPersonPassCueAt = -.infinity
        honestStopped = false
        station.resetForNewStation(at: pose)
        activeGoal = nil
        pendingTurn = nil
        activeSweep = nil
        needsFreshScene = true
        let text = journey.searchTarget.isClassroomDoor
            ? "已记下在房间内，正在帮您找门口。"
            : "已记下在房间内，先帮您找通往走廊的出口，目的地仍是「\(destinationText)」。"
        let cue = OfflineCue(kind: .status, text: text, interrupt: true, haptic: "guidance")
        lastDeliveredCue = cue; lastCueAt = t
        return cue
    }

    mutating func markEnteredPublicArea(at pose: FramePose?) -> OfflineCue {
        let t = pose?.time ?? (lastPose?.time ?? 0)
        journey.enteredPublicArea()
        crossingDoorPose = nil
        arrivalHoldPose = nil
        targetDoorApproach = nil
        arrivalHoldSetAt = -.infinity
        sentArrivalSecondConfirm = false
        lastCompletedCorridorTurn = nil
        cautiousStepsUntil = -.infinity
        lastStepWarning = nil
        lastWrongGenderAlert = nil
        lastPersonPassCueAt = -.infinity
        honestStopped = false
        station.resetForNewStation(at: pose)
        activeGoal = nil
        pendingTurn = nil
        activeSweep = nil
        if initialDepartureClueScan && !journey.searchTarget.isClassroomDoor && lastCluePose == nil {
            needsInitialClueSweep = true
        }
        needsFreshScene = true
        let text = "已进入走廊，目的地仍是「\(destinationText)」。请把手机平举朝向正前方，我会自动识别沿途门牌和路牌。"
        let cue = OfflineCue(kind: .status, text: text, interrupt: true, haptic: "guidance")
        lastDeliveredCue = cue; lastCueAt = t
        return cue
    }

    mutating func confirmAction(_ action: WayfindingJourney.Action, at time: Double) -> OfflineCue? {
        if action == .atTransfer, case .atTransfer(let toFloor, _, _) = crossFloorPhase {
            _ = stepGate.invalidate(at: time, reason: .targetChanged)
            crossFloorPhase = .sameFloor
            confirmedFloor = toFloor
            confirmedFloorAuthoritative = true
            confirmedTargetOnCurrentFloor = true
            if journey.action == .atTransfer { journey.confirm() }
            roomTrail = RoomTrail()
            station.resetForNewStation(at: lastPose)
            arrivalHoldPose = nil
            targetDoorApproach = nil
            lastCompletedCorridorTurn = nil
            honestStopped = false
            activeGoal = nil
            activeSweep = nil
            pendingTurn = nil
            needsFreshScene = true
            log(time, "transfer.arrived", "floor=\(toFloor) manual=true")
            return emit(OfflineCue(kind: .routeClue, text: "已确认到达\(SignParser.floorDisplayZh(toFloor))。请走出电梯或楼梯间后把手机平举朝前，我继续为您寻找「\(destinationText)」。", interrupt: true, haptic: "guidance"), at: time, cooldown: 0)
        }
        guard journey.action == action else { return nil }
        _ = stepGate.invalidate(at: time, reason: .targetChanged)
        arrivalHoldPose = nil
        lastCompletedCorridorTurn = nil
        if action == .crossed && journey.searchTarget.isClassroomDoor {
            journey.finishedDoor(manual: true)
        } else {
            journey.confirm()
        }
        honestStopped = false
        activeSweep = nil
        pendingTurn = nil
        if journey.stage == .arrived {
            let text = "已确认到达「\(destinationText)」，本次导航结束。"
            return emit(OfflineCue(kind: .verifyArrival, text: text, interrupt: true, haptic: "arrival"), at: time, cooldown: 0)
        }
        return emit(OfflineCue(kind: .status, text: journey.cue, interrupt: true, haptic: "guidance"), at: time, cooldown: 0)
    }

    /// Update observed floor and automatically enter or complete cross-floor transfer (Elevator / Stairs).
    private mutating func updateFloorAndCheckTransfer(_ rawFloor: String, authoritative: Bool, sourceLabel: String?, at pose: FramePose) -> OfflineCue? {
        let floor = SignParser.canonicalFloor(rawFloor) ?? rawFloor.uppercased()
        // A single inferred room plaque (e.g., double-height SB102) must NOT override an authoritative LEVEL 2 sign!
        if !authoritative && confirmedFloorAuthoritative, let existing = confirmedFloor, existing != floor {
            return nil
        }
        confirmedFloor = floor
        if authoritative { confirmedFloorAuthoritative = true }

        guard let wantedFloor = targetFloorHint else { return nil }

        // 1. Currently in cross-floor transfer and just arrived on the destination floor!
        if case .seekingTransfer(_, let toFloor, _) = crossFloorPhase, !SignParser.floorsDefinitelyDifferent(floor, toFloor) {
            crossFloorPhase = .sameFloor
            confirmedTargetOnCurrentFloor = true
            arrivalHoldPose = nil
            targetDoorApproach = nil
            lastCompletedCorridorTurn = nil
            roomTrail = RoomTrail()
            station.resetForNewStation(at: pose)
            activeGoal = nil
            pendingTurn = nil
            activeSweep = nil
            needsFreshScene = true
            log(pose.time, "transfer.arrived", "floor=\(floor) auto=true")
            return emit(OfflineCue(kind: .routeClue, text: "已到达\(SignParser.floorDisplayZh(floor))，现在继续为您寻找「\(destinationText)」。请把手机平举朝向正前方。", interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 4.0)
        }
        if case .atTransfer(let toFloor, _, _) = crossFloorPhase, !SignParser.floorsDefinitelyDifferent(floor, toFloor) {
            crossFloorPhase = .sameFloor
            confirmedTargetOnCurrentFloor = true
            arrivalHoldPose = nil
            targetDoorApproach = nil
            lastCompletedCorridorTurn = nil
            if journey.action == .atTransfer { journey.confirm() }
            roomTrail = RoomTrail()
            station.resetForNewStation(at: pose)
            activeGoal = nil
            pendingTurn = nil
            activeSweep = nil
            needsFreshScene = true
            log(pose.time, "transfer.arrived", "floor=\(floor) auto=true")
            return emit(OfflineCue(kind: .routeClue, text: "已确认到达\(SignParser.floorDisplayZh(floor))，现在继续为您寻找「\(destinationText)」。", interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 4.0)
        }

        // 2. Same-floor search just discovered we are on a DIFFERENT floor from the target room!
        if crossFloorPhase == .sameFloor && SignParser.floorsDefinitelyDifferent(floor, wantedFloor) {
            let curRank = SignParser.floorRank(floor) ?? 0
            let tgtRank = SignParser.floorRank(wantedFloor) ?? 0
            let goingUp = tgtRank > curRank
            crossFloorPhase = .seekingTransfer(from: floor, to: wantedFloor, goingUp: goingUp)
            confirmedTargetOnCurrentFloor = false
            arrivalHoldPose = nil
            targetDoorApproach = nil
            lastCompletedCorridorTurn = nil
            _ = stepGate.invalidate(at: pose.time, reason: .targetChanged)
            roomTrail = RoomTrail()
            station.resetForNewStation(at: pose)
            activeGoal = nil
            pendingTurn = nil
            activeSweep = nil
            honestStopped = false
            needsFreshScene = true
            log(pose.time, "transfer.start", "from=\(floor) to=\(wantedFloor) up=\(goingUp) source=\(sourceLabel ?? "-")")
            let src = sourceLabel.map { "（\($0)）" } ?? ""
            return emit(OfflineCue(kind: .routeClue, text: "识别到当前在\(SignParser.floorDisplayZh(floor))\(src)，目标「\(destinationText)」在\(SignParser.floorDisplayZh(wantedFloor))。先带您寻找电梯或楼梯\(goingUp ? "上" : "下")到\(SignParser.floorDisplayZh(wantedFloor))。", interrupt: true, haptic: "guidance"), at: pose.time, cooldown: 4.0)
        }
        return nil
    }

    private mutating func enterTransferArrival(via: String, at pose: FramePose) -> OfflineCue? {
        guard case .seekingTransfer(_, let toFloor, let goingUp) = crossFloorPhase else { return nil }
        _ = stepGate.invalidate(at: pose.time, reason: .targetChanged)
        crossFloorPhase = .atTransfer(to: toFloor, goingUp: goingUp, via: via)
        journey.observe(WayfindingSigns(transfer: via), entrance: .nearby(0))
        activeGoal = nil
        pendingTurn = nil
        activeSweep = nil
        honestStopped = false
        log(pose.time, "transfer.reached", "via=\(via) to=\(toFloor) up=\(goingUp)")
        let dirWord = goingUp ? "上" : "下"
        return emit(OfflineCue(kind: .verifyArrival, text: "已到达正前方\(via)口，请停步！可用白杖轻探入口，乘\(via)\(dirWord)到\(SignParser.floorDisplayZh(toFloor))后点屏幕确认按钮，或出\(via)后平举手机我会自动继续寻找「\(destinationText)」。", interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 4.5)
    }

    private mutating func driftCorrectionCue(_ drift: WalkingDriftCorrection, at time: Double) -> OfflineCue? {
        log(time, "walk.drift", "kind=\(drift.kind.rawValue) deg=\(drift.degrees)")
        if drift.kind == .alignedStraight {
            lastStraightenedAt = time
            return emit(OfflineCue(kind: .status, text: "正了，直走！", interrupt: false, haptic: "arrival"), at: time, cooldown: 0, force: true)
        }
        // Action-FIRST ultra-short steering (ALWAYS say the correction direction FIRST!) paired with tactile warning haptic.
        let text: String = switch drift.kind {
        case .veerRight: "向左微调。"
        case .veerLeft: "向右微调。"
        case .lateralRight: "向左靠回中间。"
        case .lateralLeft: "向右靠回中间。"
        case .nearLeftWall: "向右靠，左墙近。"
        case .nearRightWall: "向左靠，右墙近。"
        case .nearLeftObstacle: "向右避让，左侧有门。"
        case .nearRightObstacle: "向左避让，右侧有门。"
        case .alignedStraight: "正了，直走！"
        }
        let urgent = drift.degrees >= 18 || drift.kind == .nearLeftWall || drift.kind == .nearRightWall
            || drift.kind == .nearLeftObstacle || drift.kind == .nearRightObstacle
        return emit(OfflineCue(kind: .status, text: text, interrupt: urgent, haptic: "warning"), at: time, cooldown: 2.6)
    }

    func repeatCue(at pose: FramePose?) -> OfflineCue {
        if journey.stage == .arrived {
            return OfflineCue(kind: .verifyArrival, text: "已确认到达「\(destinationText)」。")
        }
        if let pose, let hazard = stepGate.latestHazard(at: pose, visuallyEmptyCorridor: visuallyEmptyCorridor(at: pose)) {
            return hazardStopCue(hazard, moving: stepGate.isMoving)
        }
        if stepGate.activePermit != nil || lastDeliveredCue?.kind == .advanceStep {
            return OfflineCue(kind: .inspect, text: "正在寻找「\(destinationText)」。前进提示已过期，请站稳让我重新确认脚前这一步。")
        }
        if let last = lastDeliveredCue {
            return OfflineCue(kind: last.kind, text: "目的地「\(destinationText)」。" + last.text)
        }
        return OfflineCue(kind: .status, text: "正在寻找「\(destinationText)」，请保持手机平举朝向正前方。")
    }

    private func restrictionBlocks(_ pose: FramePose) -> Bool {
        guard let rest = activeRestrictionHeading,
              rest.pose.id.sameWorld(pose.id),
              (0...45).contains(pose.time - rest.pose.time),
              pose.position.groundDistance(rest.pose.position) <= 2.5 else { return false }
        return abs(turnAngle(rest.heading - pose.heading)) <= 35
    }

    private func hazardStopCue(_ hazard: FrontHazard, moving: Bool) -> OfflineCue {
        switch hazard {
        case .person:
            return OfflineCue(kind: .emergencyStop, text: moving ? "停！正前方有人。" : "站定，前方有人通过。",
                              interrupt: true, haptic: moving ? "emergency" : "warning")
        case .drop:
            return OfflineCue(kind: .inspect, text: "小心台阶，慢走用白杖探边。",
                              interrupt: true, haptic: "warning")
        case .obstacle:
            return OfflineCue(kind: .emergencyStop, text: moving ? "停！前方有障碍。" : "停步，前方近处有障碍。",
                              interrupt: true, haptic: moving ? "emergency" : "warning")
        }
    }

    /// Consume ARKit 6DoF pose updates. Drives instant step revocation, real-time "到位了，请停住！"
    /// turn-completion callouts WHILE rotating, and 360° "环绕四周" sweep progress tracking.
    mutating func ingestPose(_ pose: FramePose) -> OfflineCue? {
        guard journey.stage != .arrived else { return nil }
        if let prev = lastPose, !prev.id.sameWorld(pose.id) {
            roomTrail.resetWorldCoordinates()
            activeGoal = nil
            pendingTurn = nil
            activeSweep = nil
            arrivalHoldPose = nil
            targetDoorApproach = nil
            obstacleDetour = nil
            completedStationSweep = nil
            recentClueSweepStations.removeAll()
            pendingBoardReadout = nil
            needsTargetSignCheck = false
            blindUnscannedTurnCountAtStation = nil
            walkingDeadEndStreak = 0
            upcomingJunctionStopPos = nil
            turnOpenCorridorNearStreak = 0
            lastStraightenedAt = -.infinity
            lastOutsideTargetPlaqueAt = -.infinity
            announcedIrrelevantDirectories.removeAll()
            announcedListedRanges.removeAll()
            checkedIrrelevantSigns.removeAll()
            checkedIrrelevantBoardFingerprints.removeAll()
            recentOpenCorridorHeadings.removeAll()
            excludedCorridorHeadings.removeAll()
            rememberedDirectoryClue = nil
            lastKnownCorridor = nil
            lastCorridorOriginPosition = nil
            scannedJunctionSpots.removeAll()
            lastSignDirectedJunction = nil
            lastCompletedCorridorTurn = nil
            activeRestrictionHeading = nil
            latestScene = nil
            latestSceneReceivedAt = nil
            environmentHistory.removeAll()
            if lastCluePose == nil && initialDepartureClueScan && !journey.requiresExit && !journey.searchTarget.isClassroomDoor {
                needsInitialClueSweep = true
            }
            needsFreshScene = true
            log(pose.time, "tracking", "worldReset")
            lastPose = pose
            _ = stepGate.samplePose(pose)
            return emit(OfflineCue(kind: .status, text: "重新定位中，平举手机稳住。", interrupt: false, haptic: nil), at: pose.time, cooldown: 5.0)
        }
        let poseStepDist = lastPose.map { $0.position.groundDistance(pose.position) } ?? 0.0
        lastPose = pose
        if var approach = targetDoorApproach, approach.stage == .atDoorThreshold, pose.normal {
            let crossed = (pose.position - approach.anchorWorldPos).dot(approach.approachNormal)
            let refPos = approach.thresholdPose?.position ?? approach.anchorWorldPos
            let forwardFromThreshold = (pose.position - refPos).dot(approach.approachNormal)
            let elapsedAtThreshold = pose.time - approach.thresholdReachedAt
            let sinceOutsidePlaque = pose.time - lastOutsideTargetPlaqueAt
            let latestEnv = latestScene?.fact.environment
            let latestDoor = latestScene?.fact.doorStatus
            let stillOpenStraightCorridor = (latestScene?.fact.confirmsEmptyStraightCorridor == true)
                && (pose.time - (latestScene?.pose.time ?? -.infinity) <= 4.0)
            let isElevator = journey.searchTarget == .facility(.lift)
            let doorwayPermitsWalkThrough: Bool = {
                if isElevator {
                    // Elevators have sliding metal doors: never declare "entered" until doors open or inside!
                    return latestEnv == .insideRoom || latestDoor == .openWalkable
                }
                switch approach.doorStatus {
                case .openWalkable:
                    return true
                case .closedDoor, .glassDoor:
                    return latestEnv == .insideRoom || latestDoor == .openWalkable
                case .none:
                    return latestEnv == .insideRoom || latestDoor == .openWalkable
                        || (forwardFromThreshold >= 1.55 && !stillOpenStraightCorridor)
                }
            }()
            if elapsedAtThreshold >= 1.8,
               sinceOutsidePlaque >= 1.8,
               crossed >= 0.55,
               forwardFromThreshold >= 1.25,
               !hasActiveFrontHazard(at: pose),
               doorwayPermitsWalkThrough {
                approach.stage = .enteredDoorway
                targetDoorApproach = approach
                log(pose.time, "doorApproach.entered", "target=\(destinationText) crossed=\(String(format: "%.2f", crossed)) fwd=\(String(format: "%.2f", forwardFromThreshold))")
                return emit(
                    OfflineCue(kind: .verifyArrival, text: "您已顺利迈入「\(destinationText)」门口，导航完成。", interrupt: true, haptic: "arrival"),
                    at: pose.time,
                    cooldown: 0,
                    force: true
                )
            }
        }
        if checkArrivalHold(at: pose) {
            return nil
        }
        if let prevStation = station.station, pose.normal, prevStation.groundDistance(pose.position) > 0.85 {
            honestStopped = false
        }
        if var sweep = activeSweep, pose.normal {
            if pose.time - sweep.startedAt < 5.5 {
                // Absorb 1–2 natural deceleration braking steps while the "请先停步" TTS begins!
                sweep.startPosition = pose.position
                activeSweep = sweep
            } else if sweep.startPosition.groundDistance(pose.position) > 2.6 && sweep.cumulativeDegrees < 25 {
                activeSweep = nil
            }
        }
        station.syncStation(pose)

        // Expire old goals after walking/waiting long enough.
        if let goal = activeGoal {
            if !goal.setAt.id.sameWorld(pose.id) || pose.time - goal.setAt.time > 25 {
                activeGoal = nil
            } else if goal.kind == .roomTrailTurnBack && abs(turnAngle(goal.heading - pose.heading)) <= 35 {
                activeGoal = ActiveGoal(heading: pose.heading, kind: .corridorDirection, label: "已掉头，沿走廊返回查找", setAt: pose)
                pendingTurn = nil
                needsFreshScene = true
            }
        }

        let wasContinuousWalk = stepGate.activePermit?.pace == .continuousCorridor
        if let revocation = stepGate.samplePose(pose) {
            log(pose.time, "step.\(revocation.rawValue)", "revokedOrEnded")
            switch revocation {
            case .trackingLost:
                pendingTurn = nil
                activeSweep = nil
                return emit(OfflineCue(kind: .emergencyStop, text: "位置追踪中断，请先停下，保持手机稳定。", interrupt: true, haptic: "emergency"), at: pose.time, cooldown: 1.5)
            case .turnedAway:
                if activeGoal?.kind == .corridorDirection { activeGoal = nil }
                needsFreshScene = true
                let diff = stepGate.lastRevocationYawDiff
                if abs(diff) >= 18 {
                    let returnDir: TurnDirection = abs(diff) >= 145 ? .around : (diff > 0 ? .left : .right)
                    let returnDeg = min(160, max(22, abs(diff)))
                    let stopDeg = max(14, returnDeg - 10)
                    beginGuidedTurn(returnDir, from: pose, targetDegrees: returnDeg, stopDegrees: stopDeg,
                                    label: "回正走廊方向", setsCorridorGoalOnFinish: wasContinuousWalk,
                                    isAimingAtSighting: true, forceOverride: true, isReturnFromDrift: true)
                    let backWord = returnDir == .around ? "掉头转回" : (returnDir == .left ? "向左转回" : "向右转回")
                    return emit(OfflineCue(kind: .turn, text: "\(backWord)走廊，方向转开了，到位叫停。", interrupt: true, haptic: "warning"), at: pose.time, cooldown: 1.5, force: true)
                }
                return emit(OfflineCue(kind: .inspect, text: "站稳重扫，方向转开了。", interrupt: true, haptic: "warning"), at: pose.time, cooldown: 1.5)
            case .leftStrip:
                needsFreshScene = true
                if wasContinuousWalk {
                    if stepGate.lastRevocationDriftSign != 0 {
                        let backDir: TurnDirection = stepGate.lastRevocationDriftSign > 0 ? .left : .right
                        beginGuidedTurn(backDir, from: pose, targetDegrees: 24, stopDegrees: 14,
                                        label: "回走廊中间", setsCorridorGoalOnFinish: true,
                                        isAimingAtSighting: true, forceOverride: true, isReturnFromDrift: true)
                        let backWord = backDir == .left ? "向左" : "向右"
                        return emit(OfflineCue(kind: .turn, text: "\(backWord)回中间，到位叫停。", interrupt: true, haptic: nil), at: pose.time, cooldown: 2.0, force: true)
                    }
                    return emit(OfflineCue(kind: .inspect, text: "站稳重扫。", interrupt: false, haptic: nil), at: pose.time, cooldown: 2.5)
                }
                return emit(OfflineCue(kind: .emergencyStop, text: "停！偏离安全区，站稳重扫。", interrupt: true, haptic: "emergency"), at: pose.time, cooldown: 1.5)
            case .stepCompleted, .stepLimitReached:
                if activeGoal?.kind == .unreadableSign { station.noteSignApproachStep() }
                if activeGoal?.kind == .closedExitDoor { station.noteClosedDoorApproachStep() }
                if journey.requiresExit, (activeGoal?.kind == .exitDoor || activeGoal?.kind == .closedExitDoor), crossingDoorPose == nil {
                    crossingDoorPose = pose
                }
                needsFreshScene = true
                return emit(OfflineCue(kind: .inspect, text: "走完了，站稳。", interrupt: true, haptic: nil), at: pose.time, cooldown: 1.2)
            case .expired:
                needsFreshScene = true
                return emit(OfflineCue(kind: .inspect, text: "站稳重扫。", interrupt: true), at: pose.time, cooldown: 2.0)
            default:
                break
            }
        }

        // 0. Real-time continuous-walk angle & lane drift correction + "正了，保持直走！" confirmation!
        if pendingTurn == nil, activeSweep == nil, let drift = stepGate.evaluateWalkingDrift(at: pose) {
            return driftCorrectionCue(drift, at: pose.time)
        }

        // Expire previous station's completed-sweep exploration memory ONLY after genuine walking >= 2.5m
        // (NEVER wipe exploration memory on a 1-frame ARKit position teleport glitch like `145309` t=7.8s jumping 7.2m!).
        if let cs = completedStationSweep, pose.normal, poseStepDist <= 2.2,
           (pose.position.groundDistance(cs.position) >= 2.5 || pose.time - cs.time > 150.0) {
            completedStationSweep = nil
        }
        if let bt = blindUnscannedTurnCountAtStation, pose.normal, poseStepDist <= 2.2,
           (pose.position.groundDistance(bt.position) >= 2.5 || pose.time - bt.time > 150.0) {
            blindUnscannedTurnCountAtStation = nil
        }
        if let js = upcomingJunctionStopPos, pose.time - js.time > 10.0 {
            upcomingJunctionStopPos = nil
        }
        recentClueSweepStations.removeAll { pose.time - $0.time > 150.0 }

        // 1. Live guided turn: velocity-aware "到位，停！" + crisp arrival haptic, plus pre-walk micro-adjust
        // if a sighted corridor/door turn still settles significantly off target (> 13°)!
        if var turn = pendingTurn {
            let turnDt = max(0.01, pose.time - turn.lastTime)
            if turnDt <= 0.35 {
                let instYawRate = min(140.0, abs(turnAngle(pose.heading - turn.lastHeading)) / turnDt)
                turn.smoothedYawRate = turn.smoothedYawRate * 0.65 + instYawRate * 0.35
            }
            turn.lastHeading = pose.heading
            turn.lastTime = pose.time

            let delta = turnAngle(pose.heading - turn.originHeading)
            let progress = turnProgress(turn, at: pose.heading)
            if progress > turn.maxProgress + 4 {
                turn.maxProgress = progress
                turn.lastProgressAt = pose.time
            }

            // Immediate velocity-aware mid-turn STOP callout + crisp success haptic when target heading is reached!
            // On brisk turns (>= 45°/s), scale braking lead up to 16° to prevent overshoot; on normal turns, respect `stopDegrees`.
            let effectiveStop: Double = {
                if turn.targetDegrees >= 50.0 && turn.smoothedYawRate >= 45.0 {
                    let fastLead = min(16.0, turn.smoothedYawRate * 0.26)
                    return min(turn.stopDegrees, max(12.0, turn.targetDegrees - fastLead))
                }
                return turn.stopDegrees
            }()
            if !turn.reachedNotified && progress >= effectiveStop {
                turn.reachedNotified = true
                turn.lastProgressAt = pose.time
                pendingTurn = turn
                log(pose.time, "turn.reached", "\(turn.direction.rawValue) delta=\(Int(delta)) target=\(Int(turn.targetDegrees))")
                return emit(OfflineCue(kind: .status, text: "到位，停！", interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 0, force: true)
            }

            // Subtle mid-turn tactile confirmation (~48% progress on turns >= 55°) so blind users
            // immediately feel that the app is actively tracking their rotation before "到位了".
            if !turn.reachedNotified && !turn.midwayHapticSent && turn.targetDegrees >= 55
                && progress >= max(24, turn.stopDegrees * 0.48) {
                turn.midwayHapticSent = true
                pendingTurnTickHaptic = true
            }

            // Pre-walk micro-adjustment when a known sighted turn settles > 13° off target (e.g. momentum overshoot!)
            if turn.reachedNotified && turn.fineAdjusting {
                let fineErr = abs(turnAngle(turn.fineAdjustTargetHeading - pose.heading))
                if fineErr <= 7.5 {
                    if turn.fineAdjustAlignedAt == nil {
                        turn.fineAdjustAlignedAt = pose.time
                        pendingTurn = turn
                        log(pose.time, "turn.fineAligned", "err=\(Int(fineErr))")
                        return emit(OfflineCue(kind: .status, text: "好了，正了！", interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 0, force: true)
                    }
                }
                let readyAfterFine = (turn.fineAdjustAlignedAt.map { pose.time - $0 >= 0.50 } ?? false)
                    || (pose.time - turn.fineAdjustStartedAt >= 3.8 && fineErr <= 15.0)
                if !readyAfterFine {
                    pendingTurn = turn
                    return nil
                }
            }

            // Finalize turn once settled after "到位，停！" (wait >= 0.55s so the stop cue never gets chopped!).
            let readyToFinalize = turn.reachedNotified && (
                turn.fineAdjusting
                || (pose.time - turn.lastProgressAt >= 0.55 && (stepGate.motion.steadyForVision || pose.time - turn.lastProgressAt >= 1.0))
            )
            if readyToFinalize {
                if !turn.fineAdjusting,
                   turn.isAimingAtSighting,
                   !turn.isReturnFromDrift,
                   turn.direction != .around,
                   turn.targetDegrees >= 40.0,
                   obstacleDetour == nil,
                   targetDoorApproach?.stage != .turningIntoDoorway {
                    let settledErr = turnAngle(turn.fineAdjustTargetHeading - pose.heading)
                    if abs(settledErr) > 13.0 {
                        turn.fineAdjusting = true
                        turn.fineAdjustStartedAt = pose.time
                        turn.fineAdjustAlignedAt = nil
                        turn.direction = settledErr >= 0 ? .right : .left
                        pendingTurn = turn
                        let dirWord = settledErr >= 0 ? "右" : "左"
                        log(pose.time, "turn.fineAdjust", "err=\(Int(settledErr))")
                        return emit(OfflineCue(kind: .turn, text: "还有点偏，请原地稍向\(dirWord)微调一点，到位叫停。", interrupt: true, haptic: "guidance"), at: pose.time, cooldown: 0, force: true)
                    }
                }
                pendingTurn = nil
                lastTurnCompletedAt = pose.time
                latestScene = nil
                latestSceneReceivedAt = nil
                needsFreshScene = true
                // Clear pre-turn obstacle streaks so stale points from the old heading NEVER fire on frame 1!
                stepGate.resetHazardStreaks()
                if var detour = obstacleDetour, pose.normal {
                    if detour.stage == .turningOut {
                        detour.stage = .walkingAround
                        detour.detourHeading = pose.heading
                        detour.startedPos = pose.position
                        detour.startedAt = pose.time
                        obstacleDetour = detour
                        activeGoal = ActiveGoal(heading: pose.heading, kind: .detourAroundObstacle, label: "绕行障碍", setAt: pose)
                        log(pose.time, "detour.walkAround", "side=\(detour.detourSide.rawValue) hdg=\(Int(pose.heading.rounded()))")
                        return emit(OfflineCue(kind: .routeClue, text: "向前走绕过障碍。", interrupt: false, haptic: nil), at: pose.time, cooldown: 0, force: true)
                    } else if detour.stage == .rejoiningGoal {
                        obstacleDetour = nil
                        if let approach = targetDoorApproach {
                            let h = pose.position.groundDistance(approach.anchorWorldPos) >= 0.25
                                ? (approach.anchorWorldPos - pose.position).heading
                                : approach.doorHeading
                            activeGoal = ActiveGoal(heading: h, kind: .targetPlaque, label: "走向\(destinationText)门口", setAt: pose)
                        } else {
                            activeGoal = ActiveGoal(heading: pose.heading, kind: .corridorDirection, label: "沿走廊找标识", setAt: pose)
                            noteCorridorTravel(heading: pose.heading, at: pose)
                        }
                        log(pose.time, "detour.rejoined", "hdg=\(Int(pose.heading.rounded()))")
                        return emit(OfflineCue(kind: .routeClue, text: "已绕过障碍，向前走。", interrupt: false, haptic: nil), at: pose.time, cooldown: 0, force: true)
                    }
                }
                if var approach = targetDoorApproach, approach.stage == .turningIntoDoorway, pose.normal {
                    let floorY = calibratedFloorY(at: pose)
                    let hRad = pose.heading * .pi / 180.0
                    let fwd = V3(sin(hRad), 0, -cos(hRad))
                    approach.turnedIntoSideDoorway = true
                    approach.stage = .atDoorThreshold
                    approach.doorHeading = pose.heading
                    approach.approachNormal = fwd
                    approach.anchorWorldPos = V3(pose.position.x + fwd.x * 0.78, floorY, pose.position.z + fwd.z * 0.78)
                    approach.thresholdReachedAt = pose.time
                    approach.thresholdPose = pose
                    targetDoorApproach = approach
                    arrivalHoldPose = pose
                    arrivalHoldSetAt = pose.time
                    sentArrivalSecondConfirm = false
                    journey.observe(WayfindingSigns(target: .plate), entrance: .nearby(0))
                    log(pose.time, "doorApproach.thresholdAfterSideTurn", "hdg=\(Int(pose.heading.rounded())) door=\(approach.doorStatus.rawValue)")
                    return emit(OfflineCue(kind: .verifyArrival, text: doorThresholdGuidanceText(doorStatus: approach.doorStatus), interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 0, force: true)
                }
                if var approach = targetDoorApproach, approach.stage == .aligningToDoor, pose.normal {
                    let remDist = pose.position.groundDistance(approach.anchorWorldPos)
                    let toDoorHeading = remDist >= 0.25 ? (approach.anchorWorldPos - pose.position).heading : approach.doorHeading
                    if remDist <= 1.20 && !isTargetPlaqueVisuallyStillFar(approach, at: pose) {
                        approach.stage = .atDoorThreshold
                        approach.thresholdReachedAt = pose.time
                        approach.thresholdPose = pose
                        targetDoorApproach = approach
                        arrivalHoldPose = pose
                        arrivalHoldSetAt = pose.time
                        sentArrivalSecondConfirm = false
                        journey.observe(WayfindingSigns(target: .plate), entrance: .nearby(0))
                        log(pose.time, "doorApproach.thresholdAfterAlign", "dist=\(String(format: "%.2f", remDist))")
                        return emit(OfflineCue(kind: .verifyArrival, text: doorThresholdGuidanceText(doorStatus: approach.doorStatus), interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 0, force: true)
                    }
                    approach.stage = .walkingToDoor
                    approach.doorHeading = toDoorHeading
                    targetDoorApproach = approach
                    activeGoal = ActiveGoal(heading: toDoorHeading, kind: .targetPlaque, label: "走向\(destinationText)门口", setAt: pose)
                    log(pose.time, "doorApproach.aligned", "dist=\(String(format: "%.2f", remDist))")
                    return emit(OfflineCue(kind: .routeClue, text: "直走\(String(format: "%.1f", remDist))米，正对「\(destinationText)」门口。", interrupt: false, haptic: nil), at: pose.time, cooldown: 0, force: true)
                }
                if turn.setsCorridorGoalOnFinish {
                    activeGoal = ActiveGoal(heading: pose.heading, kind: .corridorDirection, label: turn.label, setAt: pose)
                    noteCorridorTravel(heading: pose.heading, at: pose)
                    if turn.direction != .around && !turn.isReturnFromDrift && turn.targetDegrees >= 55 {
                        lastCompletedCorridorTurn = (turn.direction, turn.originHeading, pose.heading, pose.time)
                    }
                } else if turn.label.contains("路牌") || turn.label.contains("标牌") || turn.label.contains("目录") {
                    pendingBoardReadout = (pose.heading, pose.position, pose.time + 6.5)
                    needsTargetSignCheck = true
                }
                log(pose.time, "turn.done", "\(turn.direction.rawValue) delta=\(Int(delta))")
                return nil
            }

            // Real-time wrong-way alert (at most once) when aiming at a specific door/sign/corridor.
            if !turn.reachedNotified && turn.direction != .around {
                let pastDriftMomentum = !turn.isReturnFromDrift || (pose.time - turn.startedAt >= 1.4)
                if progress <= -18 && !turn.nudgedWrongWay && turn.isAimingAtSighting && pastDriftMomentum {
                    turn.nudgedWrongWay = true
                    turn.lastProgressAt = pose.time
                    pendingTurn = turn
                    let rightDir = turn.direction == .left ? "左" : "右"
                    log(pose.time, "turn.wrongWay", "wanted=\(turn.direction.rawValue) delta=\(Int(delta))")
                    return emit(OfflineCue(kind: .status, text: "方向反了，改向\(rightDir)转，到位叫停。", interrupt: true, haptic: "warning"), at: pose.time, cooldown: 1.5)
                }
                // If the user still deliberately rotated > 40° the other way and settled, respect their view.
                if progress <= -40 && stepGate.motion.steadyForVision {
                    pendingTurn = nil
                    latestScene = nil
                    latestSceneReceivedAt = nil
                    needsFreshScene = true
                    log(pose.time, "turn.opposite", "wanted=\(turn.direction.rawValue) delta=\(Int(delta))")
                    return nil
                }
            }

            // Stopped-too-early coaching: fast (1.8s) if user already started turning and paused short,
            // patient (5.5s) if user hasn't started turning yet so we never talk over the first sentence!
            let pauseThreshold: Double = progress >= 10 ? 1.8 : 5.5
            if !turn.reachedNotified && stepGate.motion.steadyForVision
                && pose.time - turn.startedAt >= pauseThreshold && pose.time - turn.lastProgressAt >= 1.8 {
                if !turn.nudgedTooEarly {
                    turn.nudgedTooEarly = true
                    turn.lastProgressAt = pose.time
                    pendingTurn = turn
                    let dirWord = turn.direction == .around ? "掉头向后转" : (turn.direction == .left ? "向左转" : "向右转")
                    let prompt = progress >= 10
                        ? "还差一点，请继续\(dirWord)，到位我会叫停。"
                        : "请原地慢慢\(dirWord)，到位我会叫停。"
                    return emit(OfflineCue(kind: .turn, text: prompt, haptic: "guidance"), at: pose.time, cooldown: 3.5)
                }
                if pose.time - turn.startedAt >= 13.0 {
                    pendingTurn = nil
                    needsFreshScene = true
                    log(pose.time, "turn.expired", turn.direction.rawValue)
                    return nil
                }
            }
            pendingTurn = turn
            return nil
        }

        // 1A-detour. Active world-space obstacle detour walking leg -> automatically rejoin corridor/target once clear,
        // or stay seamlessly on an open corridor when escaping a wall without a locked door!
        if var detour = obstacleDetour, detour.stage == .walkingAround, pendingTurn == nil, activeSweep == nil, pose.normal {
            let walked = pose.position.groundDistance(detour.startedPos)
            if pose.time - detour.startedAt >= 12.0 && walked < 0.45 {
                obstacleDetour = nil
                if activeGoal?.kind == .detourAroundObstacle { activeGoal = nil }
                log(pose.time, "detour.expiredStationary", "walked=\(String(format: "%.2f", walked))")
            } else if walked >= detour.clearedDistanceMeters {
                if !detour.shouldRejoinOriginalHeading && targetDoorApproach == nil {
                    obstacleDetour = nil
                    activeGoal = ActiveGoal(heading: pose.heading, kind: .corridorDirection, label: "沿走廊找标识", setAt: pose)
                    noteCorridorTravel(heading: pose.heading, at: pose)
                    log(pose.time, "detour.doneStraight", "walked=\(String(format: "%.2f", walked))")
                } else {
                    let rejoinHeading: Double = {
                        if let approach = targetDoorApproach,
                           pose.position.groundDistance(approach.anchorWorldPos) >= 0.35 {
                            return (approach.anchorWorldPos - pose.position).heading
                        }
                        return detour.originalHeading
                    }()
                    let delta = turnAngle(rejoinHeading - pose.heading)
                    _ = stepGate.invalidate(at: pose.time, reason: .stepCompleted)
                    if abs(delta) >= 16.0 && abs(delta) <= 135.0 {
                        detour.stage = .rejoiningGoal
                        obstacleDetour = detour
                        let backDir: TurnDirection = delta < 0 ? .left : .right
                        let deg = min(90.0, abs(delta))
                        beginGuidedTurn(
                            backDir,
                            from: pose,
                            targetDegrees: deg,
                            stopDegrees: max(12.0, deg - 10.0),
                            label: "绕过障碍转回原方向",
                            setsCorridorGoalOnFinish: false,
                            isAimingAtSighting: true,
                            forceOverride: true
                        )
                        let backWord = backDir == .left ? "左" : "右"
                        log(pose.time, "detour.rejoinTurn", "walked=\(String(format: "%.2f", walked)) delta=\(Int(delta.rounded()))")
                        return emit(OfflineCue(kind: .turn, text: "已绕过障碍，向\(backWord)转回方向，到位叫停。", interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 0, force: true)
                    } else {
                        obstacleDetour = nil
                        if targetDoorApproach == nil {
                            activeGoal = ActiveGoal(heading: pose.heading, kind: .corridorDirection, label: "沿走廊找标识", setAt: pose)
                            noteCorridorTravel(heading: pose.heading, at: pose)
                        }
                        log(pose.time, "detour.doneStraight", "walked=\(String(format: "%.2f", walked)) delta=\(Int(delta.rounded()))")
                    }
                }
            }
        }

        // 1B. Live last-meter doorway progression (`aligningToDoor -> walkingToDoor (fine ±6.5° steering + countdown) -> turningIntoDoorway -> atDoorThreshold`).
        if var approach = targetDoorApproach, obstacleDetour == nil, pose.normal {
            let remDist = pose.position.groundDistance(approach.anchorWorldPos)
            if (approach.stage == .aligningToDoor || approach.stage == .walkingToDoor) && remDist > 5.8 {
                targetDoorApproach = nil
                if activeGoal?.kind == .targetPlaque { activeGoal = nil }
            } else {
            let along = (approach.anchorWorldPos - pose.position).dot(approach.approachNormal)
            if approach.stage == .turningIntoDoorway && pendingTurn == nil {
                let floorY = calibratedFloorY(at: pose)
                let hRad = pose.heading * .pi / 180.0
                let fwd = V3(sin(hRad), 0, -cos(hRad))
                approach.turnedIntoSideDoorway = true
                approach.stage = .atDoorThreshold
                approach.doorHeading = pose.heading
                approach.approachNormal = fwd
                approach.anchorWorldPos = V3(pose.position.x + fwd.x * 0.78, floorY, pose.position.z + fwd.z * 0.78)
                approach.thresholdReachedAt = pose.time
                approach.thresholdPose = pose
                targetDoorApproach = approach
                arrivalHoldPose = pose
                arrivalHoldSetAt = pose.time
                sentArrivalSecondConfirm = false
                journey.observe(WayfindingSigns(target: .plate), entrance: .nearby(0))
                return emit(OfflineCue(kind: .verifyArrival, text: doorThresholdGuidanceText(doorStatus: approach.doorStatus), interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 0, force: true)
            } else if approach.stage == .aligningToDoor && pendingTurn == nil {
                let toDoorHeading = remDist >= 0.25 ? (approach.anchorWorldPos - pose.position).heading : approach.doorHeading
                if remDist <= 1.20 && !isTargetPlaqueVisuallyStillFar(approach, at: pose) {
                    approach.stage = .atDoorThreshold
                    approach.thresholdReachedAt = pose.time
                    approach.thresholdPose = pose
                    targetDoorApproach = approach
                    arrivalHoldPose = pose
                    arrivalHoldSetAt = pose.time
                    sentArrivalSecondConfirm = false
                    journey.observe(WayfindingSigns(target: .plate), entrance: .nearby(0))
                    return emit(OfflineCue(kind: .verifyArrival, text: doorThresholdGuidanceText(doorStatus: approach.doorStatus), interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 0, force: true)
                }
                approach.stage = .walkingToDoor
                approach.doorHeading = toDoorHeading
                approach.lastFineCoachAt = pose.time
                approach.lastAnnouncedMeterBucket = Int(remDist.rounded())
                targetDoorApproach = approach
                activeGoal = ActiveGoal(heading: toDoorHeading, kind: .targetPlaque, label: "走向\(destinationText)门口", setAt: pose)
                needsFreshScene = true
            } else if approach.stage == .walkingToDoor {
                if remDist <= 1.18 || (along <= 0.92 && remDist <= 1.48) {
                    // Hard visual proximity gate: NEVER declare arrival while the camera is STILL seeing a small far plaque!
                    if isTargetPlaqueVisuallyStillFar(approach, at: pose) {
                        let floorY = calibratedFloorY(at: pose)
                        let hRad = approach.doorHeading * .pi / 180.0
                        let extDist: Double = {
                            if let bh = approach.lastSightingBoxH, let bw = approach.lastSightingBoxW {
                                return max(2.6, min(6.5, 0.60 * (0.056 / max(0.008, bh)) + 0.40 * (0.170 / max(0.018, bw))))
                            }
                            return 3.0
                        }()
                        approach.anchorWorldPos = V3(pose.position.x + sin(hRad) * extDist, floorY, pose.position.z - cos(hRad) * extDist)
                        approach.announcedHalfway = false
                        approach.lastAnnouncedMeterBucket = Int(extDist.rounded())
                        targetDoorApproach = approach
                        log(pose.time, "doorApproach.extendedFarPlaque", "newDist=\(String(format: "%.1f", extDist)) h=\(String(format: "%.3f", approach.lastSightingBoxH ?? 0)) w=\(String(format: "%.3f", approach.lastSightingBoxW ?? 0))")
                        return nil
                    }
                    // Offset door alignment (e.g. corner wall plaque `SC336` while actual double doors sit right next to it!):
                    if !approach.didOffsetDoorAlign,
                       let s = latestScene,
                       pose.time - s.pose.time <= 3.5,
                       abs(turnAngle(s.pose.heading - pose.heading)) <= 35,
                       s.fact.doorStatus != .none,
                       (s.fact.doorRegion == .left || s.fact.doorRegion == .right) {
                        let isLeftDoor = s.fact.doorRegion == .left
                        approach.didOffsetDoorAlign = true
                        approach.doorStatus = s.fact.doorStatus
                        approach.stage = .aligningToDoor
                        targetDoorApproach = approach
                        _ = stepGate.invalidate(at: pose.time, reason: .targetChanged)
                        beginGuidedTurn(isLeftDoor ? .left : .right, from: pose, targetDegrees: 28, stopDegrees: 18,
                                        label: "正对\(destinationText)房门", setsCorridorGoalOnFinish: false, isAimingAtSighting: true, forceOverride: true)
                        let sideWord = isLeftDoor ? "左" : "右"
                        log(pose.time, "doorApproach.offsetDoorAlign", "side=\(s.fact.doorRegion.rawValue) door=\(s.fact.doorStatus.rawValue)")
                        return emit(OfflineCue(kind: .turn, text: "停！向\(sideWord)微调对准「\(destinationText)」房门，到位叫停。", interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 0, force: true)
                    }
                    _ = stepGate.invalidate(at: pose.time, reason: .stepCompleted)
                    activeGoal = nil
                    pendingTurn = nil
                    activeSweep = nil
                    if let s = latestScene, s.fact.doorStatus != .none, s.fact.doorRegion == .center,
                       pose.time - s.pose.time <= 4.0, abs(turnAngle(s.pose.heading - approach.doorHeading)) <= 32 {
                        approach.doorStatus = s.fact.doorStatus
                    }
                    // Side-wall corridor doorway check: if the target sign was on the left/right corridor wall
                    // and the user walked up parallel along the corridor (e.g. facing a glass partition with the
                    // actual restroom door 90° to their side!), NEVER falsely declare threshold facing the wall —
                    // turn them squarely into the side doorway first!
                    let needsSideTurn: Bool = {
                        guard approach.sideWall == .left || approach.sideWall == .right,
                              approach.doorStatus != .openWalkable,
                              !approach.turnedIntoSideDoorway,
                              let corrH = approach.corridorApproachHeading else { return false }
                        let turned = turnAngle(pose.heading - corrH)
                        return approach.sideWall == .left ? (turned > -38) : (turned < 38)
                    }()
                    if needsSideTurn {
                        let isLeftWall = approach.sideWall == .left
                        approach.stage = .turningIntoDoorway
                        targetDoorApproach = approach
                        beginGuidedTurn(isLeftWall ? .left : .right, from: pose, targetDegrees: 75, stopDegrees: 58,
                                        label: "转正面对\(destinationText)门口", setsCorridorGoalOnFinish: false, isAimingAtSighting: true, forceOverride: true)
                        let sideWord = isLeftWall ? "左" : "右"
                        log(pose.time, "doorApproach.turnIntoSideDoor", "side=\(approach.sideWall.rawValue) dist=\(String(format: "%.2f", remDist))")
                        return emit(OfflineCue(kind: .turn, text: "停！向\(sideWord)转正对「\(destinationText)」门口，到位叫停。", interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 0, force: true)
                    }
                    approach.stage = .atDoorThreshold
                    approach.thresholdReachedAt = pose.time
                    approach.thresholdPose = pose
                    targetDoorApproach = approach
                    arrivalHoldPose = pose
                    arrivalHoldSetAt = pose.time
                    sentArrivalSecondConfirm = false
                    journey.observe(WayfindingSigns(target: .plate), entrance: .nearby(0))
                    log(pose.time, "doorApproach.threshold", "dist=\(String(format: "%.2f", remDist)) door=\(approach.doorStatus.rawValue)")
                    return emit(OfflineCue(kind: .verifyArrival, text: doorThresholdGuidanceText(doorStatus: approach.doorStatus), interrupt: true, haptic: "arrival"), at: pose.time, cooldown: 0, force: true)
                }
                if !approach.announcedHalfway && remDist <= 1.65 && remDist > 1.20,
                   pose.time - lastCueAt >= 1.4 {
                    if let cue = emit(
                        OfflineCue(kind: .status, text: "还有一小步到门口，请放慢脚步。", interrupt: false, haptic: "alignment"),
                        at: pose.time,
                        cooldown: 1.4,
                        force: true
                    ) {
                        approach.announcedHalfway = true
                        approach.lastFineCoachAt = pose.time
                        targetDoorApproach = approach
                        return cue
                    }
                }
                // Live 60Hz fine blind-first directional steering & meter countdown toward the destination doorway!
                let toDoorHeading = remDist >= 0.25 ? (approach.anchorWorldPos - pose.position).heading : approach.doorHeading
                let liveBearing = turnAngle(toDoorHeading - pose.heading)
                if remDist > 1.35 {
                    let distLabel = String(format: "%.1f", remDist)
                    if abs(liveBearing) >= 15.0 && pose.time - approach.lastFineCoachAt >= 2.8 {
                        let isLeft = liveBearing < 0
                        approach.lastFineCoachAt = pose.time
                        approach.lastFineBiasSign = isLeft ? -1 : 1
                        approach.doorHeading = toDoorHeading
                        targetDoorApproach = approach
                        let dirWord = isLeft ? "左" : "右"
                        log(pose.time, "doorApproach.fineSteer", "bearing=\(Int(liveBearing.rounded())) dist=\(distLabel)")
                        return emit(
                            OfflineCue(kind: .status, text: "微调向\(dirWord)转，门口距\(distLabel)米。", interrupt: false, haptic: nil),
                            at: pose.time,
                            cooldown: 2.8
                        )
                    } else if abs(liveBearing) >= 6.5 && pose.time - approach.lastFineCoachAt >= 2.6 {
                        let isLeft = liveBearing < 0
                        approach.lastFineCoachAt = pose.time
                        approach.lastFineBiasSign = isLeft ? -1 : 1
                        approach.doorHeading = toDoorHeading
                        targetDoorApproach = approach
                        let dirWord = isLeft ? "左" : "右"
                        log(pose.time, "doorApproach.fineSteer", "bearing=\(Int(liveBearing.rounded())) dist=\(distLabel)")
                        return emit(
                            OfflineCue(kind: .status, text: "微调向\(dirWord)靠，距「\(destinationText)」\(distLabel)米。", interrupt: false, haptic: nil),
                            at: pose.time,
                            cooldown: 2.8
                        )
                    } else if abs(liveBearing) <= 4.0 && approach.lastFineBiasSign != 0 && pose.time - approach.lastFineCoachAt >= 0.8 {
                        approach.lastFineBiasSign = 0
                        approach.lastFineCoachAt = pose.time
                        approach.doorHeading = toDoorHeading
                        targetDoorApproach = approach
                        log(pose.time, "doorApproach.fineAligned", "dist=\(distLabel)")
                        return emit(
                            OfflineCue(kind: .status, text: "正了，直走，还有\(distLabel)米！", interrupt: false, haptic: "arrival"),
                            at: pose.time,
                            cooldown: 0,
                            force: true
                        )
                    } else if abs(liveBearing) <= 6.0 {
                        let meterBucket = Int(remDist.rounded())
                        if (meterBucket == 3 || meterBucket == 2),
                           meterBucket < approach.lastAnnouncedMeterBucket,
                           pose.time - approach.lastFineCoachAt >= 2.8,
                           pose.time - lastCueAt >= 2.2 {
                            approach.lastAnnouncedMeterBucket = meterBucket
                            approach.lastFineCoachAt = pose.time
                            targetDoorApproach = approach
                            log(pose.time, "doorApproach.countdown", "meters=\(meterBucket)")
                            return emit(
                                OfflineCue(kind: .status, text: "直走，还有\(meterBucket)米到「\(destinationText)」。", interrupt: false, haptic: nil),
                                at: pose.time,
                                cooldown: 2.2
                            )
                        }
                    }
                }
            }
            }
        }

        // 2. Explicit 360° "环绕四周" sweep mode tracking.
        // Require a TRUE full circle (`visitedSectors.count >= 11` out of 12 compass sectors AND `>= 300°`)
        // before completing `.clueFirst` — NEVER aborting early at 90°–198° on a 14s timer!
        if var sweep = activeSweep {
            sweep.recordArc(to: pose.heading, at: pose.time)
            if sweep.mode == .clueFirst
                && (sweep.completedFullCircle || (pose.time - sweep.startedAt >= 55.0 && sweep.visitedSectors.count >= 8)) {
                return finishClueFirstSweep(sweep, at: pose)
            }
            if stepGate.motion.yawRateDegPerSec > 58 && !sweep.warnedTooFast && pose.time - sweep.startedAt >= 1.5 {
                sweep.warnedTooFast = true
                sweep.lastHintAt = pose.time
                activeSweep = sweep
                return emit(OfflineCue(kind: .status, text: "慢一点转。", interrupt: false, haptic: nil), at: pose.time, cooldown: 3.5)
            }
            if !sweep.midwayPrompted && sweep.visitedSectors.count >= 6 && sweep.visitedSectors.count <= 8
                && abs(sweep.signedYawDegrees) >= 155
                && pose.time - sweep.startedAt >= 4.0 && pose.time - lastCueAt >= 4.5 {
                sweep.midwayPrompted = true
                sweep.lastHintAt = pose.time
                activeSweep = sweep
                let dirWord = sweep.spinSign >= 0 ? "顺时针" : "逆时针"
                return emit(OfflineCue(kind: .inspect, text: "已转过半圈，继续\(dirWord)慢转。", interrupt: false, haptic: "guidance"), at: pose.time, cooldown: 5.0)
            }
            // Only gently nudge if user genuinely paused turning for >= 5.5s AND isn't already nearly done (< 250°),
            // preventing `0.03s` double-speech collisions right before `finishClueFirstSweep`!
            if stepGate.motion.steadyForVision
                && sweep.visitedSectors.count <= 8 && abs(sweep.signedYawDegrees) < 250
                && pose.time - sweep.lastProgressAt >= 5.5
                && pose.time - sweep.lastHintAt >= 7.0 && pose.time - lastCueAt >= 6.0 {
                sweep.lastHintAt = pose.time
                activeSweep = sweep
                let dirWord = sweep.spinSign >= 0 ? "顺时针" : "逆时针"
                return emit(OfflineCue(kind: .inspect, text: "继续\(dirWord)慢转一圈。", interrupt: false), at: pose.time, cooldown: 6.0)
            }
            activeSweep = sweep
            return nil
        }

        // 3. From 60Hz pose updates, ONLY issue a newly ready forward step (`allowNonReadyCues: false`) —
        // NEVER emit repeated hazard/inspect/turn alerts at 60Hz!
        if let goal = activeGoal, !honestStopped, let scene = latestScene,
           abs(turnAngle(goal.heading - pose.heading)) <= 26 {
            return evaluateStepOrTurn(at: pose, goal: goal, scene: scene.fact, scenePose: scene.pose, allowNonReadyCues: false)
        }
        return nil
    }

    /// Fast Apple Vision door sighting (~0.55s) so sweeping past a door during "环绕四周" triggers
    /// an IMMEDIATE stop & turn-back instead of waiting 4s for VLM while holding completely still!
    /// Requires neural "door" classification (`confidence >= 0.80`) so bookshelves/curtains don't false-trigger.
    mutating func ingestFastDoorSighting(region: SceneRegion, confidence: Double, at capturePose: FramePose, currentPose: FramePose) -> OfflineCue? {
        guard journey.stage != .arrived, !checkArrivalHold(at: currentPose),
              (journey.requiresExit || journey.searchTarget.isClassroomDoor),
              capturePose.normal, currentPose.normal,
              capturePose.id.sameWorld(currentPose.id),
              (0...2.5).contains(currentPose.time - capturePose.time),
              capturePose.position.groundDistance(currentPose.position) <= 0.50,
              stepGate.activePermit == nil,
              pendingTurn == nil,
              confidence >= 0.80,
              region != .none else { return nil }

        // Only fire when actively sweeping or we haven't already confirmed a door in the current view.
        let alreadyOnDoor = latestScene.map { $0.fact.doorStatus != .none && currentPose.time - $0.pose.time < 8.0 } ?? false
        guard activeSweep != nil || !alreadyOnDoor else { return nil }
        guard currentPose.time - lastFastDoorAt >= 4.0 else { return nil }

        let doorHeading = turnAngle(capturePose.heading + (region.approximateAngle ?? 0))
        rejectedDoorHeadings.removeAll { currentPose.time - $0.time > 25 }
        if rejectedDoorHeadings.contains(where: { abs(turnAngle($0.heading - doorHeading)) <= 26 }) {
            return nil
        }

        lastFastDoorAt = currentPose.time
        lastFastDoorHeading = (doorHeading, currentPose.time)
        activeSweep = nil
        honestStopped = false
        needsFreshScene = true

        let delta = turnAngle(doorHeading - currentPose.heading)
        log(currentPose.time, "fastDoor.spotted", "region=\(region.rawValue) conf=\(String(format: "%.2f", confidence)) delta=\(Int(delta))")
        if abs(delta) <= 22 {
            return emit(OfflineCue(kind: .status, text: "停！正前方有门，站稳确认。", interrupt: true, haptic: "arrival"), at: currentPose.time, cooldown: 3.0)
        }
        let dir: TurnDirection = abs(delta) >= 145 ? .around : (delta < 0 ? .left : .right)
        let targetDeg = min(165, abs(delta))
        let stopDeg = max(14, targetDeg - 13)
        beginGuidedTurn(dir, from: currentPose, targetDegrees: targetDeg, stopDegrees: stopDeg, label: "转回刚才扫到的门", isAimingAtSighting: true)
        let sideWord = dir == .around ? "身后" : (dir == .left ? "左侧" : "右侧")
        let turnWord = dir == .around ? "掉头向后转" : (dir == .left ? "向左转回" : "向右转回")
        return emit(OfflineCue(kind: .turn, text: "停！\(turnWord)对准\(sideWord)门，到位叫停。", interrupt: true, haptic: "arrival"), at: currentPose.time, cooldown: 3.0)
    }

    /// Fast ~12ms Neural-Engine pedestrian side-yield / close-stop avoidance while walking straight along corridors.
    mutating func ingestFastPedestrianSighting(midX: Double, height: Double, at pose: FramePose) -> OfflineCue? {
        if let ped = activeFastPedestrian, pose.time - ped.seenAt > 2.2 {
            activeFastPedestrian = nil
        }
        guard journey.stage != .arrived,
              !honestStopped,
              pendingTurn == nil,
              activeSweep == nil,
              stepGate.activePermit != nil,
              targetDoorApproach?.stage != .atDoorThreshold,
              targetDoorApproach?.stage != .enteredDoorway,
              height >= 0.32,
              (0.18...0.82).contains(midX) else { return nil }

        let isCloseCenter = height >= 0.54 && (0.32...0.68).contains(midX)
        let personSide = midX < 0.50 ? -1 : 1
        activeFastPedestrian = (side: personSide, isCloseStop: isCloseCenter, seenAt: pose.time)

        guard pose.time - lastFastPedestrianSpeechAt >= 4.8 else { return nil }
        lastFastPedestrianSpeechAt = pose.time
        log(pose.time, "fastPedestrian.spotted", "side=\(personSide) h=\(String(format: "%.2f", height)) close=\(isCloseCenter)")

        if isCloseCenter {
            _ = stepGate.invalidate(at: pose.time, reason: .person)
            return emit(OfflineCue(
                kind: .emergencyStop,
                text: "前方近处有人，请先停步避让。",
                interrupt: true,
                haptic: "warning"
            ), at: pose.time, cooldown: 1.5, force: true)
        }
        let yieldDir = personSide < 0 ? "右" : "左"
        let sideWord = personSide < 0 ? "左侧" : "右侧"
        return emit(OfflineCue(
            kind: .inspect,
            text: "前方\(sideWord)有人，请稍向\(yieldDir)边靠一靠避让。",
            interrupt: true,
            haptic: "warning"
        ), at: pose.time, cooldown: 2.5, force: true)
    }

    /// Consume real-time near-field checks (~4–10 Hz).
    /// Preempts ACTIVE forward steps IMMEDIATELY on person/drop/close-obstacle;
    /// stays calm (zero alarm spam!) when standing still, sweeping around, or turning in place.
    mutating func ingestNear(_ field: NearField) -> OfflineCue? {
        guard journey.stage != .arrived, !honestStopped else { return nil }
        if checkArrivalHold(at: field.pose) {
            return nil
        }
        let wasActive = stepGate.activePermit != nil
        let wasContinuous = stepGate.activePermit?.pace == .continuousCorridor
        let emptyAhead = visuallyEmptyCorridor(at: field.pose)
        let approachingDoor = activeGoal?.kind == .closedExitDoor
        if let hazard = stepGate.sampleNear(field, visuallyEmptyCorridor: emptyAhead, approachingClosedDoor: approachingDoor) {
            if wasActive || field.pose.time - lastHazardLogAt >= 1.5 {
                lastHazardLogAt = field.pose.time
                log(field.pose.time, "hazard.\(hazard.rawValue)", "frontBlocked; activeStep=\(wasActive); moving=\(stepGate.isMoving)")
            }
            // Steps/drop detected by near-field -> immediate white-cane caution (NEVER forbid forward traversal!).
            if hazard == .drop {
                return ingestStepWarning(source: "nearDrop", at: field.pose)
            }
            // Approaching a closed exit door and reached <= 1.25m -> clean stop & door-handle guidance!
            if hazard == .obstacle, activeGoal?.kind == .closedExitDoor,
               let m = stepGate.nearestCenterMeters(at: field.pose), m <= 1.25 {
                activeGoal = nil
                journey.reachedWaypoint(.door)
                return emit(OfflineCue(kind: .verifyArrival, text: "停！已经接近正前方的门，轻探门把手。", interrupt: true, haptic: "warning"), at: field.pose.time, cooldown: 4.5, force: wasActive)
            }
            // If an active detour leg ITSELF encounters a close obstacle: respect a 2.2s post-turn settle window,
            // then try the opposite side once before falling back cleanly to a 360° scan!
            if hazard == .obstacle, let detour = obstacleDetour, detour.stage == .walkingAround, pendingTurn == nil {
                guard field.pose.time - detour.startedAt >= 2.2 else { return nil }
                // Wait for a genuine 3D plane OR non-empty corridor before aborting the detour walk!
                guard field.frontBlockingPlaneMeters != nil || !emptyAhead else { return nil }
                if !detour.triedLeft || !detour.triedRight {
                    let otherSide: TurnDirection = detour.triedLeft ? .right : .left
                    return beginObstacleDetour(
                        side: otherSide,
                        obstacleDist: stepGate.nearestCenterMeters(at: field.pose) ?? 0.9,
                        isGlass: detour.isGlassBarrier,
                        at: field.pose,
                        priorTriedLeft: detour.triedLeft,
                        priorTriedRight: detour.triedRight,
                        allowImmediateSideFlip: true
                    )
                }
                obstacleDetour = nil
                activeGoal = nil
                pendingTurn = nil
                startSweepIfNeeded(at: field.pose, lookingFor: "路牌或通道", mode: .clueFirst)
                return emit(OfflineCue(kind: .inspect, text: "停！两侧受阻，顺时针慢转一圈找路牌。", interrupt: true, haptic: "warning"), at: field.pose.time, cooldown: 3.5, force: true)
            }
            // Active step or actively walking -> IMMEDIATE stop; if an open 3D/visual detour side is ALREADY clear, plan detour immediately!
            if wasActive || stepGate.isMoving {
                // Never interrupt our own active detour turn while the user is still decelerating from the initial stop!
                if pendingTurn != nil || obstacleDetour?.stage == .turningOut || obstacleDetour?.stage == .rejoiningGoal {
                    return nil
                }
                if hazard == .obstacle && activeSweep == nil && obstacleDetour == nil {
                    let knownOpen = stepGate.openDetourSide(at: field.pose)
                    if knownOpen == .left || knownOpen == .right {
                        return beginObstacleDetour(
                            side: knownOpen == .left ? .left : .right,
                            obstacleDist: stepGate.nearestCenterMeters(at: field.pose) ?? 0.95,
                            isGlass: false,
                            at: field.pose
                        )
                    }
                    lastBlockedObstacleSpot = (field.pose.position, field.pose.time)
                }
                if hazard != .person { activeGoal = nil }
                needsFreshScene = true
                return emit(hazardStopCue(hazard, moving: true), at: field.pose.time, cooldown: 4.5, force: wasActive)
            }
            // Standing still while sweeping, turning in place, or actively detouring -> NEVER buzz or shout false alarms!
            guard activeSweep == nil, pendingTurn == nil, obstacleDetour == nil else {
                return nil
            }
            // Standing still facing an obstacle after stopping (`>= 1.8s`) -> actively plan a detour turn instead of freezing forever!
            if hazard == .obstacle, (activeGoal != nil || targetDoorApproach != nil || lastBlockedObstacleSpot != nil) {
                let openSide = stepGate.openDetourSide(at: field.pose)
                let stuckAtObstacle: Bool = {
                    guard let spot = lastBlockedObstacleSpot else { return false }
                    return field.pose.time - spot.time >= 1.8
                        && field.pose.time - spot.time <= 18.0
                        && spot.position.groundDistance(field.pose.position) <= 0.85
                }()
                if openSide == .left || openSide == .right || stuckAtObstacle {
                    lastBlockedObstacleSpot = nil
                    let chosen = resolveDetourSide(at: field.pose, explicit: openSide)
                    return beginObstacleDetour(
                        side: chosen,
                        obstacleDist: stepGate.nearestCenterMeters(at: field.pose) ?? 0.95,
                        isGlass: false,
                        at: field.pose
                    )
                }
                lastBlockedObstacleSpot = (field.pose.position, field.pose.time)
            }
            guard activeGoal != nil else { return nil }
            // Standing still facing an active forward goal -> calm ONE-SHOT notice with reliable warning priority!
            switch hazard {
            case .drop:
                return ingestStepWarning(source: "nearDrop", at: field.pose)
            case .person:
                return emit(OfflineCue(kind: .status, text: "停一下，前方有人。", interrupt: false, haptic: nil), at: field.pose.time, cooldown: 6.5)
            case .obstacle:
                activeGoal = nil
                needsFreshScene = true
                return emit(OfflineCue(kind: .inspect, text: "停！前方有障碍，站稳找绕行。", interrupt: false, haptic: "warning"), at: field.pose.time, cooldown: 6.5)
            }
        }
        // 30Hz Geometric Open-Corridor Lock-On during corridor-seeking guided turns:
        // When turning after a directional sign or corner, lock straight onto the physical corridor centerline
        // as soon as 30Hz ARKit detects aligned flanking walls + >= 4.2m unobstructed forward sightline (2 frames),
        // so we NEVER overshoot past an open corridor into a side wall while waiting for 1.5s VLM!
        if let turn = pendingTurn, !turn.reachedNotified, turn.locksOnOpenCorridor, field.pose.normal,
           field.frontBlockingPlaneMeters == nil,
           (field.approachingFrontWallMeters ?? 9.9) > 3.4,
           let openDepth = field.openForwardDepthMeters, openDepth >= 4.2,
           let wallH = field.corridorWallHeading,
           (field.leftWallMeters != nil || field.rightWallMeters != nil),
           abs(turnAngle(wallH - field.pose.heading)) <= 15.0 {
            let progress = turnProgress(turn, at: field.pose.heading)
            let minLock: Double = turn.direction == .around ? 120.0 : 18.0
            let aroundOK: Bool = turn.direction != .around
                || abs(turnAngle(field.pose.heading - turnAngle(turn.originHeading + 180.0))) <= 48.0
            if progress >= minLock && aroundOK {
                turnOpenCorridorNearStreak += 1
                if turnOpenCorridorNearStreak >= 2 {
                    turnOpenCorridorNearStreak = 0
                    pendingTurn = nil
                    lastTurnCompletedAt = field.pose.time
                    activeSweep = nil
                    lastCompletedCorridorTurn = nil
                    honestStopped = false
                    activeGoal = ActiveGoal(heading: wallH, kind: .corridorDirection, label: turn.label, setAt: field.pose)
                    noteCorridorTravel(heading: wallH, at: field.pose)
                    recordOpenCorridor(heading: wallH, at: field.pose)
                    log(field.pose.time, "turn.corridorLockedNear", "dir=\(turn.direction.rawValue) prog=\(Int(progress)) wallH=\(Int(wallH)) depth=\(String(format: "%.1f", openDepth))")
                    return emit(OfflineCue(kind: .status, text: "到位了，正前方就是走廊，请停住！", interrupt: true, haptic: "arrival"), at: field.pose.time, cooldown: 0, force: true)
                }
            } else {
                turnOpenCorridorNearStreak = 0
            }
        } else {
            turnOpenCorridorNearStreak = 0
        }

        // Proactive 30Hz T-junction / end-of-corridor lookahead: stop cleanly AT the junction stop line
        // (`wallDist <= 2.45m`, ~1.15m before the end wall — NEVER after walking past it into the wall!).
        let reachedAnchoredJunctionStop: Bool = {
            guard let jStop = upcomingJunctionStopPos, field.pose.time - jStop.time <= 10.0 else { return false }
            return field.pose.position.groundDistance(jStop.position) <= 1.25
        }()
        if wasContinuous,
           targetDoorApproach == nil,
           obstacleDetour == nil,
           pendingTurn == nil,
           activeSweep == nil,
           !journey.requiresExit,
           !journey.searchTarget.isClassroomDoor,
           (stepGate.approachingWallStreak >= 3 || reachedAnchoredJunctionStop),
           !hasScannedJunctionNear(field.pose),
           !hasRecentSignDirection(near: field.pose) {
            _ = stepGate.invalidate(at: field.pose.time, reason: .targetChanged)
            activeGoal = nil
            upcomingJunctionStopPos = nil
            needsInitialClueSweep = false
            recordJunctionScan(at: field.pose)
            lastCluePose = field.pose
            lastProactiveSweepAt = field.pose.time
            startSweepIfNeeded(at: field.pose, lookingFor: "路牌、目录或门牌", mode: .clueFirst)
            log(field.pose.time, "sweep.earlyWallJunction", "wallDist=\(String(format: "%.2f", stepGate.latestApproachingWallMeters ?? 0)) anchored=\(reachedAnchoredJunctionStop)")
            return emit(OfflineCue(kind: .inspect, text: "停！前方路口，顺时针慢转一圈观察。", interrupt: true, haptic: "warning"), at: field.pose.time, cooldown: 3.5, force: true)
        }
        // Proactive early junction STOP LINE: when walking down a straight corridor and 30Hz ARKit plane/feature geometry
        // confirms an approaching end-wall or T-junction 2.55..6.00m ahead, anchor the world-space red/white STOP LINE
        // immediately so the user sees it ahead BEFORE reaching the hard-stop zone!
        if wasContinuous,
           targetDoorApproach == nil,
           obstacleDetour == nil,
           pendingTurn == nil,
           activeSweep == nil,
           !journey.requiresExit,
           !journey.searchTarget.isClassroomDoor,
           upcomingJunctionStopPos == nil,
           let wallDist = stepGate.stableVisualWallStopMeters(at: field.pose),
           (2.55...6.00).contains(wallDist),
           !hasScannedJunctionNear(field.pose),
           !hasRecentSignDirection(near: field.pose) {
            let rad = (stepGate.activePermit?.targetHeading ?? field.pose.heading) * .pi / 180.0
            let fwd = V3(sin(rad), 0, -cos(rad))
            let stopAhead = max(1.30, min(4.2, wallDist - 1.20))
            upcomingJunctionStopPos = (field.pose.position + fwd * stopAhead, field.pose.time)
            log(field.pose.time, "junction.stopLineAnchored", "ahead=\(String(format: "%.2f", stopAhead))")
            return emit(OfflineCue(kind: .status, text: "前方路口，慢走准备停步观察。", interrupt: false, haptic: nil), at: field.pose.time, cooldown: 5.5)
        }
        // Passable foreground person on left/right side -> NEVER stop! Remind to slow down & keep to the open side!
        if pendingTurn == nil, activeSweep == nil,
           let avoidance = stepGate.evaluatePersonAvoidance(in: field),
           avoidance == .keepLeft || avoidance == .keepRight,
           field.pose.time - lastPersonPassCueAt >= 5.5 {
            lastPersonPassCueAt = field.pose.time
            let text = avoidance == .keepRight
                ? "靠右慢走，前方左侧有人。"
                : "靠左慢走，前方右侧有人。"
            log(field.pose.time, "hazard.personSidestep", avoidance == .keepRight ? "keepRight" : "keepLeft")
            return emit(OfflineCue(kind: .status, text: text, interrupt: false, haptic: nil), at: field.pose.time, cooldown: 4.5)
        }
        if pendingTurn == nil, activeSweep?.mode == .clueFirst, field.pose.normal,
           field.frontBlockingPlaneMeters == nil,
           (field.approachingFrontWallMeters ?? 9.9) > 3.0 {
            let alignedFlankingWall: Double? = {
                guard let wallH = field.corridorWallHeading,
                      abs(turnAngle(wallH - field.pose.heading)) <= 18.0,
                      (field.leftWallMeters != nil || field.rightWallMeters != nil) else { return nil }
                return wallH
            }()
            if let wallH = alignedFlankingWall {
                activeSweep?.addGeometricCorridor(wallH)
            } else if let depth = field.openForwardDepthMeters, depth >= 3.4 {
                activeSweep?.addGeometricCorridor(field.pose.heading)
            }
        }
        if pendingTurn == nil, activeSweep == nil {
            if obstacleDetour?.stage == .walkingAround,
               targetDoorApproach == nil,
               field.pose.time - lastOutsideTargetPlaqueAt > 16.0,
               let wallH = field.corridorWallHeading,
               abs(turnAngle(wallH - field.pose.heading)) <= 16.0,
               (field.leftWallMeters != nil || field.rightWallMeters != nil) {
                obstacleDetour = nil
                activeGoal = ActiveGoal(heading: wallH, kind: .corridorDirection, label: "沿走廊找标识", setAt: field.pose)
                noteCorridorTravel(heading: wallH, at: field.pose)
                log(field.pose.time, "detour.escapedToCorridor", "via=wallAxis hdg=\(Int(wallH.rounded()))")
            }
            if let lockedWall = stepGate.updateCorridorWallAlignment(from: field) {
                log(field.pose.time, "walk.wallAxisLock", "heading=\(Int(lockedWall.rounded()))")
            }
            if let wallDrift = stepGate.evaluateSideWallDrift(in: field) {
                return driftCorrectionCue(wallDrift, at: field.pose.time)
            }
            if let headingDrift = stepGate.evaluateWalkingDrift(at: field.pose) {
                return driftCorrectionCue(headingDrift, at: field.pose.time)
            }
        }
        if let pose = lastPose, pendingTurn == nil, activeSweep == nil, let goal = activeGoal, !honestStopped, let scene = latestScene,
           abs(turnAngle(goal.heading - pose.heading)) <= 26 {
            return evaluateStepOrTurn(at: pose, goal: goal, scene: scene.fact, scenePose: scene.pose, allowNonReadyCues: false)
        }
        return nil
    }

    /// Consume corroborated OCR / Vision sign readings (`WayfindingSigns`).
    /// Ground-truth authority for room plaques, ranges, arrows, restrictions, and room progression.
    mutating func ingestSigns(_ signs: WayfindingSigns, ocrLines: [SignLine], at pose: FramePose,
                              currentPose: FramePose? = nil, entrance: EntranceProximity?) -> OfflineCue? {
        guard journey.stage != .arrived, pose.normal else { return nil }
        let nowPose = currentPose ?? pose
        if signs.target == .plate || signs.target == .mention {
            lastOutsideTargetPlaqueAt = nowPose.time
            lastTargetPlateSighting = (pose.heading, pose.position, nowPose.time)
        }
        if checkArrivalHold(at: nowPose) {
            let atActualThreshold = targetDoorApproach == nil
                || targetDoorApproach?.stage == .atDoorThreshold
                || targetDoorApproach?.stage == .enteredDoorway
            if !sentArrivalSecondConfirm,
               atActualThreshold,
               (signs.target == .plate || signs.target == .mention),
               nowPose.time - arrivalHoldSetAt >= 8.0 {
                sentArrivalSecondConfirm = true
                log(nowPose.time, "sign.arrivalReconfirmed", "target=\(destinationText)")
                return emit(OfflineCue(kind: .verifyArrival, text: "已确认正前方是「\(destinationText)」门口，点下方完成导航或右下角结束按钮。", interrupt: false, haptic: "arrival"), at: nowPose.time, cooldown: 6.0)
            }
            return nil
        }
        let wasSweeping = activeSweep != nil
        station.syncStation(nowPose)
        if let floor = signs.currentLevel ?? signs.overviewLevel {
            confirmedFloor = floor
        }
        if inferredBuildingPrefix == nil, let inferred = SignParser.inferBuildingPrefix(from: ocrLines) {
            inferredBuildingPrefix = inferred
            log(nowPose.time, "reason.prefix", "inferred=\(inferred) target=\(effectiveTargetRoomCode ?? destinationText)")
        }
        for clue in signs.roomRanges {
            let entry = clue.text + (clue.arrow.map { " \($0.rawValue)" } ?? "")
            if !seenRangeSummaries.contains(entry) {
                seenRangeSummaries.append(entry)
                if seenRangeSummaries.count > 6 { seenRangeSummaries.removeFirst() }
            }
            if !clue.containsTarget, let clueArrow = clue.arrow {
                recordExcludedWingArrow(clueArrow, boardHeading: pose.heading, at: nowPose)
            }
        }
        let isClueFirstSweep = activeSweep?.mode == .clueFirst
        let hasRelevantRoomRange = isSeekingRoomNumber && !signs.roomRanges.isEmpty
        let hasActionableSign = signs.restricted
            || signs.target != nil
            || signs.oppositeFacility != nil
            || hasRelevantRoomRange
            || (isSeekingRoomNumber && signs.blockHintArrow != nil)
            || (isSeekingFloorTransfer && signs.transferArrow != nil)
        let hasStrongSign = hasActionableSign || (signs.nearbyRoom != nil && isSeekingRoomNumber && !isClueFirstSweep)
        if hasStrongSign {
            markClueFound(at: nowPose)
            lastDecodedSignAt = nowPose.time
            activeSweep = nil
            // Only clear an active turn when we see an arrival plate (NOT while actively detouring around an obstacle!),
            // a restriction, or when the user turned to read a board!
            if signs.restricted || (signs.target == .plate && obstacleDetour == nil) || ((signs.signboard || signs.isFloorMap) && pendingTurn?.isReturnFromDrift == true) {
                pendingTurn = nil
            }
        }
        if let floor = signs.currentLevel ?? signs.overviewLevel,
           let transferCue = updateFloorAndCheckTransfer(floor, authoritative: true, sourceLabel: "楼层标牌 \(floor)", at: nowPose) {
            markClueFound(at: nowPose)
            return transferCue
        }
        // When seeking cross-floor transfer (elevator/stairs), immediately follow OCR elevator/stairs directional signs!
        if case .seekingTransfer(_, let toFloor, _) = crossFloorPhase,
           let via = signs.transfer {
            markClueFound(at: nowPose)
            if let arrow = signs.transferArrow {
                return applyDirectionalArrow(arrow, label: "「\(via)」（去\(SignParser.floorDisplayZh(toFloor))）", capturePose: pose, currentPose: nowPose, isIcon: false)
            }
            if !signs.signboard && !signs.isFloorMap && (via == "电梯" || via == "楼梯" || via == "扶梯") {
                return enterTransferArrival(via: via, at: nowPose)
            }
        } else if (signs.signboard || signs.isFloorMap) && pendingTurn == nil && !isClueFirstSweep && isSeekingRoomNumber {
            // NEVER silently murder a `.clueFirst` 360° sweep, NEVER wipe departure scan for unread facility boards!
            if !alreadyProcessedBoardOrSign(at: nowPose, ocrLines: ocrLines) {
                markClueFound(at: nowPose)
                lastDecodedSignAt = nowPose.time
                activeSweep = nil
            }
        }

        // If the user was sweeping and already panned >24° past a readable target plate or NEW floor directory/map,
        // stop the sweep and guide them straight back to it (NEVER re-trigger on an already-checked/irrelevant board!).
        if wasSweeping, let cur = currentPose, cur.normal, pose.id.sameWorld(cur.id) {
            let delta = turnAngle(pose.heading - cur.heading)
            let isFreshBoard = (signs.signboard || signs.isFloorMap) && !alreadyProcessedBoardOrSign(at: pose, ocrLines: ocrLines)
            if abs(delta) > 24 && (signs.target == .plate || isFreshBoard) {
                let dir: TurnDirection = abs(delta) >= 145 ? .around : (delta < 0 ? .left : .right)
                let targetDeg = min(165, abs(delta))
                beginGuidedTurn(dir, from: cur, targetDegrees: targetDeg, stopDegrees: max(14, targetDeg - 13), label: "转回刚才扫到的标牌", isAimingAtSighting: true)
                let what = signs.target == .plate ? "「\(destinationText)」门牌" : (signs.isFloorMap ? "楼层概览图" : "楼层目录牌")
                let sideWord = dir == .around ? "身后" : (dir == .left ? "左侧" : "右侧")
                let turnWord = dir == .around ? "掉头向后转" : (dir == .left ? "向左转回" : "向右转回")
                return emit(OfflineCue(kind: .routeClue, text: "停！刚才在您\(sideWord)扫到\(what)，请原地慢慢\(turnWord)，到位我会叫停。", interrupt: true, haptic: "arrival"), at: cur.time, cooldown: 0)
            }
        }

        // 1. Printed restriction / temporary closed notice (e.g. Staff Only, 临时封闭, 施工绕行).
        // When seeking a public facility (`男洗手间`, `电梯`) OR already approaching the destination doorway,
        // an adjacent side-room door access policy (`SD373 Staff Common Room / 此房间仅限教职工使用 / 随手关门`)
        // without pathway-closure wording applies ONLY to entering that side room, NEVER blocking the corridor!
        if signs.restricted {
            let isSideRoomDoorAccessOnly = ((!isSeekingRoomNumber && signs.nearbyRoom != nil)
                || (targetDoorApproach != nil && signs.target != .plate))
                && !Self.hasCorridorClosureWording(in: ocrLines)
            if isSideRoomDoorAccessOnly {
                if inferredBuildingPrefix == nil, let nearby = signs.nearbyRoom,
                   let p = SignParser.roomParts(nearby)?.prefix, !p.isEmpty, SignParser.isPlausibleBuildingPrefix(p) {
                    inferredBuildingPrefix = p
                }
                log(nowPose.time, "sign.sideRoomRestrictedIgnored", "nearby=\(signs.nearbyRoom ?? "-") locked=\(targetDoorApproach != nil)")
                return nil
            }
            activeRestrictionHeading = (pose.heading, pose)
            _ = stepGate.invalidate(at: nowPose.time, reason: .restriction)
            log(nowPose.time, "sign.restricted", "nearby=\(signs.nearbyRoom ?? "-")")

            // Even if this doorway is restricted (e.g. BSG35 Staff Only), still update room trail!
            var extraTurnNote = ""
            if let nearby = signs.nearbyRoom {
                let verdict = roomTrail.record(nearby, at: pose, for: journey.searchTarget)
                switch verdict {
                case .overshot(_, let curr, _):
                    beginGuidedTurn(.around, from: nowPose, targetDegrees: 170, stopDegrees: 145, label: "已走过目标，掉头", setsCorridorGoalOnFinish: true, isAimingAtSighting: false, forceOverride: true)
                    extraTurnNote = "门牌是「\(curr)」，已经走过「\(destinationText)」了，请原地掉头向后转，到位我会叫停。"
                case .movingAway(_, let curr, _):
                    beginGuidedTurn(.around, from: nowPose, targetDegrees: 170, stopDegrees: 145, label: "房号远离目标，掉头", setsCorridorGoalOnFinish: true, isAimingAtSighting: false, forceOverride: true)
                    extraTurnNote = "门牌是「\(curr)」，号码正在远离「\(destinationText)」，请原地掉头向后转，到位我会叫停。"
                default:
                    startSweepIfNeeded(at: nowPose, lookingFor: "可走通道")
                    extraTurnNote = "附近门牌是「\(nearby)」，请原地顺时针慢慢环绕四周，扫到另一侧通道我会叫停。"
                }
            } else {
                startSweepIfNeeded(at: nowPose, lookingFor: "可走通道")
                extraTurnNote = "不能从这里通行，请原地顺时针慢慢转身，扫到可走路线我会叫停。"
            }
            journey.observe(signs, entrance: entrance)
            honestStopped = false
            return emit(OfflineCue(kind: .restriction, text: "前方标牌有限制或封闭提示。\(extraTurnNote)", interrupt: true, haptic: "warning"), at: nowPose.time, cooldown: 3.5)
        }

        // 2. Target room entrance plaque verification (`.plate`) -> 4-stage last-meter doorway approach & entry guidance!
        if signs.target == .plate && !journey.requiresExit {
            honestStopped = false
            lastNearbyPlaqueSighting = nil
            station.resetSignApproach()
            log(nowPose.time, "sign.targetPlate", "proximity=\(String(describing: entrance)) box=\(signs.targetBox != nil)")
            let freshDoorHint: DoorVisibility = {
                if let s = latestScene, s.fact.doorRegion == .center, nowPose.time - s.pose.time <= 4.0,
                   abs(turnAngle(s.pose.heading - nowPose.heading)) <= 32 {
                    return s.fact.doorStatus
                }
                return .none
            }()
            return beginOrUpdateTargetDoorApproach(
                box: signs.targetBox,
                entrance: entrance,
                doorHint: freshDoorHint,
                capturePose: pose,
                nowPose: nowPose
            )
        }

        // 2A. Adjacent Opposite-Gender Restroom Deduction (e.g. seeing "Female" / "女洗手间" when seeking "男洗手间"!).
        if signs.target == nil, case .facility(let wanted) = journey.searchTarget,
           wanted == .mensRestroom || wanted == .womensRestroom {
            let opposite: Facility = wanted == .mensRestroom ? .womensRestroom : .mensRestroom
            let oppMatched = signs.oppositeFacility == opposite || SignParser.analyze(ocrLines, for: .facility(opposite)).kind == .facility
            if oppMatched {
                let recentlyAlertedHere: Bool = {
                    guard let prev = lastWrongGenderAlert else { return false }
                    return nowPose.time - prev.time < 12.0
                        && prev.pose.id.sameWorld(nowPose.id)
                        && prev.pose.position.groundDistance(nowPose.position) < 3.0
                        && abs(turnAngle(prev.pose.heading - nowPose.heading)) < 45.0
                }()
                if recentlyAlertedHere {
                    return nil
                }
                lastWrongGenderAlert = (nowPose, nowPose.time)
                _ = stepGate.invalidate(at: nowPose.time, reason: .targetChanged)
                markClueFound(at: nowPose)
                station.noteReadableClue()
                if activeSweep == nil {
                    startSweepIfNeeded(at: nowPose, lookingFor: wanted.rawValue, mode: .targetEntranceOnly)
                }
                log(nowPose.time, "sign.wrongGenderRestroom", "wanted=\(wanted.rawValue) saw=\(opposite.rawValue)")
                return emit(OfflineCue(kind: .routeClue, text: "这边是「\(opposite.rawValue)」，「\(wanted.rawValue)」通常在紧邻一侧，请停步慢转找门口。", interrupt: true, haptic: "warning"), at: nowPose.time, cooldown: 4.5)
            }
        }

        // 3. Directional range or floor-directory listing (`.listed`).
        if case .listed(let site) = signs.target {
            journey.observe(signs, entrance: entrance)
            honestStopped = false
            lastNearbyPlaqueSighting = nil
            station.resetSignApproach()
            let rangeText = signs.rangeEvidence ?? destinationText
            let rangeLabel = "「\(rangeText)」"
            let includesPhrase = SignParser.roomCodeMatchesFlexible(rangeText, target: destinationText) || rangeText.uppercased() == destinationText.uppercased() ? "" : "，包含「\(destinationText)」"
            let boardFloor = site.level ?? signs.overviewLevel ?? signs.currentLevel
            if let siteLevel = site.level {
                targetFloorHint = SignParser.canonicalFloor(siteLevel) ?? siteLevel.uppercased()
                if let cur = confirmedFloor,
                   let transferCue = updateFloorAndCheckTransfer(cur, authoritative: confirmedFloorAuthoritative, sourceLabel: "目录标注目标在\(SignParser.floorDisplayZh(siteLevel))", at: nowPose) {
                    return transferCue
                }
            }
            if let boardFloor { confirmedFloor = boardFloor }
            let isBoard = signs.signboard || signs.isFloorMap
            if isBoard { confirmedTargetOnCurrentFloor = true }

            // Resolve arrow: direct printed/badge arrow -> remembered arrow on this same board -> deductive elimination of left+right ranges!
            var effectiveArrow = site.arrow
            if effectiveArrow == nil && isBoard {
                if let rem = rememberedDirectoryClue,
                   nowPose.time - rem.time <= 35.0,
                   nowPose.position.groundDistance(rem.position) <= 2.4 {
                    effectiveArrow = rem.arrow
                } else {
                    let nonTargetArrows = Set(signs.roomRanges.filter { !$0.containsTarget }.compactMap(\.arrow))
                    let leftExcluded = nonTargetArrows.contains(.left) || nonTargetArrows.contains(.upperLeft) || nonTargetArrows.contains(.lowerLeft)
                    let rightExcluded = nonTargetArrows.contains(.right) || nonTargetArrows.contains(.upperRight) || nonTargetArrows.contains(.lowerRight)
                    if leftExcluded && rightExcluded {
                        effectiveArrow = .ahead
                    }
                }
            }
            if isBoard, let dirArrow = effectiveArrow {
                rememberedDirectoryClue = (dirArrow, rangeText, pose.heading, nowPose.position, nowPose.time)
            }

            log(nowPose.time, "sign.listed", "range=\(rangeLabel) arrow=\(effectiveArrow?.rawValue ?? "none") board=\(signs.signboard) floor=\(boardFloor ?? "-")")

            // Station & heading deduplication across BOTH arrowed and arrowless directory readings so standing
            // in front of a board NEVER repeats the same instruction every 3.5s!
            announcedListedRanges.removeAll { nowPose.time - $0.time > 30.0 }
            let alreadyAnnouncedHere = announcedListedRanges.contains { item in
                item.range == rangeText
                    && abs(turnAngle(item.heading - nowPose.heading)) <= 35.0
                    && nowPose.position.groundDistance(item.position) <= 2.2
            }
            if isBoard && alreadyAnnouncedHere && (effectiveArrow == nil || pendingTurn != nil || activeGoal != nil || stepGate.activePermit != nil || activeSweep != nil) {
                return nil
            }

            let positionedOCR = ocrLines.filter { $0.confidence >= 0.35 && !$0.bounds.isEmpty && !SignParser.isNoiseOrPosterLine($0.text) }
            let boardCenterX: Double = {
                if let tb = signs.targetBox, tb.valid { return tb.center.0 }
                guard !positionedOCR.isEmpty else { return 0.50 }
                return positionedOCR.map { Double($0.bounds.midX) }.reduce(0, +) / Double(positionedOCR.count)
            }()
            let clearCorridorAheadNow: Bool = {
                guard !hasActiveFrontHazard(at: nowPose),
                      let s = latestScene,
                      nowPose.time - s.pose.time <= 4.5,
                      abs(turnAngle(s.pose.heading - nowPose.heading)) <= 24.0,
                      s.fact.confirmsClearCenterAhead else { return false }
                if isBoard && s.fact.signIcon == .directoryOrMap && (0.36...0.64).contains(boardCenterX) {
                    return false
                }
                return true
            }()
            let facingWallNow: Bool = hasActiveFrontHazard(at: nowPose) || (latestScene.map {
                nowPose.time - $0.pose.time <= 4.5
                    && abs(turnAngle($0.pose.heading - nowPose.heading)) <= 26.0
                    && !$0.fact.confirmsClearCenterAhead
            } ?? false)

            if let arrow = effectiveArrow {
                if isBoard {
                    announcedListedRanges.append((rangeText, nowPose.heading, nowPose.position, nowPose.time))
                    checkedIrrelevantSigns.append((nowPose.heading, nowPose.position, nowPose.time))
                }
                switch arrow {
                case .left, .upperLeft, .lowerLeft:
                    let desiredH = turnAngle(pose.heading - 80)
                    let needed = turnAngle(desiredH - nowPose.heading)
                    if abs(needed) <= 22 && clearCorridorAheadNow {
                        pendingTurn = nil
                        activeGoal = ActiveGoal(heading: nowPose.heading, kind: .corridorDirection, label: "路牌向左已对准", setAt: nowPose)
                        return emit(OfflineCue(kind: .routeClue, text: "已对准左侧走廊，\(rangeLabel)在前方，请直走。", interrupt: true, haptic: "guidance"), at: nowPose.time, cooldown: 3.5)
                    }
                    let dir: TurnDirection = needed < 0 ? .left : .right
                    let targetDeg = min(84, max(25, abs(needed)))
                    let started = beginGuidedTurn(dir, from: nowPose, targetDegrees: targetDeg, stopDegrees: max(18, targetDeg - 18), label: "路牌向左", setsCorridorGoalOnFinish: true, isAimingAtSighting: true)
                    guard started else { return nil }
                    return emit(OfflineCue(kind: .routeClue, text: "请向左转，\(rangeLabel)\(includesPhrase)在左侧，到位叫停。", interrupt: true, haptic: "guidance"), at: nowPose.time, cooldown: 3.5)
                case .right, .upperRight, .lowerRight:
                    let desiredH = turnAngle(pose.heading + 80)
                    let needed = turnAngle(desiredH - nowPose.heading)
                    if abs(needed) <= 22 && clearCorridorAheadNow {
                        pendingTurn = nil
                        activeGoal = ActiveGoal(heading: nowPose.heading, kind: .corridorDirection, label: "路牌向右已对准", setAt: nowPose)
                        return emit(OfflineCue(kind: .routeClue, text: "已对准右侧走廊，\(rangeLabel)在前方，请直走。", interrupt: true, haptic: "guidance"), at: nowPose.time, cooldown: 3.5)
                    }
                    let dir: TurnDirection = needed < 0 ? .left : .right
                    let targetDeg = min(84, max(25, abs(needed)))
                    let started = beginGuidedTurn(dir, from: nowPose, targetDegrees: targetDeg, stopDegrees: max(18, targetDeg - 18), label: "路牌向右", setsCorridorGoalOnFinish: true, isAimingAtSighting: true)
                    guard started else { return nil }
                    return emit(OfflineCue(kind: .routeClue, text: "请向右转，\(rangeLabel)\(includesPhrase)在右侧，到位叫停。", interrupt: true, haptic: "guidance"), at: nowPose.time, cooldown: 3.5)
                case .ahead:
                    // Wall-mounted directory or wall sign: NEVER command "请直走" into a solid pillar/wall!
                    if isBoard {
                        if clearCorridorAheadNow {
                            pendingTurn = nil
                            let pillarBypassShift: Double = boardCenterX < 0.44 ? 10 : (boardCenterX > 0.56 ? -10 : 0)
                            let goalH = turnAngle(nowPose.heading + pillarBypassShift)
                            let goal = ActiveGoal(heading: goalH, kind: .corridorDirection, label: "目录指引向前", setAt: nowPose)
                            activeGoal = goal
                            if let s = latestScene,
                               let stepCue = evaluateStepOrTurn(at: nowPose, goal: goal, scene: s.fact, scenePose: s.pose, reasonPrefix: "目录确认「\(destinationText)」向前，") {
                                return stepCue
                            }
                            return emit(OfflineCue(kind: .routeClue, text: "目录确认「\(destinationText)」向前，请沿前方走廊直走。", interrupt: true, haptic: "guidance"), at: nowPose.time, cooldown: 3.5)
                        }
                        // Facing the solid directory wall/pillar -> turn onto the forward bypass corridor beside the pillar!
                        if let corrH = bestRememberedOpenCorridor(near: pose.heading, maxAbsDelta: 85.0, at: nowPose) {
                            let delta = turnAngle(corrH - nowPose.heading)
                            let dir: TurnDirection = delta < 0 ? .left : .right
                            let targetDeg = min(84, max(22, abs(delta)))
                            let started = beginGuidedTurn(dir, from: nowPose, targetDegrees: targetDeg, stopDegrees: max(15, targetDeg - 12), label: "绕过目录墙进走廊", setsCorridorGoalOnFinish: true, isAimingAtSighting: true, forceOverride: true)
                            guard started else { return nil }
                            let dirWord = dir == .left ? "左" : "右"
                            return emit(OfflineCue(kind: .routeClue, text: "目录指示「\(destinationText)」向前，墙前请向\(dirWord)转进走廊，到位叫停。", interrupt: true, haptic: "guidance"), at: nowPose.time, cooldown: 3.5)
                        }
                        let preferLeft = (latestScene?.fact.passableAisle == .left) || (boardCenterX > 0.58 && !isExcludedCorridorHeading(turnAngle(pose.heading - 45), at: nowPose))
                        let bypassDir: TurnDirection = preferLeft ? .left : .right
                        let started = beginGuidedTurn(bypassDir, from: nowPose, targetDegrees: 48, stopDegrees: 32, label: "绕过目录墙进走廊", setsCorridorGoalOnFinish: true, isAimingAtSighting: true, forceOverride: true)
                        guard started else { return nil }
                        let dirWord = bypassDir == .left ? "左" : "右"
                        return emit(OfflineCue(kind: .routeClue, text: "目录指示「\(destinationText)」向前，墙前请向\(dirWord)转进走廊，到位叫停。", interrupt: true, haptic: "guidance"), at: nowPose.time, cooldown: 3.5)
                    }
                    if facingWallNow, let corrH = bestRememberedOpenCorridor(near: pose.heading, maxAbsDelta: 85.0, at: nowPose) {
                        let delta = turnAngle(corrH - nowPose.heading)
                        let dir: TurnDirection = delta < 0 ? .left : .right
                        let targetDeg = min(84, max(22, abs(delta)))
                        let started = beginGuidedTurn(dir, from: nowPose, targetDegrees: targetDeg, stopDegrees: max(15, targetDeg - 12), label: "绕过墙面进走廊", setsCorridorGoalOnFinish: true, isAimingAtSighting: true, forceOverride: true)
                        guard started else { return nil }
                        let dirWord = dir == .left ? "左" : "右"
                        return emit(OfflineCue(kind: .routeClue, text: "路牌指示「\(destinationText)」向前，墙前请向\(dirWord)转进走廊，到位叫停。", interrupt: true, haptic: "guidance"), at: nowPose.time, cooldown: 3.5)
                    }
                    pendingTurn = nil
                    activeGoal = ActiveGoal(heading: nowPose.heading, kind: .corridorDirection, label: "路牌向前", setAt: nowPose)
                    return emit(OfflineCue(kind: .routeClue, text: "请直走，\(rangeLabel)\(includesPhrase)在正前方。", interrupt: true, haptic: "guidance"), at: nowPose.time, cooldown: 3.5)
                case .down:
                    pendingTurn = nil
                    startSweepIfNeeded(at: nowPose, lookingFor: destinationText, mode: .targetEntranceOnly)
                    // On same-floor wall signs (e.g. GF / ↓ BSG01-BSG34), ↓ never means "walk downstairs".
                    return emit(OfflineCue(kind: .routeClue, text: "请原地慢转找门口，\(rangeLabel)\(includesPhrase)就在本侧附近，不是下楼。", interrupt: true, haptic: "guidance"), at: nowPose.time, cooldown: 4.5)
                }
            }
            if isBoard {
                if alreadyAnnouncedHere { return nil }
                announcedListedRanges.append((rangeText, nowPose.heading, nowPose.position, nowPose.time))
                checkedIrrelevantSigns.append((nowPose.heading, nowPose.position, nowPose.time))
                let floorPhrase = boardFloor.map { "在「\($0)」层" } ?? "在本层"
                let rangeSuffix = (SignParser.roomCodeMatchesFlexible(rangeText, target: destinationText) || rangeText.uppercased() == destinationText.uppercased()) ? "" : "\(rangeLabel)"
                if clearCorridorAheadNow {
                    activeGoal = ActiveGoal(heading: nowPose.heading, kind: .corridorDirection, label: "沿走廊寻找门牌", setAt: nowPose)
                    return emit(OfflineCue(kind: .routeClue, text: "楼层目录确认「\(destinationText)」\(floorPhrase)\(rangeSuffix)，请沿走廊直走。", haptic: "guidance"), at: nowPose.time, cooldown: 4.5)
                }
                if let corrH = bestRememberedOpenCorridor(near: pose.heading, maxAbsDelta: 110.0, at: nowPose) {
                    let delta = turnAngle(corrH - nowPose.heading)
                    let dir: TurnDirection = delta < 0 ? .left : .right
                    let targetDeg = min(95, max(24, abs(delta)))
                    _ = beginGuidedTurn(dir, from: nowPose, targetDegrees: targetDeg, stopDegrees: max(16, targetDeg - 13), label: "转回走廊找门牌", setsCorridorGoalOnFinish: true, isAimingAtSighting: true)
                    let dirWord = dir == .left ? "左" : "右"
                    return emit(OfflineCue(kind: .routeClue, text: "楼层目录确认「\(destinationText)」\(floorPhrase)\(rangeSuffix)，请向\(dirWord)转回走廊。", haptic: "guidance"), at: nowPose.time, cooldown: 4.5)
                }
                startSweepIfNeeded(at: nowPose, lookingFor: "可走走廊")
                return emit(OfflineCue(kind: .routeClue, text: "楼层目录确认「\(destinationText)」\(floorPhrase)\(rangeSuffix)，请慢转找走廊。", haptic: "guidance"), at: nowPose.time, cooldown: 4.5)
            }
            return emit(OfflineCue(kind: .routeClue, text: "读到\(rangeLabel)\(includesPhrase)，稳住一秒识别方向。", haptic: "guidance"), at: nowPose.time, cooldown: 3.5)
        }

        // 3A. Text mention of target on an incomplete/distant/side-wall plaque -> align if off-center & guide steady approach!
        // NEVER let a multi-room directory board or side-glance during an active guided turn hijack `activeGoal(.targetPlaque)`!
        if signs.target == .mention {
            if targetDoorApproach != nil || pendingTurn != nil || signs.signboard || signs.isFloorMap {
                return nil
            }
            if case .room = journey.searchTarget, Self.looksLikeMultiItemDirectionalSign(ocrLines, for: journey.searchTarget) {
                return nil
            }
            if activeGoal?.kind == .targetPlaque && stepGate.activePermit != nil {
                return nil
            }
            guard nowPose.time - lastMentionAt >= 8.5 else { return nil }
            lastMentionAt = nowPose.time
            lastNearbyPlaqueSighting = nil
            _ = stepGate.invalidate(at: nowPose.time, reason: .targetChanged)
            journey.observe(signs, entrance: entrance)
            markClueFound(at: nowPose)
            if let box = signs.targetBox {
                let signHeading = pose.ray(box.center.0, box.center.1).heading
                let bearing = turnAngle(signHeading - nowPose.heading)
                if abs(bearing) > 13.5 {
                    let isLeft = bearing < 0
                    let deg = min(130, max(20, abs(bearing)))
                    beginGuidedTurn(isLeft ? .left : .right, from: nowPose, targetDegrees: deg, stopDegrees: max(12, deg - 9),
                                    label: "对准\(destinationText)门牌", isAimingAtSighting: true)
                    let sideWord = isLeft ? "左前方" : "右前方"
                    let turnWord = isLeft ? "向左" : "向右"
                    return emit(OfflineCue(kind: .turn, text: "停！\(sideWord)有「\(destinationText)」，请\(turnWord)正对门牌，到位叫停。", interrupt: true, haptic: "guidance"), at: nowPose.time, cooldown: 4.5)
                }
                activeGoal = ActiveGoal(heading: signHeading, kind: .targetPlaque, label: "靠近确认门牌", setAt: nowPose)
            } else {
                activeGoal = ActiveGoal(heading: nowPose.heading, kind: .targetPlaque, label: "靠近确认门牌", setAt: nowPose)
            }
            return emit(OfflineCue(kind: .routeClue, text: "前方读到「\(destinationText)」，站稳复核。", interrupt: true, haptic: "guidance"), at: nowPose.time, cooldown: 5.5)
        }

        // 3B. Non-target directional room range on the same floor -> infer opposite side by numbering order!
        if signs.target == nil, case .room(let targetCode) = journey.searchTarget,
           let targetParts = SignParser.roomParts(targetCode),
           let otherRange = signs.roomRanges.first(where: { !$0.containsTarget && $0.arrow != nil }),
           let firstParts = SignParser.roomParts(otherRange.first),
           let lastParts = SignParser.roomParts(otherRange.last),
           SignParser.compatibleRoomPrefix(firstParts.prefix, targetParts.prefix),
           let arrow = otherRange.arrow {
            honestStopped = false
            station.resetSignApproach()
            let smaller = targetParts.number < firstParts.number
            let larger = targetParts.number > lastParts.number
            if smaller || larger {
                let cmp = smaller ? "更小" : "更大"
                let dirWord: String
                let oppositeHeading: Double?
                var turnStarted = true
                switch arrow {
                case .left, .upperLeft, .lowerLeft:
                    dirWord = "向左"
                    turnStarted = beginGuidedTurn(.right, from: nowPose, targetDegrees: 80, stopDegrees: 62, label: "按区间反推向右", setsCorridorGoalOnFinish: true, isAimingAtSighting: true)
                    oppositeHeading = turnAngle(nowPose.heading + 80)
                case .right, .upperRight, .lowerRight:
                    dirWord = "向右"
                    turnStarted = beginGuidedTurn(.left, from: nowPose, targetDegrees: 80, stopDegrees: 62, label: "按区间反推向左", setsCorridorGoalOnFinish: true, isAimingAtSighting: true)
                    oppositeHeading = turnAngle(nowPose.heading - 80)
                case .ahead:
                    dirWord = "向前"
                    turnStarted = beginGuidedTurn(.around, from: nowPose, targetDegrees: 165, stopDegrees: 140, label: "按区间反推掉头", setsCorridorGoalOnFinish: true, isAimingAtSighting: false, forceOverride: true)
                    oppositeHeading = turnAngle(nowPose.heading + 180)
                case .down:
                    dirWord = "指向本侧或后方"
                    oppositeHeading = nowPose.heading
                }
                guard turnStarted else { return nil }
                if let oppositeHeading, pendingTurn == nil {
                    activeGoal = ActiveGoal(heading: oppositeHeading, kind: .corridorDirection, label: "按区间反推方向", setAt: nowPose)
                }
                log(nowPose.time, "sign.otherRange", "\(otherRange.text) arrow=\(arrow.rawValue) target=\(targetCode)")
                let actionHint = pendingTurn == nil ? "请继续向前走寻找下一块路牌。" : "请原地向反方向慢慢转，到位我会叫停。"
                return emit(OfflineCue(kind: .routeClue, text: "路牌写着「\(otherRange.text)」\(dirWord)，「\(destinationText)」号码\(cmp)不在这边。\(actionHint)", haptic: "guidance"), at: nowPose.time, cooldown: 4.5)
            }
        }

        // 3C. Cross-block directional sign matching (e.g. "← Block D" when target is SD305!).
        if !isSeekingFloorTransfer, let blockLabel = signs.blockHintLabel, let blockArrow = signs.blockHintArrow {
            log(nowPose.time, "sign.blockHint", "label=\(blockLabel) arrow=\(blockArrow.rawValue)")
            return applyDirectionalArrow(blockArrow, label: "「\(blockLabel)」", capturePose: pose, currentPose: nowPose, isIcon: false)
        }

        // 3D. Large 3D architectural building-zone wall letter (`A` / `B` / `C` / `D` at zone portals).
        if !isSeekingFloorTransfer, signs.target == nil, let wLetter = signs.wallBlockLetter,
           case .room(let wanted) = journey.searchTarget,
           let targetLetter = SignParser.blockLetter(forRoom: wanted),
           !announcedWallBlockLetters.contains(wLetter) {
            announcedWallBlockLetters.insert(wLetter)
            markClueFound(at: nowPose)
            log(nowPose.time, "sign.wallBlockLetter", "saw=\(wLetter) wanted=\(targetLetter)")
            if wLetter == targetLetter {
                return emit(OfflineCue(kind: .routeClue, text: "已看到「\(wLetter) 区」入口墙面标志，目标「\(destinationText)」就在本区，请继续沿走廊寻找门牌！", haptic: "guidance"), at: nowPose.time, cooldown: 5.0)
            } else {
                return emit(OfflineCue(kind: .routeClue, text: "眼前是「\(wLetter) 区」墙面标志，目标「\(destinationText)」在 \(targetLetter) 区，请继续沿连廊留意通往 \(targetLetter) 区的方向路牌。", haptic: "guidance"), at: nowPose.time, cooldown: 5.0)
            }
        }

        // 4. Nearby room plaque -> ONLY act when seeking a room number!
        // When seeking a facility (`男洗手间`/`电梯`), unrelated classroom plaques (`SA236`/`SA169`) MUST NOT
        // clear `needsInitialClueSweep`, skip departure 360° scan, or reset `honestStop`!
        if let nearby = signs.nearbyRoom {
            if isSeekingRoomNumber {
                journey.observe(signs, entrance: entrance)
                if let roomCue = handleNearbyRoomClue(nearby, at: pose, nowPose: nowPose) {
                    return roomCue
                }
            } else if inferredBuildingPrefix == nil,
                      let p = SignParser.roomParts(nearby)?.prefix,
                      !p.isEmpty, SignParser.isPlausibleBuildingPrefix(p) {
                inferredBuildingPrefix = p
            }
        }

        // 5. Floor overview / directory / wall directional board without target decoded yet!
        // NEVER let an academic/research/event poster (`PROTAC molecule` etc. in `125606` t=95.3s) trigger `sign.boardFocus`
        // or abort an active 360° clue sweep!
        let isPosterFrame = SignParser.isPredominantlyPosterFrame(ocrLines, for: journey.searchTarget)
        let isWallBoardForFacility = !isSeekingRoomNumber && !signs.isFloorMap
            && (signs.signboard || !signs.roomRanges.isEmpty)
        if !isPosterFrame && (signs.signboard || signs.isFloorMap || isWallBoardForFacility) {
            journey.observe(signs, entrance: entrance)
            lastNearbyPlaqueSighting = nil
            let needsVisualIconRead = !isSeekingRoomNumber || isSeekingFloorTransfer
            let hasBlurryRows = ocrLines.filter { $0.confidence >= 0.30 && $0.confidence < 0.65 && $0.text.count >= 3 }.count >= 2

            // Facility/transfer wall directional boards (e.g. red board `[🚹🚺][🛗][🪜] →` above `Staff Offices / SA238-SA248`):
            // OCR CANNOT see pure pictograms! NEVER mark it irrelevant before VLM `readTargetSign` actually inspects its header!
            // Guide the user cleanly to square up to the board if off-center, or hold steady while VLM decodes the icon + arrow!
            if !signs.isFloorMap && (needsVisualIconRead || hasBlurryRows) {
                if alreadyProcessedBoardOrSign(at: nowPose, ocrLines: ocrLines) {
                    return nil
                }
                // NEVER re-focus or interrupt an active turn right after we ALREADY decoded a signboard at this junction!
                // (Fixes `174528` t=209.7s -> 210.1s & t=215.8s -> 216.2s where `sign.boardFocus` overwrote the decoded left turn 0.4s later!)
                if hasRecentSignDirection(near: nowPose) || nowPose.time - lastDecodedSignAt < 8.0 {
                    return nil
                }
                // Never interrupt a guided corridor-exploration turn (`explore.nextBranch` / `转回畅通走廊`) for a wall board
                // already sitting at the extreme edge (`cx <= 0.16` or `cx >= 0.84`) as the user turns away from it!
                let boardOCR = ocrLines.filter { $0.confidence >= 0.28 && !$0.bounds.isEmpty && !SignParser.isNoiseOrPosterLine($0.text) }
                let boardCenterX: Double = boardOCR.isEmpty
                    ? 0.50
                    : (boardOCR.map { Double($0.bounds.midX) }.reduce(0, +) / Double(boardOCR.count))
                if pendingTurn != nil && (boardCenterX <= 0.18 || boardCenterX >= 0.82) {
                    return nil
                }
                if isAwaitingBoardReadout(at: nowPose) || pendingTurn?.label.contains("路牌") == true {
                    needsTargetSignCheck = true
                    return nil
                }
                // For room targets in a `.clueFirst` 360° sweep, keep sweeping cleanly.
                if activeSweep?.mode == .clueFirst && !needsVisualIconRead {
                    return nil
                }
                _ = stepGate.invalidate(at: nowPose.time, reason: .targetChanged)
                activeSweep = nil
                activeGoal = nil
                pendingTurn = nil
                honestStopped = false
                pendingBoardReadout = (nowPose.heading, nowPose.position, nowPose.time + 7.0)
                needsTargetSignCheck = true
                needsFreshScene = true
                log(nowPose.time, "sign.boardFocus", "cx=\(String(format: "%.2f", boardCenterX)) facility=\(needsVisualIconRead) blurry=\(hasBlurryRows)")
                if boardCenterX > 0.62 {
                    beginGuidedTurn(.right, from: nowPose, targetDegrees: 24, stopDegrees: 14, label: "对准右侧路牌", isAimingAtSighting: true, forceOverride: true)
                    return emit(OfflineCue(kind: .turn, text: "右侧有路牌，向右对准读牌，到位叫停。", interrupt: true, haptic: "arrival"), at: nowPose.time, cooldown: 3.5)
                }
                if boardCenterX < 0.38 {
                    beginGuidedTurn(.left, from: nowPose, targetDegrees: 24, stopDegrees: 14, label: "对准左侧路牌", isAimingAtSighting: true, forceOverride: true)
                    return emit(OfflineCue(kind: .turn, text: "左侧有路牌，向左对准读牌，到位叫停。", interrupt: true, haptic: "arrival"), at: nowPose.time, cooldown: 3.5)
                }
                let holdText = needsVisualIconRead ? "停！正前方有路牌，稳住读图标。" : "前方目录较远，站稳准备靠近读。"
                return emit(OfflineCue(kind: .inspect, text: holdText, interrupt: true, haptic: "arrival"), at: nowPose.time, cooldown: 3.5)
            }

            honestStopped = false
            // During an active `.clueFirst` 360° scan, never interrupt the sweep for a targetless room board!
            if activeSweep?.mode == .clueFirst {
                return nil
            }
            announcedIrrelevantDirectories.removeAll { nowPose.time - $0.time > 120.0 }
            checkedIrrelevantBoardFingerprints.removeAll { nowPose.time - $0.time > 180.0 }
            if alreadyProcessedBoardOrSign(at: nowPose, ocrLines: ocrLines) {
                return nil
            }
            announcedIrrelevantDirectories.append((nowPose.heading, nowPose.position, nowPose.time))
            checkedIrrelevantSigns.append((nowPose.heading, nowPose.position, nowPose.time))
            if let fp = Self.boardContentFingerprint(from: ocrLines) {
                checkedIrrelevantBoardFingerprints.append((fp, nowPose.position, nowPose.time))
            }
            let floorNote = (signs.overviewLevel ?? signs.currentLevel).map { "（\($0)）" } ?? ""
            log(nowPose.time, "sign.overview", "map=\(signs.isFloorMap) board=\(signs.signboard) floor=\(signs.overviewLevel ?? "-") blurry=\(hasBlurryRows)")
            if signs.isFloorMap {
                return emit(OfflineCue(kind: .routeClue, text: "前方平面图\(floorNote)字太小，请继续走找路牌。", haptic: "guidance"), at: nowPose.time, cooldown: 4.5)
            }
            return emit(OfflineCue(kind: .routeClue, text: "此目录\(floorNote)无「\(destinationText)」，请继续沿走廊走。", haptic: "guidance"), at: nowPose.time, cooldown: 4.5)
        }

        // 6. Standalone floor/zone header on an overhead or corridor sign (e.g. "GF", "LEVEL G", "LEVEL 2").
        // Never interrupt an active turn/sweep, never speak useless filler for facilities, and never loop on the same sign!
        if let floor = signs.currentLevel ?? signs.overviewLevel {
            guard pendingTurn == nil, activeSweep == nil else { return nil }
            announcedFloors.removeAll { nowPose.time - $0.time > 45 }
            let alreadyAnnouncedHere = announcedFloors.contains { item in
                item.floor == floor
                    && abs(turnAngle(item.heading - nowPose.heading)) <= 40
                    && nowPose.position.groundDistance(item.position) <= 2.5
            }
            guard !alreadyAnnouncedHere, !alreadyProcessedBoardOrSign(at: nowPose) else { return nil }
            announcedFloors.append((floor, nowPose.heading, nowPose.position, nowPose.time))
            markClueFound(at: nowPose)
            lastDecodedSignAt = nowPose.time
            log(nowPose.time, "sign.floorHeader", "floor=\(floor)")
            if case .facility = journey.searchTarget {
                return emit(OfflineCue(kind: .status, text: "当前「\(floor)」。", haptic: nil), at: nowPose.time, cooldown: 5.0)
            }
            return emit(OfflineCue(kind: .inspect, text: "当前「\(floor)」，靠近读标牌。", haptic: "guidance"), at: nowPose.time, cooldown: 5.0)
        }

        // 7. Partial / low-confidence OCR fragments — ONLY for genuine blurry target room plaques
        // or floor directories (NEVER spam directional hints on boards that TargetSignReadout handles,
        // and NEVER spasm while already approaching/verifying `.targetPlaque`!).
        guard pendingTurn == nil, activeSweep == nil, stepGate.activePermit == nil,
              activeGoal?.kind != .targetPlaque, nowPose.time - lastMentionAt >= 10.0 else { return nil }
        if let hint = Self.detectBlurrySignHint(in: ocrLines, for: journey.searchTarget) {
            let region = hint.region
            let kindLabel: String = switch hint.kind {
            case .roomPlaque: "疑似房间门牌"
            case .directoryOrOverview: "疑似楼层目录或概览牌"
            }
            log(nowPose.time, "sign.blurryHint", "kind=\(hint.kind) region=\(region.rawValue)")
            if region == .left || region == .right {
                let isLeft = region == .left
                beginGuidedTurn(isLeft ? .left : .right, from: nowPose, targetDegrees: 24, stopDegrees: 14, label: "微调读\(kindLabel)", isAimingAtSighting: true)
                return emit(OfflineCue(kind: .turn, text: "\(region.labelZh)扫到\(kindLabel)但还不够清楚，请原地慢慢向\(isLeft ? "左" : "右")微调一点，到位我会叫停。", haptic: "guidance"), at: nowPose.time, cooldown: 8.5)
            }
            return emit(OfflineCue(kind: .inspect, text: "正前方扫到\(kindLabel)但还不够清楚，请站稳举好手机，确认脚前安全后我带您靠近半步再读。"), at: nowPose.time, cooldown: 8.5)
        }

        return nil
    }

    private struct BlurrySignHint {
        enum Kind { case roomPlaque, directoryOrOverview }
        let kind: Kind
        let region: SceneRegion
    }

    private static func detectBlurrySignHint(in ocrLines: [SignLine], for target: Destination) -> BlurrySignHint? {
        // Facility targets (restroom/elevator/exit) rely on high-res TargetSignReadout for pictograms & boards.
        guard case .room(let code) = target else { return nil }
        let weak = ocrLines.filter { line in
            let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return line.confidence >= 0.30 && line.confidence < 0.65 && trimmed.count >= 2
                && !SignParser.isNoiseOrPosterLine(trimmed)
        }
        guard !weak.isEmpty else { return nil }
        let positioned = weak.filter { !$0.bounds.isEmpty }
        let avgX = positioned.isEmpty ? 0.5 : (positioned.map(\.bounds.midX).reduce(0, +) / Double(positioned.count))
        let region: SceneRegion = avgX < 0.35 ? .left : (avgX > 0.65 ? .right : .center)

        func fold(_ s: String) -> String {
            s.uppercased()
                .replacingOccurrences(of: "5", with: "S")
                .replacingOccurrences(of: "8", with: "B")
                .replacingOccurrences(of: "0", with: "O")
        }

        let joined = weak.map(\.text).joined(separator: " ").uppercased()
        if joined.range(of: #"ORECTORY|DIRECT|FLOOR\s*PLAN|EVACUAT|LEVEL\s*G|目录|概览|平面图"#, options: .regularExpression) != nil {
            return BlurrySignHint(kind: .directoryOrOverview, region: region)
        }
        if let parts = SignParser.roomParts(code), !parts.prefix.isEmpty {
            let candidatePrefixes = parts.prefix.count == 1 ? [fold(parts.prefix), fold("S" + parts.prefix)] : [fold(parts.prefix)]
            let looksLikeRoom = weak.contains { line in
                let compact = line.text.uppercased().filter { $0.isLetter || $0.isNumber }
                guard compact.count >= parts.prefix.count + 2 && compact.count <= 12, compact.contains(where: \.isNumber) else { return false }
                let foldedCompact = fold(compact)
                return candidatePrefixes.contains { foldedCompact.hasPrefix($0) }
            }
            if looksLikeRoom {
                return BlurrySignHint(kind: .roomPlaque, region: region)
            }
        }
        return nil
    }

    /// Consume a focused high-resolution target-aware sign & pictogram readout (`OfflineTargetSignFact`).
    /// Resolves multi-icon boards (restroom + elevator + block arrows), pure pictogram door plaques,
    /// men/women/accessible restroom distinction, and irrelevant-sign rejection cleanly.
    mutating func ingestTargetSign(_ readout: OfflineTargetSignFact, ocrLines: [SignLine],
                                   at capturePose: FramePose, currentPose: FramePose) -> OfflineCue? {
        let maxSignDrift: Double = stepGate.activePermit?.pace == .continuousCorridor ? 2.6 : 1.4
        guard journey.stage != .arrived, !checkArrivalHold(at: currentPose),
              capturePose.normal, currentPose.normal,
              capturePose.id.sameWorld(currentPose.id),
              (0...13.5).contains(currentPose.time - capturePose.time),
              capturePose.position.groundDistance(currentPose.position) <= maxSignDrift else {
            return nil
        }

        // Clean stale irrelevant-sign memory & capture whether user explicitly stopped to read a wall board.
        checkedIrrelevantSigns.removeAll { currentPose.time - $0.time > 60.0 }
        announcedIrrelevantDirectories.removeAll { currentPose.time - $0.time > 120.0 }
        checkedIrrelevantBoardFingerprints.removeAll { currentPose.time - $0.time > 180.0 }
        let wasAwaitingBoardReadout = isAwaitingBoardReadout(at: capturePose) || isAwaitingBoardReadout(at: currentPose)
        if readout.status != .tooBlurry {
            pendingBoardReadout = nil
        }

        log(currentPose.time, "targetSign", "icon=\(readout.signIcon.rawValue) status=\(readout.status.rawValue) arrow=\(readout.targetArrow?.rawValue ?? (readout.arrowBothSides ? "LR" : "none")) pos=\(readout.region.rawValue)")

        // Cross-floor transfer mode: follow elevator & stairs icons/arrows directly!
        if case .seekingTransfer(_, let toFloor, _) = crossFloorPhase {
            let isTransferIcon = readout.signIcon == .elevator || readout.signIcon == .stairs
            let viaLabel = readout.signIcon == .stairs ? "楼梯" : "电梯"
            switch readout.status {
            case .directionalClue:
                if let arrow = readout.targetArrow {
                    return applyDirectionalArrow(arrow, label: "「\(viaLabel)」（去\(SignParser.floorDisplayZh(toFloor))）", capturePose: capturePose, currentPose: currentPose, isIcon: true, isOverheadSign: readout.isOverheadSign, signBox: readout.signBox)
                }
                return nil
            case .entranceHere where isTransferIcon:
                if let latest = latestScene, latest.fact.confirmsEmptyStraightCorridor,
                   latest.fact.signIcon == .none, latest.fact.doorStatus == .none {
                    return nil
                }
                return enterTransferArrival(via: viaLabel, at: currentPose)
            default:
                return nil
            }
        }

        // Safety gate & deductive clue engine for room numbers:
        if case .room(let code) = journey.searchTarget {
            if inferredBuildingPrefix == nil, let inferred = SignParser.inferBuildingPrefix(from: ocrLines) {
                inferredBuildingPrefix = inferred
                log(currentPose.time, "reason.prefix", "inferred=\(inferred) target=\(effectiveTargetRoomCode ?? destinationText)")
            }
            let effectiveCode = effectiveTargetRoomCode ?? code
            if Self.ocrCorroboratesRoom(effectiveCode, in: ocrLines) || Self.ocrCorroboratesRoom(code, in: ocrLines) {
                markClueFound(at: currentPose)
                if (readout.status == .directionalClue || readout.status == .directoryNoArrow), let arrow = readout.targetArrow {
                    let isWallBoard = !readout.isOverheadSign && (readout.signIcon == .directoryOrMap || Self.looksLikeMultiItemDirectionalSign(ocrLines, for: journey.searchTarget))
                    if isWallBoard && arrow == .ahead {
                        let clearAhead = !hasActiveFrontHazard(at: currentPose) && (latestScene.map {
                            currentPose.time - $0.pose.time <= 4.5
                                && abs(turnAngle($0.pose.heading - currentPose.heading)) <= 24.0
                                && $0.fact.confirmsClearCenterAhead
                                && $0.fact.signIcon != .directoryOrMap
                        } ?? false)
                        if !clearAhead {
                            if let corrH = bestRememberedOpenCorridor(near: capturePose.heading, maxAbsDelta: 85.0, at: currentPose) {
                                let delta = turnAngle(corrH - currentPose.heading)
                                let dir: TurnDirection = delta < 0 ? .left : .right
                                let targetDeg = min(84, max(22, abs(delta)))
                                let started = beginGuidedTurn(dir, from: currentPose, targetDegrees: targetDeg, stopDegrees: max(15, targetDeg - 12), label: "绕过目录墙进走廊", setsCorridorGoalOnFinish: true, isAimingAtSighting: true)
                                guard started else { return nil }
                                let dirWord = dir == .left ? "左" : "右"
                                return emit(OfflineCue(kind: .routeClue, text: "目录指示「\(destinationText)」向前，墙前请向\(dirWord)转进走廊，到位叫停。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 4.0)
                            }
                            let started = beginGuidedTurn(.right, from: currentPose, targetDegrees: 48, stopDegrees: 32, label: "绕过目录墙进走廊", setsCorridorGoalOnFinish: true, isAimingAtSighting: true)
                            guard started else { return nil }
                            return emit(OfflineCue(kind: .routeClue, text: "目录指示「\(destinationText)」向前，墙前请向右转进走廊，到位叫停。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 4.0)
                        }
                    }
                    return applyDirectionalArrow(arrow, label: "「\(destinationText)」", capturePose: capturePose, currentPose: currentPose, isIcon: false, isOverheadSign: readout.isOverheadSign, signBox: readout.signBox)
                }
                return nil
            }
            // Deductive Rule A: Opposite-range exclusion when OCR read a same-wing room range (e.g. "FB320 - FB350")
            // and VLM read the visual arrow next to it!
            if let arrow = readout.targetArrow, arrow != .down,
               let targetParts = SignParser.roomParts(effectiveCode) {
                let usableRanges = ocrLines.filter { $0.confidence >= 0.40 && !SignParser.isNoiseOrPosterLine($0.text) }
                    .flatMap { SignParser.extractRoomRanges(in: $0.text, arrow: arrow, for: .room(effectiveCode), flexiblePrefix: true) }
                if let otherRange = usableRanges.first(where: { !$0.containsTarget }),
                   let firstParts = SignParser.roomParts(otherRange.first),
                   let lastParts = SignParser.roomParts(otherRange.last),
                   SignParser.compatibleRoomPrefix(firstParts.prefix, targetParts.prefix, allowUnprefixed: true) {
                    let smaller = targetParts.number < firstParts.number
                    let larger = targetParts.number > lastParts.number
                    if smaller || larger {
                        markClueFound(at: currentPose)
                        let cmp = smaller ? "更小" : "更大"
                        let oppositeArrow: SignArrow = switch arrow {
                        case .left, .upperLeft, .lowerLeft: .right
                        case .right, .upperRight, .lowerRight: .left
                        case .ahead: .down
                        case .down: .ahead
                        }
                        if oppositeArrow == .down {
                            beginGuidedTurn(.around, from: currentPose, targetDegrees: 165, stopDegrees: 140, label: "按区间反推掉头", setsCorridorGoalOnFinish: true, isAimingAtSighting: false, forceOverride: true)
                            log(currentPose.time, "reason.rangeExclude", "\(otherRange.text) arrow=ahead -> turnAround")
                            return emit(OfflineCue(kind: .routeClue, text: "路牌写着前方是「\(otherRange.text)」，「\(destinationText)」号码\(cmp)不在前方！请停步原地慢慢掉头向后转，到位我会叫停。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 4.5)
                        } else {
                            let isLeft = oppositeArrow == .left
                            let started = beginGuidedTurn(isLeft ? .left : .right, from: currentPose, targetDegrees: 80, stopDegrees: 62, label: "按区间反推转向", setsCorridorGoalOnFinish: true, isAimingAtSighting: true)
                            guard started else { return nil }
                            log(currentPose.time, "reason.rangeExclude", "\(otherRange.text) arrow=\(arrow.rawValue) -> opposite=\(oppositeArrow.rawValue)")
                            return emit(OfflineCue(kind: .routeClue, text: "路牌写着「\(otherRange.text)」向\(arrow.words)，「\(destinationText)」号码\(cmp)在相反一侧！请原地慢慢向\(isLeft ? "左" : "右")转，到位我会叫停。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 4.5)
                        }
                    }
                }
            }
            // Deductive Rule B: Neighbor door plaque read during TargetSignReadout (e.g. FB319 / FB346)!
            if readout.signIcon == .roomPlaque {
                let candidateCodes = SignParser.distinctRoomCodes(in: ocrLines.filter { $0.confidence >= 0.45 && !SignParser.isNoiseOrPosterLine($0.text) && !SignParser.isEquipmentLabel($0.text) }.map(\.text))
                if candidateCodes.count == 1, let nearby = candidateCodes.first,
                   !SignParser.roomCodeMatchesFlexible(nearby, target: code) {
                    markClueFound(at: currentPose)
                    if let roomCue = handleNearbyRoomClue(nearby, at: capturePose, nowPose: currentPose) {
                        return roomCue
                    }
                }
            }
            if readout.status == .notOnSign {
                checkedIrrelevantSigns.append((capturePose.heading, capturePose.position, currentPose.time))
                if activeGoal?.kind == .unreadableSign { activeGoal = nil }
            }
            return nil
        }

        // Facility & named destination handling.
        let label = readout.signIcon != .none ? readout.signIcon.labelZh : destinationText
        switch readout.status {
        case .notOnSign:
            let wasAlreadyChecked = alreadyProcessedBoardOrSign(at: capturePose, ocrLines: ocrLines)
            let isRealBoardContext = readout.signIcon == .directoryOrMap
                || readout.signIcon == .directionalBoard
                || Self.looksLikeMultiItemDirectionalSign(ocrLines, for: journey.searchTarget)
            if readout.signIcon != .none || !ocrLines.isEmpty {
                checkedIrrelevantSigns.append((capturePose.heading, capturePose.position, currentPose.time))
            }
            if isRealBoardContext {
                announcedIrrelevantDirectories.append((capturePose.heading, capturePose.position, currentPose.time))
                if let fp = Self.boardContentFingerprint(from: ocrLines) {
                    checkedIrrelevantBoardFingerprints.append((fp, capturePose.position, currentPose.time))
                }
            }
            if activeGoal?.kind == .unreadableSign { activeGoal = nil }
            // ONLY tell the user "此牌没有指向..." when inspecting a REAL multi-item signboard/directory —
            // NEVER shout false "此牌没有指向" from speculative non-OCR `signBand`/`bladePlaque` hallway probes!
            if readout.signIcon != .none && readout.signIcon != .unreadable
                && (wasAwaitingBoardReadout || isRealBoardContext) {
                if !wasAlreadyChecked && pendingTurn == nil && activeSweep == nil && stepGate.activePermit == nil {
                    activeGoal = nil
                    return emit(OfflineCue(kind: .routeClue, text: "此牌没有指向「\(destinationText)」，请继续走或转身找路牌。", haptic: "guidance"), at: currentPose.time, cooldown: 5.0)
                }
            }
            return nil

        case .wrongGenderRestroom:
            let recentlyAlertedHere: Bool = {
                guard let prev = lastWrongGenderAlert else { return false }
                return currentPose.time - prev.time < 12.0
                    && prev.pose.id.sameWorld(currentPose.id)
                    && prev.pose.position.groundDistance(currentPose.position) < 3.0
                    && abs(turnAngle(prev.pose.heading - currentPose.heading)) < 45.0
            }()
            if recentlyAlertedHere {
                return nil
            }
            lastWrongGenderAlert = (currentPose, currentPose.time)
            _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
            markClueFound(at: currentPose)
            station.noteReadableClue()
            lastDecodedSignAt = currentPose.time
            if activeSweep == nil {
                startSweepIfNeeded(at: currentPose, lookingFor: destinationText, mode: .targetEntranceOnly)
            }
            let seenLabel = readout.signIcon != .none ? readout.signIcon.labelZh : "另一性别洗手间"
            return emit(OfflineCue(kind: .routeClue, text: "这边是「\(seenLabel)」，「\(destinationText)」通常在旁边，请停步慢转找一下。", interrupt: true, haptic: "warning"), at: currentPose.time, cooldown: 4.5)

        case .sharedRestroomHere:
            _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
            markClueFound(at: currentPose)
            lastDecodedSignAt = currentPose.time
            startSweepIfNeeded(at: currentPose, lookingFor: destinationText, mode: .targetEntranceOnly)
            return emit(OfflineCue(kind: .routeClue, text: "已到男女洗手间公共入口，请停步向左右扫找「\(destinationText)」门口。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 4.5)

        case .directionalClue:
            markClueFound(at: currentPose)
            if readout.arrowBothSides {
                _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
                lastDecodedSignAt = currentPose.time
                startSweepIfNeeded(at: currentPose, lookingFor: destinationText)
                return emit(OfflineCue(kind: .routeClue, text: "路牌「\(label)」指向两侧，请停步向一侧转身对准走廊。", haptic: "guidance"), at: currentPose.time, cooldown: 4.5)
            }
            if let arrow = readout.targetArrow {
                return applyDirectionalArrow(arrow, label: "「\(label)」", capturePose: capturePose, currentPose: currentPose, isIcon: true, isOverheadSign: readout.isOverheadSign, signBox: readout.signBox)
            }
            return nil

        case .entranceHere:
            guard case .facility(let wanted) = journey.searchTarget,
                  readout.signIcon != .none else { return nil }
            // Hard safety guard: NEVER mistake an overhead hanging corridor banner or multi-item directory
            // (`Meeting Room`, `Classroom`, `DIRECTORY`, `EB406-EB438`, `↑/←/→`) for doorway arrival!
            if Self.looksLikeMultiItemDirectionalSign(ocrLines, for: journey.searchTarget) {
                let printedArrows = Set(ocrLines.filter { $0.confidence >= 0.35 }.flatMap { line in
                    SignArrow.allCases.filter { line.text.contains($0.rawValue) }
                })
                let arrow: SignArrow = (printedArrows.count == 1 && printedArrows.first != .down) ? printedArrows.first! : .ahead
                log(currentPose.time, "targetSign.downgradedOverhead", "icon=\(readout.signIcon.rawValue) arrow=\(arrow.rawValue)")
                return applyDirectionalArrow(arrow, label: "「\(label)」", capturePose: capturePose, currentPose: currentPose, isIcon: true)
            }
            // Never falsely declare arrival if the scene is an open empty corridor with no visible sign!
            if let latest = latestScene, latest.fact.confirmsEmptyStraightCorridor,
               latest.fact.signIcon == .none, latest.fact.doorStatus == .none {
                return nil
            }
            markClueFound(at: currentPose)
            // Protect against wrong-gender icon accidentally marked entranceHere.
            if (wanted == .mensRestroom && readout.signIcon == .restroomWomen)
                || (wanted == .womensRestroom && readout.signIcon == .restroomMen) {
                startSweepIfNeeded(at: currentPose, lookingFor: wanted.rawValue, mode: .targetEntranceOnly)
                return emit(OfflineCue(kind: .routeClue, text: "眼前是「\(readout.signIcon.labelZh)」，不是您要找的「\(wanted.rawValue)」，请停步慢转找门口。", interrupt: true, haptic: "warning"), at: currentPose.time, cooldown: 4.5)
            }
            if readout.signIcon == .restroomBoth && (wanted == .mensRestroom || wanted == .womensRestroom) {
                startSweepIfNeeded(at: currentPose, lookingFor: wanted.rawValue, mode: .targetEntranceOnly)
                return emit(OfflineCue(kind: .routeClue, text: "已到男女洗手间公共入口，请停步向左右扫找「\(wanted.rawValue)」门口。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 4.5)
            }
            // If we ALREADY locked onto the target doorway (`walkingToDoor` or `atDoorThreshold`),
            // NEVER let a noisy wide-fallback VLM `region == .left/.right` without an explicit/OCR box
            // hijack the locked 3D anchor and rotate the user into a blank wall!
            let ocrMatchedBox: ImageBox? = {
                guard let matched = ocrLines.first(where: { !$0.bounds.isEmpty && $0.confidence >= 0.30 && !SignParser.isNoiseOrPosterLine($0.text) && SignParser.analyze([SignLine(SignParser.repairOfflineOCRText($0.text, for: journey.searchTarget))], for: journey.searchTarget).isMatch }) else { return nil }
                let b = matched.bounds
                let ib = ImageBox(max(0, min(1, Double(b.minX))), max(0, min(1, 1.0 - Double(b.maxY))),
                                  max(0, min(1, Double(b.maxX))), max(0, min(1, 1.0 - Double(b.minY))))
                return ib.valid ? ib : nil
            }()
            let groundedBox: ImageBox? = (readout.signBox?.valid == true ? readout.signBox : nil) ?? ocrMatchedBox
            if targetDoorApproach != nil && groundedBox == nil {
                lastOutsideTargetPlaqueAt = currentPose.time
                log(currentPose.time, "targetSign.keepLockedDoor", "stage=\(targetDoorApproach?.stage.rawValue ?? "-") region=\(readout.region.rawValue)")
                return nil
            }
            if obstacleDetour == nil {
                _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
                if targetDoorApproach?.stage != .aligningToDoor {
                    pendingTurn = nil
                }
                activeSweep = nil
                honestStopped = false
            }
            lastDecodedSignAt = currentPose.time

            // If user rotated away while readout ran, guide them back to the entrance (NEVER during an active detour!).
            let yawDrift = turnAngle(capturePose.heading - currentPose.heading)
            if obstacleDetour == nil && abs(yawDrift) > 26 && targetDoorApproach?.stage != .aligningToDoor {
                let dir: TurnDirection = abs(yawDrift) >= 145 ? .around : (yawDrift < 0 ? .left : .right)
                let deg = min(165, abs(yawDrift))
                beginGuidedTurn(dir, from: currentPose, targetDegrees: deg, stopDegrees: max(14, deg - 13), label: "转回\(label)", isAimingAtSighting: true)
                let turnWord = dir == .around ? "掉头向后转" : (dir == .left ? "向左转回" : "向右转回")
                return emit(OfflineCue(kind: .turn, text: "停！刚才扫到「\(label)」门口，请慢慢\(turnWord)，到位叫停。", interrupt: true, haptic: "arrival"), at: currentPose.time, cooldown: 3.5)
            }
            let inferredBox: ImageBox? = {
                if let groundedBox {
                    // When a wide fallback crop (`isWideFallbackCrop`) sees the restroom entrance clearly on the LEFT/RIGHT
                    // (`125606_301.3.jpg`: open doorway on left edge, blank white wall straight ahead!), don't let a wide
                    // near-center box trick `beginOrUpdateTargetDoorApproach` into saying "直走" straight into the white wall!
                    if readout.isWideFallbackCrop {
                        if readout.region == .left && groundedBox.center.0 > 0.34 {
                            return ImageBox(0.12, 0.25, 0.24, 0.29)
                        }
                        if readout.region == .right && groundedBox.center.0 < 0.66 {
                            return ImageBox(0.76, 0.25, 0.88, 0.29)
                        }
                    }
                    return groundedBox
                }
                if readout.region == .left { return ImageBox(0.12, 0.25, 0.22, 0.29) }
                if readout.region == .right { return ImageBox(0.78, 0.25, 0.88, 0.29) }
                return nil
            }()
            let fallbackEntrance: EntranceProximity? = {
                guard inferredBox == nil else { return nil }
                if readout.isWideFallbackCrop {
                    let closeEnough = (stepGate.nearestCenterMeters(at: currentPose).map { $0 <= 1.35 } ?? false)
                        || latestScene?.fact.environment == .doorwayThreshold
                    return closeEnough ? .nearby(0) : .distant(0)
                }
                return .nearby(0)
            }()
            let freshDoorHint: DoorVisibility = {
                if let s = latestScene, s.fact.doorRegion == .center, currentPose.time - s.pose.time <= 4.0,
                   abs(turnAngle(s.pose.heading - currentPose.heading)) <= 32 {
                    return s.fact.doorStatus
                }
                return .none
            }()
            lastOutsideTargetPlaqueAt = currentPose.time
            lastTargetPlateSighting = (capturePose.heading, capturePose.position, currentPose.time)
            log(currentPose.time, "targetSign.entranceHere", "icon=\(readout.signIcon.rawValue) target=\(wanted.rawValue) region=\(readout.region.rawValue) box=\(inferredBox != nil) wide=\(readout.isWideFallbackCrop)")
            return beginOrUpdateTargetDoorApproach(
                box: inferredBox,
                entrance: fallbackEntrance,
                doorHint: freshDoorHint,
                labelOverride: label,
                capturePose: capturePose,
                nowPose: currentPose
            )

        case .directoryNoArrow:
            markClueFound(at: currentPose)
            lastDecodedSignAt = currentPose.time
            activeSweep = nil
            checkedIrrelevantSigns.append((capturePose.heading, capturePose.position, currentPose.time))
            let clearAhead = !hasActiveFrontHazard(at: currentPose) && (latestScene.map {
                currentPose.time - $0.pose.time <= 4.5 && abs(turnAngle($0.pose.heading - currentPose.heading)) <= 24.0 && $0.fact.confirmsClearCenterAhead
            } ?? false)
            if clearAhead {
                return emit(OfflineCue(kind: .routeClue, text: "目录确认「\(destinationText)」在本区，请沿前方走廊走。", haptic: "guidance"), at: currentPose.time, cooldown: 5.0)
            }
            if let corrH = bestRememberedOpenCorridor(near: capturePose.heading, maxAbsDelta: 110.0, at: currentPose) {
                let delta = turnAngle(corrH - currentPose.heading)
                let dir: TurnDirection = delta < 0 ? .left : .right
                let targetDeg = min(95, max(24, abs(delta)))
                _ = beginGuidedTurn(dir, from: currentPose, targetDegrees: targetDeg, stopDegrees: max(16, targetDeg - 13), label: "转回走廊找目标", setsCorridorGoalOnFinish: true, isAimingAtSighting: true)
                return emit(OfflineCue(kind: .routeClue, text: "目录确认「\(destinationText)」在本区，请向\(dir == .left ? "左" : "右")转回走廊。", haptic: "guidance"), at: currentPose.time, cooldown: 5.0)
            }
            startSweepIfNeeded(at: currentPose, lookingFor: "可走走廊")
            return emit(OfflineCue(kind: .routeClue, text: "目录确认「\(destinationText)」在本区，请慢转找走廊。", haptic: "guidance"), at: currentPose.time, cooldown: 5.0)

        case .tooBlurry:
            guard pendingTurn == nil, activeSweep == nil, stepGate.activePermit == nil,
                  !hasRecentSignDirection(near: currentPose),
                  currentPose.time - lastDecodedSignAt >= 8.0,
                  !alreadyProcessedBoardOrSign(at: capturePose, ocrLines: ocrLines) else { return nil }
            if readout.region == .left || readout.region == .right {
                let isLeft = readout.region == .left
                pendingBoardReadout = (currentPose.heading, currentPose.position, currentPose.time + 7.0)
                needsTargetSignCheck = true
                beginGuidedTurn(isLeft ? .left : .right, from: currentPose, targetDegrees: 24, stopDegrees: 14, label: "微调对准路牌", isAimingAtSighting: true, forceOverride: true)
                return emit(OfflineCue(kind: .turn, text: "\(readout.region.labelZh)有路牌，向\(isLeft ? "左" : "右")对准读牌，到位叫停。", interrupt: true, haptic: "arrival"), at: currentPose.time, cooldown: 4.0)
            }
            if station.signApproachSteps < 2, let scene = latestScene, scene.fact.confirmsClearCenterAhead {
                let goal = ActiveGoal(heading: currentPose.heading, kind: .unreadableSign, label: "靠近读标牌", setAt: currentPose)
                activeGoal = goal
                if let stepCue = evaluateStepOrTurn(at: currentPose, goal: goal, scene: scene.fact, scenePose: scene.pose, reasonPrefix: "前方有路牌还太远，") {
                    return stepCue
                }
            }
            return nil
        }
    }

    /// Infer the actual 3D physical corridor heading that a signboard's arrow points toward instead of blindly
    /// turning ±80°/90° relative to camera heading! Combines the signboard's visual bearing (`signBox`),
    /// remembered open corridors at this junction, walked corridor axis (±180°), ARKit flanking wall axis (±180°),
    /// and open forward depth when reading a side-wall signboard obliquely (`174528_209/212/215.jpg`!).
    private func inferCorridorHeadingForArrow(
        _ arrow: SignArrow,
        signBox: ImageBox?,
        capturePose: FramePose,
        currentPose: FramePose
    ) -> (heading: Double, grounded: Bool) {
        let signAngleOffset: Double = {
            guard let b = signBox, b.valid else { return 0 }
            return max(-28.0, min(28.0, (b.center.0 - 0.5) * 56.0))
        }()
        let signHeading = turnAngle(capturePose.heading + signAngleOffset)

        if arrow == .ahead {
            // Prefer an observed open corridor aligned with the sign/camera if one exists.
            if let aligned = bestRememberedOpenCorridor(near: capturePose.heading, maxAbsDelta: 34.0, at: currentPose) {
                return (aligned, true)
            }
            return (capturePose.heading, false)
        }

        let wantsLeft = (arrow == .left || arrow == .upperLeft || arrow == .lowerLeft)
        let wantsRight = (arrow == .right || arrow == .upperRight || arrow == .lowerRight)
        guard wantsLeft || wantsRight else {
            return (capturePose.heading, false)
        }

        // Gather all physical corridor directions observed near this junction (within 7.0m & 150s).
        struct CorridorCandidate {
            let heading: Double
            let weight: Double
        }
        var candidates: [CorridorCandidate] = []
        func appendCandidate(_ h: Double, weight: Double) {
            let norm = turnAngle(h)
            if let idx = candidates.firstIndex(where: { abs(turnAngle($0.heading - norm)) <= 16.0 }) {
                if weight > candidates[idx].weight { candidates[idx] = CorridorCandidate(heading: norm, weight: weight) }
            } else {
                candidates.append(CorridorCandidate(heading: norm, weight: weight))
            }
        }
        for item in recentOpenCorridorHeadings where currentPose.time - item.time <= 150.0
            && currentPose.position.groundDistance(item.position) <= 7.0 {
            appendCandidate(item.heading, weight: 1.35)
        }
        if let cs = completedStationSweep,
           currentPose.position.groundDistance(cs.position) <= 5.5,
           currentPose.time - cs.time <= 150.0 {
            for h in cs.candidates { appendCandidate(h, weight: 1.25) }
            if let back = cs.backtrack { appendCandidate(back, weight: 1.15) }
        }
        if let corr = lastKnownCorridor,
           corr.pose.id.sameWorld(currentPose.id),
           currentPose.time - corr.time <= 90.0 {
            // Both the forward corridor axis and its reverse axis (looking back down the hallway we walked in on!)
            // are guaranteed physical corridors meeting this junction!
            appendCandidate(corr.heading, weight: 1.10)
            appendCandidate(turnAngle(corr.heading + 180.0), weight: 1.20)
        }
        if let wallH = stepGate.latestCorridorWallHeading {
            appendCandidate(wallH, weight: 1.15)
            appendCandidate(turnAngle(wallH + 180.0), weight: 1.05)
        }

        // Filter candidates strictly to the side of the SIGNBOARD that the arrow points toward (`[-118°, -12°]` or `[+12°, +118°]`)!
        let matchingSide = candidates.filter { cand in
            let d = turnAngle(cand.heading - signHeading)
            if wantsLeft { return d <= -12.0 && d >= -118.0 }
            return d >= 12.0 && d <= 118.0
        }
        if let best = matchingSide.max(by: { a, b in
            let da = abs(turnAngle(a.heading - signHeading))
            let db = abs(turnAngle(b.heading - signHeading))
            let exclA = isExcludedCorridorHeading(a.heading, at: currentPose) ? 0.55 : 1.0
            let exclB = isExcludedCorridorHeading(b.heading, at: currentPose) ? 0.55 : 1.0
            // Favor physically aligned corridors on the arrow's side (sweet spot 25°–95° from the oblique/head-on signboard!).
            let anglePrefA = (20.0...98.0).contains(da) ? 1.15 : 0.90
            let anglePrefB = (20.0...98.0).contains(db) ? 1.15 : 0.90
            return (a.weight * exclA * anglePrefA) < (b.weight * exclB * anglePrefB)
        }) {
            return (best.heading, true)
        }

        // Zero-memory oblique side-wall signboard rescue (`174528_209.jpg`):
        // If the signboard sits on the RIGHT side of the camera (`midX >= 0.62`) and its arrow points LEFT (`←`),
        // AND the sightline directly ahead of the camera is ALREADY an open corridor (`>= 3.2m` depth),
        // the arrow is literally pointing straight down the open corridor already in front of the user!
        let forwardOpen = (stepGate.latestOpenForwardDepthMeters ?? 0) >= 3.2
            || (latestScene.map { currentPose.time - $0.pose.time <= 4.0 && $0.fact.confirmsEmptyStraightCorridor } ?? false)
        if let b = signBox, b.valid, forwardOpen {
            if wantsLeft && b.center.0 >= 0.62 {
                return (capturePose.heading, true)
            }
            if wantsRight && b.center.0 <= 0.38 {
                return (capturePose.heading, true)
            }
        }

        // Unseen junction fallback: turn relative to `signHeading` (~76° so oblique boards don't overshoot!)
        // while 30Hz + VLM Corridor Lock-On stops right on the open corridor centerline!
        let nominalOffset: Double = wantsLeft ? -76.0 : 76.0
        return (turnAngle(signHeading + nominalOffset), false)
    }

    private mutating func applyDirectionalArrow(_ arrow: SignArrow, label: String,
                                                capturePose: FramePose, currentPose: FramePose, isIcon: Bool,
                                                isOverheadSign: Bool = false, signBox: ImageBox? = nil) -> OfflineCue? {
        _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
        activeSweep = nil
        honestStopped = false
        pendingBoardReadout = nil
        lastDecodedSignAt = currentPose.time
        station.resetSignApproach()

        let prefix = isIcon ? "路牌\(label)" : "路牌\(label)"
        markClueFound(at: currentPose)
        lastSignDirectedJunction = (currentPose.position, currentPose.time)
        if arrow == .down {
            if isOverheadSign {
                // On hanging ceiling corridor banners (`[↓][🚹🚺]`), ↓ means BEHIND you -> clean 180° turnaround!
                let started = beginGuidedTurn(.around, from: currentPose, targetDegrees: 168, stopDegrees: 144, label: "\(label)在后方，掉头", setsCorridorGoalOnFinish: true, isAimingAtSighting: false, forceOverride: true)
                guard started else { return nil }
                return emit(OfflineCue(kind: .routeClue, text: "请原地掉头向后转，\(prefix)在后方，到位叫停。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 4.5)
            }
            pendingTurn = nil
            startSweepIfNeeded(at: currentPose, lookingFor: destinationText, mode: .targetEntranceOnly)
            return emit(OfflineCue(kind: .routeClue, text: "请原地慢转找门口，\(label)就在本侧附近。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 4.5)
        }

        // Physical wall safety check for overhead corridor signs (`←` / `→`):
        // If we read a ceiling junction sign 3–5m BEFORE the corner while flanked by a solid side wall (< 0.90m)
        // in an open straight hallway, NEVER turn the user straight into the side wall — walk forward to the junction first!
        if isOverheadSign,
           (arrow == .left || arrow == .upperLeft || arrow == .lowerLeft || arrow == .right || arrow == .upperRight || arrow == .lowerRight),
           let scene = latestScene, scene.fact.confirmsEmptyStraightCorridor {
            let wantsLeft = (arrow == .left || arrow == .upperLeft || arrow == .lowerLeft)
            let sideWall = wantsLeft ? stepGate.latestLeftWallMeters : stepGate.latestRightWallMeters
            if let wallDist = sideWall, wallDist <= 0.92 {
                pendingTurn = nil
                let goal = ActiveGoal(heading: currentPose.heading, kind: .corridorDirection, label: "到前方路口向\(wantsLeft ? "左" : "右")转", setAt: currentPose)
                activeGoal = goal
                let dirWord = wantsLeft ? "左" : "右"
                if let stepCue = evaluateStepOrTurn(at: currentPose, goal: goal, scene: scene.fact, scenePose: scene.pose, reasonPrefix: "前方路口\(prefix)向\(dirWord)转，先直走几步到路口，") {
                    return stepCue
                }
                return emit(OfflineCue(kind: .routeClue, text: "前方路口\(prefix)向\(dirWord)转，先直走几步到路口再转。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 4.0)
            }
        }

        // Infer the EXACT 3D world heading of the real corridor pointed to by the signboard's arrow!
        let inferred = inferCorridorHeadingForArrow(arrow, signBox: signBox, capturePose: capturePose, currentPose: currentPose)
        let worldGoalHeading = inferred.heading
        let neededFromNow = turnAngle(worldGoalHeading - currentPose.heading)
        log(currentPose.time, "sign.arrowInfer", "arrow=\(arrow.rawValue) grounded=\(inferred.grounded) goal=\(Int(worldGoalHeading.rounded())) cur=\(Int(currentPose.heading.rounded())) diff=\(Int(neededFromNow.rounded()))")

        if abs(neededFromNow) <= 15 {
            pendingTurn = nil
            let goal = ActiveGoal(heading: worldGoalHeading, kind: .corridorDirection, label: "\(label)方向", setAt: currentPose)
            activeGoal = goal
            noteCorridorTravel(heading: worldGoalHeading, at: currentPose)
            if let scene = latestScene, scene.fact.confirmsClearCenterAhead,
               let stepCue = evaluateStepOrTurn(at: currentPose, goal: goal, scene: scene.fact, scenePose: scene.pose, reasonPrefix: "\(prefix)在正前方这条走廊，") {
                return stepCue
            }
            return emit(OfflineCue(kind: .routeClue, text: "请直走，\(prefix)在正前方走廊。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 4.0)
        }

        let dir: TurnDirection = abs(neededFromNow) >= 145 ? .around : (neededFromNow < 0 ? .left : .right)
        let targetDeg = dir == .around ? min(168, abs(neededFromNow)) : min(105, abs(neededFromNow))
        let stopDeg = max(10, targetDeg - (targetDeg >= 65 ? 15 : (targetDeg >= 30 ? 10 : 8)))
        let started = beginGuidedTurn(dir, from: currentPose, targetDegrees: targetDeg, stopDegrees: stopDeg, label: "\(label)指引走廊", setsCorridorGoalOnFinish: true, isAimingAtSighting: true, forceOverride: true)
        guard started else { return nil }
        let arrowWord = arrow.words
        let turnWord = dir == .around ? "掉头向后转" : (dir == .left ? "向左转" : "向右转")
        let aimHint = inferred.grounded ? "对准走廊" : "朝\(arrowWord)"
        return emit(OfflineCue(kind: .routeClue, text: "\(turnWord)\(aimHint)，\(label)在那边，到位叫停。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 4.0)
    }

    private static func ocrCorroboratesRoom(_ code: String, in ocrLines: [SignLine]) -> Bool {
        let usable = ocrLines.filter { $0.confidence >= 0.28 && !SignParser.isNoiseOrPosterLine($0.text) }
        guard !usable.isEmpty else { return false }
        let target = SignParser.normalize(code).filter { !$0.isWhitespace }
        func fold(_ s: String) -> String {
            s.uppercased()
                .replacingOccurrences(of: "O", with: "0")
                .replacingOccurrences(of: "I", with: "1")
                .replacingOccurrences(of: "L", with: "1")
                .replacingOccurrences(of: "S", with: "5")
                .replacingOccurrences(of: "B", with: "8")
        }
        let foldedTarget = fold(target)
        let altFoldedTarget: String? = (target.count >= 3 && ["D", "B", "A", "C", "E"].contains(String(target.prefix(1)))) ? fold("S" + target) : nil
        let block = SignParser.buildingBlock(forRoom: target)
        let blockLetter = SignParser.blockLetter(forRoom: target)
        let joinedNorm = usable.map { SignParser.normalize($0.text) }.joined(separator: " ")
        let hasBlockWord = joinedNorm.range(of: #"\b(?:BLOCK|WING|BLDG|BUILDING|ZONE)\b|区|區|栋|棟|座"#, options: .regularExpression) != nil
        // Pass 1: Direct exact room match, fuzzy folded room code match, or containing room range.
        for line in usable {
            let norm = SignParser.normalize(line.text)
            if SignParser.distinctRoomCodes(in: [norm]).contains(where: { SignParser.roomCodeMatchesFlexible($0, target: target) }) { return true }
            if SignParser.extractRoomRanges(in: norm, arrow: nil, for: .room(target), flexiblePrefix: true).contains(where: \.containsTarget) {
                return true
            }
            let tokens = norm.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            if tokens.contains(where: { tok in
                if tok.count == target.count && fold(tok) == foldedTarget { return true }
                if let alt = altFoldedTarget, tok.count == alt.count && fold(tok) == alt { return true }
                return false
            }) {
                return true
            }
        }
        // If this board ALREADY lists same-wing room ranges that exclude our target room (e.g. `West of C Block` + `SC238-SC248`
        // when seeking `SC220`), do NOT let the zone header (`C Block`) falsely match as direct corroboration — return false
        // so Deductive Rule A cleanly steers in the OPPOSITE direction!
        if let targetParts = SignParser.roomParts(target) {
            let hasExcludingSameWingRange = usable.contains { line in
                let ranges = SignParser.extractRoomRanges(in: line.text, arrow: nil, for: .room(target), flexiblePrefix: true)
                return ranges.contains { range in
                    guard !range.containsTarget,
                          let fp = SignParser.roomParts(range.first),
                          let lp = SignParser.roomParts(range.last),
                          SignParser.compatibleRoomPrefix(fp.prefix, targetParts.prefix, allowUnprefixed: true) else {
                        return false
                    }
                    return targetParts.number < fp.number || targetParts.number > lp.number
                }
            }
            if hasExcludingSameWingRange { return false }
        }
        // Pass 2: Cross-block directional board corroboration (e.g. "←B / B Block" for SB230, "←D / D Block" for SD102).
        for line in usable {
            let norm = SignParser.normalize(line.text)
            if let l = blockLetter {
                let explicitBlock = norm.range(of: #"\b(?:BLOCK|WING|BLDG|BUILDING|ZONE)\s*\#(l)\b|\b\#(l)\s*(?:BLOCK|WING|BLDG|BUILDING|ZONE)\b|\#(l)\s*(?:区|區|栋|棟|座|楼|樓)"#, options: .regularExpression) != nil
                let arrowWithLetter = norm.range(of: #"[←→↑↓⬅➡⬆⬇]\s*\#(l)(?![0-9A-Z])|(?<![0-9A-Z])\#(l)\s*[←→↑↓⬅➡⬆⬇]"#, options: .regularExpression) != nil
                if explicitBlock || (arrowWithLetter && (hasBlockWord || norm.count <= 6)) {
                    return true
                }
            }
            if let b = block, b.count >= 2,
               norm.range(of: #"\b\#(b)\b(?:\s*(?:BLOCK|WING|BUILDING|区|區|楼|樓))?"#, options: .regularExpression) != nil {
                return true
            }
        }
        return false
    }

    /// Consume a fresh on-device Apple Intelligence multimodal scene observation (`OfflineSceneFact`).
    /// Supports stationary views, sweep-past clue catching, AND rolling visual confirmation while
    /// walking continuously down straight corridors (seamless lease renewal, instant stop on change!).
    mutating func ingestScene(_ rawFact: OfflineSceneFact, at capturePose: FramePose, currentPose: FramePose) -> OfflineCue? {
        if case .atTransfer = crossFloorPhase { return nil }
        let walkingCorridor = stepGate.activePermit?.pace == .continuousCorridor
        let seekingDoorNow = journey.requiresExit || journey.searchTarget.isClassroomDoor
        let maxGroundDrift: Double = walkingCorridor ? 7.5 : (seekingDoorNow ? 0.85 : 4.5)
        if journey.stage != .arrived,
           capturePose.normal, !currentPose.normal,
           capturePose.id.sameWorld(currentPose.id),
           (0...13.5).contains(currentPose.time - capturePose.time) {
            // NEVER drop a validly captured open-corridor sighting during a 360° sweep just because the user
            // spun past a featureless white wall 2s later (`145545` t=22.3s bug)!
            if rawFact.confirmsEmptyStraightCorridor {
                clearExcludedCorridorHeading(near: capturePose.heading)
                clearRestrictionHeading(near: capturePose.heading)
                recordOpenCorridor(heading: capturePose.heading, at: capturePose)
                activeSweep?.addCandidateCorridor(capturePose.heading)
            }
            if activeSweep != nil && !rawFact.isBlankOrCovered && rawFact.environment != .unclear {
                activeSweep?.clearSceneSamples += 1
            }
            return nil
        }
        guard journey.stage != .arrived, !checkArrivalHold(at: currentPose),
              capturePose.normal, currentPose.normal,
              capturePose.id.sameWorld(currentPose.id),
              (0...13.5).contains(currentPose.time - capturePose.time),
              capturePose.position.groundDistance(currentPose.position) <= maxGroundDrift else {
            return nil
        }

        // Cross-check VLM `person@center` against Apple Vision's real-time foreground human detector:
        // people sitting in a distant study lounge 20m down an empty corridor MUST NEVER freeze walking!
        var fact = rawFact
        if fact.obstacle == .person && (fact.obstacleRegion == .center || fact.obstacleRegion == .none),
           stepGate.hasRecentVisionHuman(at: currentPose) == false {
            log(currentPose.time, "scene.distantPersonIgnored", "visionHumans=0")
            fact.obstacle = .none
            fact.obstacleRegion = .none
        }

        // 1. Update room vs corridor environment with 2-frame agreement before turn gating.
        if fact.environment != .unclear {
            environmentHistory.append(fact.environment)
            if environmentHistory.count > 3 { environmentHistory.removeFirst() }
        }
        let twoRoom = environmentHistory.suffix(2).count == 2 && environmentHistory.suffix(2).allSatisfy { $0 == .insideRoom }
        let twoCorridor = environmentHistory.suffix(2).count == 2 && environmentHistory.suffix(2).allSatisfy { $0 == .corridorOrLobby }
        var stagePrefix = ""
        var justDetectedRoom = false

        if twoCorridor && journey.plannerScene == .unknown && !journey.requiresExit && !journey.searchTarget.isClassroomDoor {
            journey.enteredPublicArea()
            log(currentPose.time, "stage", "detectedCorridor")
        }

        if twoRoom && journey.plannerScene == .unknown && !journey.requiresExit && !walkingCorridor {
            journey.confirmedInsideRoom()
            justDetectedRoom = true
            log(currentPose.time, "stage", "detectedInsideRoom")
            if !journey.searchTarget.isClassroomDoor {
                stagePrefix = "现在像在房间内，先帮您找出口。"
            }
        }

        // Record every visually confirmed open straight corridor heading (even during sweeps!) so if the user
        // subsequently faces a wall-mounted directory with `(^)`, we immediately know where the forward corridor is!
        if fact.confirmsEmptyStraightCorridor {
            let driftAdj: Double = fact.visualDrift == .aimedLeft ? 10 : (fact.visualDrift == .aimedRight ? -10 : 0)
            let openH = turnAngle(capturePose.heading + driftAdj)
            clearExcludedCorridorHeading(near: openH)
            clearRestrictionHeading(near: openH)
            recordOpenCorridor(heading: openH, at: capturePose)
        }

        // 1.0 VISUAL CORRIDOR LOCK-ON DURING GUIDED TURNS:
        // Never fly blind on fixed 85°/106° gyro guesses! As the user turns after a directional sign or corner,
        // the instant the camera captures an open straight corridor AT the turned heading (NEVER on a stale
        // `capProg = 78°` frame during a `156°` U-turn!), stop cleanly on the corridor centerline!
        if let turn = pendingTurn, !turn.reachedNotified, turn.locksOnOpenCorridor {
            let captureProgress = turnProgress(turn, at: capturePose.heading)
            let currentProgress = turnProgress(turn, at: currentPose.heading)
            let minLockProgress: Double = turn.direction == .around ? 115 : max(16, min(26, turn.targetDegrees * 0.35))
            let matchesAroundSector: Bool = turn.direction != .around
                || abs(turnAngle(capturePose.heading - turnAngle(turn.originHeading + 180.0))) <= 52.0
            if captureProgress >= minLockProgress,
               matchesAroundSector,
               fact.confirmsEmptyStraightCorridor {
                let driftAdjust: Double = fact.visualDrift == .aimedLeft ? 10 : (fact.visualDrift == .aimedRight ? -10 : 0)
                let corridorHeading = turnAngle(capturePose.heading + driftAdjust)
                let overshoot = turnAngle(currentPose.heading - corridorHeading)
                pendingTurn = nil
                lastTurnCompletedAt = currentPose.time
                activeSweep = nil
                lastCompletedCorridorTurn = nil
                honestStopped = false
                latestScene = (fact, capturePose)
                latestSceneReceivedAt = currentPose.time
                activeGoal = ActiveGoal(heading: corridorHeading, kind: .corridorDirection, label: turn.label, setAt: currentPose)
                noteCorridorTravel(heading: corridorHeading, at: currentPose)
                log(currentPose.time, "turn.corridorLocked", "dir=\(turn.direction.rawValue) capProg=\(Int(captureProgress)) curProg=\(Int(currentProgress)) overshoot=\(Int(overshoot)) drift=\(fact.visualDrift.rawValue)")
                if abs(overshoot) <= 22 {
                    return emit(OfflineCue(kind: .status, text: "到位了，正前方就是走廊，请停住！", interrupt: true, haptic: "arrival"), at: currentPose.time, cooldown: 0, force: true)
                } else {
                    let backDir: TurnDirection = overshoot > 0 ? .left : .right
                    let backDeg = min(55, abs(overshoot))
                    beginGuidedTurn(backDir, from: currentPose, targetDegrees: backDeg, stopDegrees: max(12, backDeg - 10), label: "微调回正走廊", setsCorridorGoalOnFinish: true, isAimingAtSighting: true, forceOverride: true)
                    let backWord = backDir == .left ? "向左" : "向右"
                    return emit(OfflineCue(kind: .turn, text: "刚转过走廊口一点，请稍微\(backWord)转回对准走廊，到位我会叫停。", interrupt: true, haptic: "arrival"), at: currentPose.time, cooldown: 0, force: true)
                }
            }
        }

        // Track clear (non-`unclear`) scene frames received during an active sweep so `finishClueFirstSweep`
        // knows whether the sweep actually had enough sharp views vs spinning too fast for VLM!
        if activeSweep != nil && !fact.isBlankOrCovered
            && (fact.environment != .unclear || fact.passableAisle != .none || fact.corridorLayout != .unclear) {
            activeSweep?.clearSceneSamples += 1
        }

        // 1A. SWEEP-PAST CLUE CATCHER: If the user kept rotating >28° while VLM ran (and is NOT already
        // executing a guided turn, locked onto the destination doorway, or acting on a freshly decoded sign!),
        // catch genuine high-value clues and guide them back — NEVER yank away from `targetDoorApproach`,
        // and NEVER fire on a stale frame captured BEFORE a guided turn just completed!
        let yawDrift = abs(turnAngle(capturePose.heading - currentPose.heading))
        let seekingDoor = journey.requiresExit || journey.searchTarget.isClassroomDoor
        let freshAfterLastTurn = capturePose.time >= lastTurnCompletedAt + 0.15
        if yawDrift > 28 && pendingTurn == nil && targetDoorApproach == nil && freshAfterLastTurn && (seekingDoor || currentPose.time - lastDecodedSignAt >= 6.5) {
            log(currentPose.time, "scene.swept", "drift=\(Int(yawDrift)) door=\(fact.doorStatus.rawValue)@\(fact.doorRegion.rawValue) aisle=\(fact.passableAisle.rawValue) icon=\(fact.signIcon.rawValue)(\(fact.signArrow?.rawValue ?? "none"))@\(fact.signRegion.rawValue)")
            var foundClue: (name: String, region: SceneRegion)?
            if seekingDoor {
                if fact.doorStatus != .none && fact.doorRegion != .none {
                    let doorName = fact.doorStatus == .openWalkable ? "敞开的门" : (fact.doorStatus == .glassDoor ? "玻璃门" : "关着的门")
                    foundClue = (doorName, fact.doorRegion)
                } else if fact.passableAisle != .none && activeSweep != nil {
                    foundClue = ("可走过道", fact.passableAisle)
                }
            } else {
                let notIrrelevant = !alreadyCheckedIrrelevantSign(at: capturePose)
                if let iconName = relevantSweepIconLabel(fact.signIcon), fact.signRegion != .none, notIrrelevant {
                    foundClue = (iconName, fact.signRegion)
                } else if (fact.signKind == .directionalSign || fact.signKind == .directoryOrMap) && fact.signRegion != .none && notIrrelevant {
                    let label = fact.signKind == .directoryOrMap ? "楼层目录或概览牌" : "方向路牌"
                    foundClue = (label, fact.signRegion)
                } else if fact.signKind == .doorPlaque && isSeekingRoomNumber && fact.signRegion != .none && notIrrelevant {
                    foundClue = ("房间门牌", fact.signRegion)
                } else if let sweep = activeSweep, fact.confirmsClearCenterAhead {
                    if sweep.mode == .anyPassageOrClue {
                        if !isExcludedCorridorHeading(capturePose.heading, at: currentPose) || station.scannedQuadrants.count >= 3 {
                            foundClue = ("直通走廊", .center)
                        }
                    } else if sweep.mode == .clueFirst {
                        // A fresh visually confirmed open straight corridor during a 360° sweep ALWAYS overrides
                        // any earlier adjacent doorframe dead-end or pan-blur barrier tag!
                        clearExcludedCorridorHeading(near: capturePose.heading)
                        clearRestrictionHeading(near: capturePose.heading)
                        activeSweep?.addCandidateCorridor(capturePose.heading)
                    }
                } else if let sweep = activeSweep, sweep.mode == .clueFirst,
                          (fact.passableAisle == .left || fact.passableAisle == .right) {
                    let sideH = turnAngle(capturePose.heading + (fact.passableAisle == .left ? -42.0 : 42.0))
                    if !isExcludedCorridorHeading(sideH, at: currentPose) {
                        activeSweep?.addGeometricCorridor(sideH)
                    }
                }
            }

            if let clue = foundClue {
                let clueHeading = turnAngle(capturePose.heading + (clue.region.approximateAngle ?? 0))
                let delta = turnAngle(clueHeading - currentPose.heading)
                activeSweep = nil
                honestStopped = false
                needsFreshScene = true
                log(currentPose.time, "sweep.hit", "clue=\(clue.name) delta=\(Int(delta))")
                if abs(delta) <= 22 {
                    return emit(OfflineCue(kind: .status, text: "停！正前方扫到\(clue.name)，稳住识别。", interrupt: true, haptic: "arrival"), at: currentPose.time, cooldown: 3.0)
                }
                let dir: TurnDirection = abs(delta) >= 145 ? .around : (delta < 0 ? .left : .right)
                let targetDeg = min(170, abs(delta))
                let stopDeg = max(14, targetDeg - 13)
                beginGuidedTurn(dir, from: currentPose, targetDegrees: targetDeg, stopDegrees: stopDeg, label: "转回\(clue.name)", isAimingAtSighting: true, forceOverride: true)
                let turnWord = dir == .around ? "掉头向后转" : (dir == .left ? "向左转回" : "向右转回")
                return emit(OfflineCue(kind: .turn, text: "停！\(turnWord)，扫到\(clue.name)，到位我会叫停。", interrupt: true, haptic: "arrival"), at: currentPose.time, cooldown: 3.0)
            }

            // No clue in that swept direction: still record the quadrant at `capturePose`!
            // NEVER let `station.isExhausted` prematurely abort `.clueFirst` before the user completes the full 360° circle!
            station.recordObservation(fact, at: capturePose, hadReadableRouteClue: false)
            if let sweep = activeSweep {
                if sweep.mode == .clueFirst {
                    if sweep.completedFullCircle {
                        return finishClueFirstSweep(sweep, at: currentPose)
                    }
                    return nil
                }
                if station.isExhausted {
                    activeSweep = nil
                    return deliverHonestStop(at: currentPose)
                }
            }
            return nil
        }

        // Handle pending turn state cleanly: NEVER murder `pendingTurn` during an active detour or door-alignment turn
        // while `ingestPose` is finishing its 0.55s post-turn settle transition (`.turningOut -> .walkingAround`, etc.)!
        if let turn = pendingTurn {
            let needsPoseSettleTransition = (obstacleDetour != nil)
                || targetDoorApproach?.stage == .aligningToDoor
                || targetDoorApproach?.stage == .turningIntoDoorway
            let progress = turnProgress(turn, at: currentPose.heading)
            if turn.reachedNotified || progress >= turn.stopDegrees || progress <= -28 {
                if needsPoseSettleTransition {
                    return nil
                }
                let staleMidTurnFrame = yawDrift > 24.0 || (turn.reachedNotified && capturePose.time < turn.lastProgressAt - 0.05)
                pendingTurn = nil
                lastTurnCompletedAt = currentPose.time
                stepGate.resetHazardStreaks()
                if staleMidTurnFrame {
                    // Never treat a photo captured mid-turn facing a side wall as the post-turn view!
                    needsFreshScene = true
                    log(currentPose.time, "scene.dropStaleMidTurn", "drift=\(Int(yawDrift))")
                    return nil
                }
            } else if turn.isReturnFromDrift && fact.confirmsEmptyStraightCorridor && stepGate.motion.steadyForVision {
                pendingTurn = nil
                lastTurnCompletedAt = currentPose.time
                stepGate.resetHazardStreaks()
            } else if !justDetectedRoom && currentPose.time - turn.startedAt < 13.0 {
                return nil
            }
        }
        // Discard any lagging VLM frame captured BEFORE a just-completed guided turn (`200446` t=24.4s / `200826` t=52.9s)!
        if pendingTurn == nil, activeSweep == nil,
           currentPose.time - lastTurnCompletedAt < 3.5,
           capturePose.time < lastTurnCompletedAt - 0.05 {
            needsFreshScene = true
            log(currentPose.time, "scene.dropPreTurn", "drift=\(Int(yawDrift))")
            return nil
        }
        // Discard any lagging pre-straighten `deadEndOrWall` frame captured while drifting toward a side wall
        // BEFORE the user already corrected back to centerline ("正了，直走！", fixes `201456` t=102.3s -> t=105.6s)!
        if activeSweep == nil, pendingTurn == nil,
           fact.corridorLayout == .deadEndOrWall,
           fact.doorStatus != .glassDoor, !fact.stepsVisible, !fact.hasClosureOrWarning {
            let capturedBeforeStraighten = (currentPose.time - lastStraightenedAt < 4.5) && (capturePose.time < lastStraightenedAt)
            let capturedOffAxisNowAligned: Bool = {
                guard let permit = stepGate.activePermit, permit.pace == .continuousCorridor else { return false }
                return abs(turnAngle(capturePose.heading - permit.targetHeading)) >= 11.0
                    && abs(turnAngle(currentPose.heading - permit.targetHeading)) <= 8.0
            }()
            if capturedBeforeStraighten || capturedOffAxisNowAligned {
                let refHeading = stepGate.activePermit?.targetHeading ?? lastKnownCorridor?.heading ?? currentPose.heading
                needsFreshScene = true
                log(currentPose.time, "scene.dropPreStraighten", "capOff=\(Int(abs(turnAngle(capturePose.heading - refHeading)))) curOff=\(Int(abs(turnAngle(currentPose.heading - refHeading))))")
                return nil
            }
        }

        // If a fast Vision door hit just pointed us here and VLM confirms there is NO door,
        // suppress that false-door heading for 25s so we don't keep alerting on a bookshelf/wardrobe.
        if fact.doorStatus == .none, let fast = lastFastDoorHeading, currentPose.time - fast.time <= 10.0,
           abs(turnAngle(capturePose.heading - fast.heading)) <= 32 {
            rejectedDoorHeadings.append((fast.heading, currentPose.time))
            lastFastDoorHeading = nil
        }

        latestScene = (fact, capturePose)
        latestSceneReceivedAt = currentPose.time
        // Remember dead-end / wall-blocked headings ONLY after we have actually arrived at a junction/dead-end
        // (NEVER poison startup framing `lastKnownCorridor == nil` before the opening departure 360° scan!).
        if activeSweep == nil, targetDoorApproach == nil, yawDrift <= 20.0,
           (lastKnownCorridor != nil || hasScannedJunctionNear(currentPose)),
           fact.blocksCenterForward, fact.passableAisle == .none {
            recordExcludedCorridorHeading(capturePose.heading, at: currentPose)
        }
        // If a detour around a side wall / corner just landed facing a wide-open straight corridor
        // (and we are NOT routing around a barrier in front of a locked destination doorway),
        // dissolve the detour cleanly and walk down that open corridor instead of turning back into the wall!
        if let detour = obstacleDetour,
           detour.stage == .walkingAround,
           targetDoorApproach == nil,
           currentPose.time - lastOutsideTargetPlaqueAt > 16.0,
           fact.confirmsEmptyStraightCorridor,
           (!detour.shouldRejoinOriginalHeading || fact.visualDrift == .centered) {
            obstacleDetour = nil
            activeGoal = ActiveGoal(heading: currentPose.heading, kind: .corridorDirection, label: "沿走廊找标识", setAt: currentPose)
            noteCorridorTravel(heading: currentPose.heading, at: currentPose)
            log(currentPose.time, "detour.escapedToCorridor", "via=sceneStraight hdg=\(Int(currentPose.heading.rounded()))")
        }
        if var approach = targetDoorApproach,
           fact.doorStatus != .none,
           fact.doorRegion == .center,
           abs(turnAngle(capturePose.heading - approach.doorHeading)) <= 32 {
            approach.doorStatus = fact.doorStatus
            targetDoorApproach = approach
        }
        if let recentTurn = lastCompletedCorridorTurn, currentPose.time - recentTurn.time > 7.0 || fact.confirmsEmptyStraightCorridor {
            lastCompletedCorridorTurn = nil
        }
        // Never keep repeating "向前靠近一小步再读标牌" once the sign is no longer in the frame!
        if activeGoal?.kind == .unreadableSign && fact.signKind == .none && fact.signIcon == .none {
            activeGoal = nil
            if stepGate.activePermit?.pace == .singleCautiousStep && fact.confirmsEmptyStraightCorridor {
                stepGate.upgradeToContinuousCorridor(at: currentPose, sceneTime: capturePose.time)
                activeGoal = ActiveGoal(heading: currentPose.heading, kind: .corridorDirection, label: "沿走廊找标识", setAt: currentPose)
                return emit(OfflineCue(kind: .advanceStep, text: "向前走，前方走廊畅通。", interrupt: false, haptic: nil, permitID: stepGate.activePermit?.id), at: currentPose.time, cooldown: 2.0)
            }
        }
        station.syncStation(currentPose)
        log(currentPose.time, "scene", "env=\(fact.environment.rawValue) door=\(fact.doorStatus.rawValue)@\(fact.doorRegion.rawValue) aisle=\(fact.passableAisle.rawValue) layout=\(fact.corridorLayout.rawValue) drift=\(fact.visualDrift.rawValue) obs=\(fact.obstacle.rawValue)@\(fact.obstacleRegion.rawValue) steps=\(fact.stepsVisible) icon=\(fact.signIcon.rawValue)(\(fact.signArrow?.rawValue ?? (fact.signArrowBothSides ? "LR" : "none")))@\(fact.signRegion.rawValue)")

        // 1B. ROLLING CONTINUOUS WALK LEASE RENEWAL + VISUAL CORRIDOR ALIGNMENT CORRECTION:
        // If user is walking continuously down an open straight corridor and this fresh rolling VLM frame
        // STILL confirms clear straight corridor with no new relevant icon/sign/hazard, extend the walk seamlessly
        // AND correct visual heading offset (`straightAimedLeft`/`Right`) if the camera is angled toward a side wall!
        let relevantSignAhead = hasActionableVisualIcon(fact)
            || fact.signIcon == .directionalBoard
            || fact.signIcon == .directoryOrMap
            || (fact.signIcon == .roomPlaque && isSeekingRoomNumber)
            || (fact.signIcon == .none && (fact.signKind == .directionalSign || fact.signKind == .directoryOrMap))
        if walkingCorridor, fact.confirmsEmptyStraightCorridor, !relevantSignAhead {
            if proactiveClueHunting && !journey.requiresExit && !journey.searchTarget.isClassroomDoor && pendingTurn == nil && activeSweep == nil {
                if lastCluePose == nil { lastCluePose = currentPose }
                if let anchor = lastCluePose, anchor.id.sameWorld(currentPose.id),
                   currentPose.position.groundDistance(anchor.position) >= 14.0,
                   currentPose.time - lastProactiveSweepAt >= 26.0 {
                    _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
                    activeGoal = nil
                    lastCluePose = currentPose
                    lastProactiveSweepAt = currentPose.time
                    let driftOffset: Double = fact.visualDrift == .aimedLeft ? 10 : (fact.visualDrift == .aimedRight ? -10 : 0)
                    startSweepIfNeeded(at: currentPose, lookingFor: "路牌、门牌或岔口标识", mode: .clueFirst,
                                       fallbackCorridorHeading: turnAngle(currentPose.heading + driftOffset))
                    log(currentPose.time, "sweep.midWalkClueHunt", "dist=\(String(format: "%.1f", currentPose.position.groundDistance(anchor.position)))")
                    return emit(OfflineCue(kind: .inspect, text: "请先停步！已经往前走了一段无线索，请原地慢转一圈找路牌，扫到叫停。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 4.0, force: true)
                }
            }
            walkingDeadEndStreak = 0
            stepGate.renewContinuousPermit(at: currentPose, sceneTime: capturePose.time)
            if let permitH = stepGate.activePermit?.targetHeading {
                noteCorridorTravel(heading: permitH, at: currentPose)
            }
            if fact.visualDrift == .aimedLeft {
                stepGate.nudgeCorridorHeading(by: 10, anchorPose: currentPose)
                stepGate.noteDriftAlertIssued(at: currentPose.time, currentYawDrift: -10)
                log(currentPose.time, "walk.visualDrift", "aimedLeft")
                return emit(OfflineCue(kind: .status, text: "向右微调，略偏左墙。", interrupt: false, haptic: nil), at: currentPose.time, cooldown: 3.0)
            }
            if fact.visualDrift == .aimedRight {
                stepGate.nudgeCorridorHeading(by: -10, anchorPose: currentPose)
                stepGate.noteDriftAlertIssued(at: currentPose.time, currentYawDrift: 10)
                log(currentPose.time, "walk.visualDrift", "aimedRight")
                return emit(OfflineCue(kind: .status, text: "向左微调，略偏右墙。", interrupt: false, haptic: nil), at: currentPose.time, cooldown: 3.0)
            }
            if fact.obstacle == .person && (fact.obstacleRegion == .left || fact.obstacleRegion == .right),
               currentPose.time - lastPersonPassCueAt >= 6.0 {
                lastPersonPassCueAt = currentPose.time
                let text = fact.obstacleRegion == .left ? "靠右慢走，前方左侧有人。" : "靠左慢走，前方右侧有人。"
                log(currentPose.time, "walk.personSidestep", fact.obstacleRegion == .left ? "keepRight" : "keepLeft")
                return emit(OfflineCue(kind: .status, text: text, interrupt: false, haptic: nil), at: currentPose.time, cooldown: 5.0)
            }
            log(currentPose.time, "walk.renew", "clearCorridor")
            return nil
        }

        // A single momentary motion-blurred `unclear` frame while walking straight down a verified corridor
        // (with no hazard/door/wall/steps/sign) should trigger an immediate retry, NOT an abrupt stop!
        if walkingCorridor, !fact.isBlankOrCovered,
           fact.environment == .unclear, fact.passableAisle == .none, fact.corridorLayout == .unclear,
           fact.obstacle == .none, !fact.stepsVisible, fact.doorStatus == .none, fact.signKind == .none {
            needsFreshScene = true
            return nil
        }

        // Single-frame VLM glitch shield while walking straight down a verified open corridor (`184258_025`, `184525_330`):
        // when 30Hz ARKit confirms ZERO physical front-blocking plane, ZERO approaching wall within 2.60m,
        // AND >= 3.2m unobstructed 3D forward corridor depth (and no glass/hazard), require 2 consecutive
        // `deadEndOrWall` frames before emergency-stopping or U-turning — AND anchor a proactive floor STOP LINE
        // 2.2m ahead so if frame 2 confirms a real end-wall, the user already saw the stop bar approaching!
        if walkingCorridor,
           fact.corridorLayout == .deadEndOrWall,
           fact.doorStatus != .glassDoor,
           fact.obstacle == .none,
           !fact.stepsVisible,
           !fact.hasClosureOrWarning,
           stepGate.latestFrontBlockingPlaneMeters == nil,
           (stepGate.latestApproachingWallMeters ?? 9.9) > 2.60,
           (stepGate.latestOpenForwardDepthMeters ?? 0) >= 3.2 {
            walkingDeadEndStreak += 1
            if walkingDeadEndStreak < 2 {
                let rad = (stepGate.activePermit?.targetHeading ?? currentPose.heading) * .pi / 180.0
                let fwd = V3(sin(rad), 0, -cos(rad))
                upcomingJunctionStopPos = (currentPose.position + fwd * 2.2, currentPose.time)
                needsFreshScene = true
                log(currentPose.time, "walk.ignoreSingleDeadEndGlitch", "openDepth=\(String(format: "%.1f", stepGate.latestOpenForwardDepthMeters ?? 0))")
                return nil
            }
        } else if !fact.confirmsEmptyStraightCorridor {
            walkingDeadEndStreak = 0
        }

        // Blank / unreadable camera frame.
        if fact.isEmpty {
            _ = stepGate.invalidate(at: currentPose.time, reason: .obstacle)
            activeSweep = nil
            station.recordObservation(fact, at: currentPose, hadReadableRouteClue: false)
            if station.isExhausted {
                return deliverHonestStop(at: currentPose)
            }
            return emit(OfflineCue(kind: .inspect, text: "当前画面太暗，可能是手指或衣物挡住了后置摄像头，请移开遮挡并把手机平举朝前。"), at: currentPose.time, cooldown: 3.5)
        }

        if twoCorridor && !journey.searchTarget.isClassroomDoor {
            if journey.requiresExit, let doorPose = crossingDoorPose,
               doorPose.id.sameWorld(currentPose.id),
               doorPose.position.groundDistance(currentPose.position) >= 0.80 {
                journey.enteredPublicArea()
                crossingDoorPose = nil
                activeGoal = nil
                pendingTurn = nil
                activeSweep = nil
                station.resetForNewStation(at: currentPose)
                if initialDepartureClueScan && !journey.searchTarget.isClassroomDoor && lastCluePose == nil {
                    needsInitialClueSweep = true
                }
                log(currentPose.time, "stage", "crossedIntoCorridor")
                return emit(OfflineCue(kind: .routeClue, text: "直走找「\(destinationText)」，已进走廊。", haptic: nil), at: currentPose.time, cooldown: 3.0)
            } else if journey.plannerScene == .unknown && !journey.requiresExit {
                journey.enteredPublicArea()
                log(currentPose.time, "stage", "detectedCorridor")
            }
        }

        // 2. Safety hazards (stairs/steps -> white-cane cautious traversal; closed barriers; close blocking person).
        if fact.stepsVisible {
            station.recordObservation(fact, at: currentPose, hadReadableRouteClue: false)
            return ingestStepWarning(source: "vlmSteps", at: currentPose)
        }

        if fact.hasClosureOrWarning {
            // While spinning inside a 360° sweep (`180955` t=7.3s), panning past stair doorways or water coolers can trigger
            // a single-frame VLM `barrierOrClosed` guess with zero printed restriction sign — NEVER poison `activeRestrictionHeading`
            // or hijack the active clue scan over an uncorroborated pan frame!
            if activeSweep != nil && fact.signKind != .warningOrNotice {
                station.recordObservation(fact, at: currentPose, hadReadableRouteClue: false)
                return nil
            }
            activeRestrictionHeading = (capturePose.heading, capturePose)
            _ = stepGate.invalidate(at: currentPose.time, reason: .restriction)
            station.recordObservation(fact, at: currentPose, hadReadableRouteClue: false)
            let note = fact.summaryZh.isEmpty ? "前方有封闭或禁止通行标志" : fact.summaryZh
            if fact.passableAisle == .left || fact.passableAisle == .right {
                activeSweep = nil
                let side = fact.passableAisle
                beginGuidedTurn(side == .left ? .left : .right, from: currentPose, targetDegrees: 40, stopDegrees: 25, label: "绕开封闭区", isAimingAtSighting: true, forceOverride: true)
                return emit(OfflineCue(kind: .restriction, text: "\(note)，不能继续向前。请原地慢慢向\(side == .left ? "左" : "右")转走另一侧过道，到位我会叫停。", interrupt: true, haptic: "warning"), at: currentPose.time, cooldown: 3.5)
            }
            startSweepIfNeeded(at: currentPose, lookingFor: "可走通道")
            return emit(OfflineCue(kind: .restriction, text: "\(note)，不能继续向前。请先停步原地顺时针慢慢转身，扫到可走通道我会叫停。", interrupt: true, haptic: "warning"), at: currentPose.time, cooldown: 3.5)
        }

        if fact.obstacle == .person && (fact.obstacleRegion == .center || fact.obstacleRegion == .none) {
            let hadActive = stepGate.invalidate(at: currentPose.time, reason: .person) != nil
            let urgentMove = hadActive || stepGate.isMoving
            return emit(OfflineCue(kind: urgentMove ? .emergencyStop : .status,
                                   text: urgentMove ? "先停一下，正前方有人。" : "正前方有人，请先站定等对方走过。",
                                   interrupt: urgentMove,
                                   haptic: urgentMove ? "warning" : nil),
                        at: currentPose.time,
                        cooldown: 6.5,
                        force: hadActive)
        }

        // 2C. If walking continuously and a fresh frame shows a blocking dead-end/wall, center closed door,
        // or center obstacle ahead, revoke the walk IMMEDIATELY so 4B/4C/4G can stop or guide a corner turn!
        if stepGate.activePermit != nil && fact.blocksCenterForward {
            _ = stepGate.invalidate(at: currentPose.time, reason: .obstacle)
            if activeGoal?.kind == .corridorDirection { activeGoal = nil }
        }

        // 3. Inside-room exit finding (room -> exit door / side aisle) OR seeking "门口".
        // Doors are ALWAYS reported BEFORE generic room chairs/desks so we never steer the user away from the door!
        if journey.requiresExit || journey.searchTarget.isClassroomDoor {
            if fact.doorStatus == .openWalkable && fact.doorRegion != .none {
                honestStopped = false
                activeSweep = nil
                if fact.doorRegion != .center {
                    let isLeft = fact.doorRegion == .left
                    beginGuidedTurn(isLeft ? .left : .right, from: currentPose, targetDegrees: 32, stopDegrees: 20, label: "对准敞开的门", isAimingAtSighting: true)
                    return emit(OfflineCue(kind: .turn, text: "\(stagePrefix)\(fact.doorRegion.labelZh)有一扇敞开的门，请原地慢慢向\(isLeft ? "左" : "右")转正对门口，到位我会叫停。", haptic: "guidance"), at: currentPose.time, cooldown: 3.5)
                }
                if fact.obstacle == .chairOrFurniture && (fact.obstacleRegion == .center || fact.obstacleRegion == .none),
                   fact.passableAisle == .left || fact.passableAisle == .right {
                    let isLeft = fact.passableAisle == .left
                    beginGuidedTurn(isLeft ? .left : .right, from: currentPose, targetDegrees: 32, stopDegrees: 20, label: "绕开桌椅去门口", isAimingAtSighting: true)
                    return emit(OfflineCue(kind: .turn, text: "\(stagePrefix)正前方有敞开的门，但中间有桌椅挡路，\(fact.passableAisle.labelZh)有空出过道，请先原地向\(isLeft ? "左" : "右")转绕开，到位我会叫停。", haptic: "warning"), at: currentPose.time, cooldown: 3.5)
                }
                if journey.searchTarget.isClassroomDoor && fact.environment == .doorwayThreshold {
                    journey.reachedWaypoint(.door)
                    arrivalHoldPose = currentPose
                    return emit(OfflineCue(kind: .verifyArrival, text: "已到达敞开的门口，请停步！点屏幕确认按钮即可结束导航。", interrupt: true, haptic: "arrival"), at: currentPose.time, cooldown: 4.0)
                }
                let goal = ActiveGoal(heading: currentPose.heading, kind: .exitDoor, label: "敞开的出口门", setAt: currentPose)
                activeGoal = goal
                return evaluateStepOrTurn(at: currentPose, goal: goal, scene: fact, scenePose: capturePose, reasonPrefix: stagePrefix)
            }
            if (fact.doorStatus == .closedDoor || fact.doorStatus == .glassDoor) && fact.doorRegion != .none {
                honestStopped = false
                activeSweep = nil
                let doorKind = fact.doorStatus == .glassDoor ? "玻璃门" : "关着的门"
                if fact.doorRegion != .center {
                    let isLeft = fact.doorRegion == .left
                    beginGuidedTurn(isLeft ? .left : .right, from: currentPose, targetDegrees: 32, stopDegrees: 20, label: "对准\(doorKind)", isAimingAtSighting: true)
                    return emit(OfflineCue(kind: .turn, text: "\(stagePrefix)\(fact.doorRegion.labelZh)有一扇\(doorKind)，请原地慢慢向\(isLeft ? "左" : "右")转正对门口，到位我会叫停。", haptic: "guidance"), at: currentPose.time, cooldown: 3.5)
                }
                // Centered closed/glass door: check whether already at arm's reach OR clear floor ahead to approach!
                let nearMeters = stepGate.nearestCenterMeters(at: currentPose)
                let alreadyClose = fact.environment == .doorwayThreshold || (nearMeters != nil && nearMeters! <= 1.25)
                if alreadyClose {
                    journey.reachedWaypoint(.door)
                    if journey.searchTarget.isClassroomDoor { arrivalHoldPose = currentPose }
                    let arriveHint = journey.searchTarget.isClassroomDoor ? "，点屏幕确认按钮即可结束导航" : "并开门走出房间"
                    return emit(OfflineCue(kind: .verifyArrival, text: "\(stagePrefix)已经接近正前方的\(doorKind)，请停步不要撞门，用白杖或轻伸手确认门把手\(arriveHint)。", interrupt: true, haptic: "warning"), at: currentPose.time, cooldown: 4.0)
                }
                if fact.passableAisle == .center && fact.obstacle == .none && !fact.stepsVisible && !fact.hasClosureOrWarning {
                    let goal = ActiveGoal(heading: currentPose.heading, kind: .closedExitDoor, label: "靠近\(doorKind)", setAt: currentPose)
                    activeGoal = goal
                    if let stepCue = evaluateStepOrTurn(at: currentPose, goal: goal, scene: fact, scenePose: capturePose, reasonPrefix: "\(stagePrefix)正前方是一扇\(doorKind)，") {
                        return stepCue
                    }
                    // NearField hasn't accumulated 2 post-barrier frames yet (~0.2s): tell user we're confirming step!
                    return emit(OfflineCue(kind: .inspect, text: "\(stagePrefix)正前方是一扇\(doorKind)，请先站稳保持朝向，我确认脚前安全后马上带您靠近。"), at: currentPose.time, cooldown: 3.5)
                }
                let chairNote = fact.obstacle == .chairOrFurniture ? "前方有桌椅挡在门前，请勿直接往前走。" : ""
                return emit(OfflineCue(kind: .inspect, text: "\(stagePrefix)正前方是一扇\(doorKind)，请勿直接向前撞门。\(chairNote)若已在门边可用白杖探门把手，或原地慢慢转身找敞开的出口。", haptic: "warning"), at: currentPose.time, cooldown: 4.5)
            }
            if fact.obstacle == .chairOrFurniture && (fact.obstacleRegion == .center || fact.obstacleRegion == .none),
               fact.passableAisle == .left || fact.passableAisle == .right {
                _ = stepGate.invalidate(at: currentPose.time, reason: .obstacle)
                honestStopped = false
                activeSweep = nil
                let isLeft = fact.passableAisle == .left
                beginGuidedTurn(isLeft ? .left : .right, from: currentPose, targetDegrees: 32, stopDegrees: 20, label: "绕开桌椅", isAimingAtSighting: true)
                return emit(OfflineCue(kind: .turn, text: "\(stagePrefix)正前方有桌椅挡路，\(fact.passableAisle.labelZh)有空出的过道，请原地慢慢向\(isLeft ? "左" : "右")转，到位我会叫停。", haptic: "warning"), at: currentPose.time, cooldown: 4.0)
            }
            if fact.passableAisle != .none {
                honestStopped = false
                activeSweep = nil
                if fact.passableAisle != .center {
                    let isLeft = fact.passableAisle == .left
                    beginGuidedTurn(isLeft ? .left : .right, from: currentPose, targetDegrees: 32, stopDegrees: 20, label: "室内过道", isAimingAtSighting: true)
                    return emit(OfflineCue(kind: .turn, text: "\(stagePrefix)还没扫到门，\(fact.passableAisle.labelZh)有可走过道，请先原地慢慢向\(isLeft ? "左" : "右")转，到位我会叫停。", haptic: "guidance"), at: currentPose.time, cooldown: 3.5)
                }
                let goal = ActiveGoal(heading: currentPose.heading, kind: .exitAisle, label: "室内过道", setAt: currentPose)
                activeGoal = goal
                return evaluateStepOrTurn(at: currentPose, goal: goal, scene: fact, scenePose: capturePose, reasonPrefix: stagePrefix)
            }
            station.recordObservation(fact, at: currentPose, hadReadableRouteClue: false)
            return guideNextScanOrHonestStop(fact: fact, at: currentPose, prefix: stagePrefix)
        }

        // 4. Corridor / public-space wayfinding (ICON & SIGN-FIRST priority!).
        // 4.0 First-class visual pictogram / icon & arrow interpretation (restroom men/women/accessible,
        // elevator, exit, stairs + arrow pictograms — works even when signs have ZERO text!).
        if let iconCue = evaluateVisualSignIcon(fact, at: capturePose, currentPose: currentPose, stagePrefix: stagePrefix) {
            return iconCue
        }

        // 4A. Visible sign / directory / floor overview relevant to the target that OCR hasn't decoded yet -> align & cautiously approach!
        let signRelevantToTarget: Bool = {
            if fact.signIcon == .none { return fact.signKind != .none && fact.signKind != .warningOrNotice }
            switch fact.signIcon {
            case .directionalBoard, .directoryOrMap, .unreadable: return true
            case .roomPlaque: return isSeekingRoomNumber
            default: return relevantSweepIconLabel(fact.signIcon) != nil
            }
        }()
        let corridorBendAhead = fact.environment == .corridorOrLobby
            && (fact.corridorLayout == .turnLeft || fact.corridorLayout == .turnRight)
            && fact.passableAisle != .center
            && !hasActionableVisualIcon(fact)
        let undecodedVisibleSign = signRelevantToTarget && !corridorBendAhead && fact.signKind != .none && fact.signKind != .warningOrNotice
            && (currentPose.time - lastDecodedSignAt > 3.5)
        if !alreadyProcessedBoardOrSign(at: currentPose),
           !corridorBendAhead,
           activeGoal?.kind != .targetPlaque,
           currentPose.time - lastMentionAt >= 10.0,
           ((fact.hasVisibleUnreadableSign && signRelevantToTarget) || undecodedVisibleSign),
           fact.signRegion != .none {
            let wasSweeping = activeSweep != nil
            honestStopped = false
            activeSweep = nil
            if walkingCorridor { _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged) }
            let signLabel: String = fact.signIcon != .none ? fact.signIcon.labelZh : {
                switch fact.signKind {
                case .doorPlaque: return "房间门牌"
                case .directionalSign: return "方向路牌"
                case .directoryOrMap: return "楼层概览或目录牌"
                default: return "标牌"
                }
            }()
            if wasSweeping {
                // Never issue `advanceStep` right out of a 360° sweep (prevents sweep-vs-walk conflict!).
                activeGoal = nil
                needsFreshScene = true
                if fact.signRegion != .center {
                    let isLeft = fact.signRegion == .left
                    beginGuidedTurn(isLeft ? .left : .right, from: currentPose, targetDegrees: 24, stopDegrees: 14, label: "对准\(signLabel)", isAimingAtSighting: true)
                    return emit(OfflineCue(kind: .turn, text: "停！向\(isLeft ? "左" : "右")微调，\(fact.signRegion.labelZh)有\(signLabel)，到位叫停。", interrupt: true, haptic: "arrival"), at: currentPose.time, cooldown: 3.5)
                }
                return emit(OfflineCue(kind: .inspect, text: "停！前方有\(signLabel)，稳住识别。", interrupt: true, haptic: "arrival"), at: currentPose.time, cooldown: 3.5)
            }
            if fact.signRegion != .center {
                let isLeft = fact.signRegion == .left
                beginGuidedTurn(isLeft ? .left : .right, from: currentPose, targetDegrees: 28, stopDegrees: 16, label: "对准\(signLabel)", isAimingAtSighting: true)
                return emit(OfflineCue(kind: .turn, text: "向\(isLeft ? "左" : "右")微调，\(fact.signRegion.labelZh)有\(signLabel)，到位叫停。", haptic: nil), at: currentPose.time, cooldown: 3.5)
            }
            // Sign is centered but still too far to read: allow up to 2 cautious checked approach steps.
            if station.signApproachSteps < 2 && fact.confirmsClearCenterAhead {
                let goal = ActiveGoal(heading: currentPose.heading, kind: .unreadableSign, label: "靠近读\(signLabel)", setAt: currentPose)
                activeGoal = goal
                if let stepCue = evaluateStepOrTurn(at: currentPose, goal: goal, scene: fact, scenePose: capturePose, reasonPrefix: "前方\(signLabel)较远，") {
                    return stepCue
                }
                // `stepBarrier` may have just reset from `walkingCorridor` invalidation (~0.36s until 2 NearField frames arrive).
                return emit(OfflineCue(kind: .inspect, text: "前方有\(signLabel)，站稳准备靠近读。", haptic: "guidance"), at: currentPose.time, cooldown: 3.5)
            }
            // Centered unread directional board / directory on a wall ahead: hold steady for high-res TargetSignReadout
            // instead of walking into the wall or prematurely abandoning it!
            if (fact.signIcon == .directionalBoard || fact.signIcon == .directoryOrMap) && !fact.confirmsClearCenterAhead {
                pendingBoardReadout = (currentPose.heading, currentPose.position, currentPose.time + 6.5)
                needsTargetSignCheck = true
                activeGoal = nil
                return emit(OfflineCue(kind: .inspect, text: "停！正前方有\(signLabel)，稳住读牌。", interrupt: true, haptic: "arrival"), at: currentPose.time, cooldown: 3.5)
            }
            station.recordObservation(fact, at: currentPose, hadReadableRouteClue: false)
            if station.signApproachSteps >= 2 || station.isExhausted {
                return deliverHonestStop(at: currentPose)
            }
            return emit(OfflineCue(kind: .inspect, text: "前方\(signLabel)较模糊，请抬平手机再试。"), at: currentPose.time, cooldown: 4.0)
        }

        // 4B. Blocking furniture/obstacle in corridor with a clear side aisle -> guided detour turn (never ping-pong!).
        if obstacleDetour == nil, fact.obstacle != .none && (fact.obstacleRegion == .center || fact.obstacleRegion == .none) {
            _ = stepGate.invalidate(at: currentPose.time, reason: .obstacle)
            let what = fact.obstacle == .chairOrFurniture ? "桌椅障碍" : "障碍物"
            if fact.passableAisle == .left || fact.passableAisle == .right {
                let isLeft = fact.passableAisle == .left
                honestStopped = false
                activeSweep = nil
                beginGuidedTurn(isLeft ? .left : .right, from: currentPose, targetDegrees: 32, stopDegrees: 20, label: "绕开\(what)", isAimingAtSighting: true)
                return emit(OfflineCue(kind: .turn, text: "停！向\(isLeft ? "左" : "右")转绕过\(what)，到位叫停。", haptic: "warning"), at: currentPose.time, cooldown: 4.0)
            }
        }

        // 4C. Unmarked fork / junction without a specific sign/room goal:
        // If spotted EARLY while walking down a corridor (wall/junction is still > 2.60m ahead!),
        // anchor a 3D world-space floor STOP LINE at the junction center (`min(wall - 1.15, 2.8m)`) so the user sees
        // the red/white floor stop bar approaching ahead, and stops cleanly right AT the junction to observe!
        if fact.corridorLayout == .forkOrJunction && (activeGoal == nil || activeGoal?.kind == .corridorDirection) {
            if walkingCorridor,
               stepGate.latestFrontBlockingPlaneMeters == nil,
               let wallDist = stepGate.latestApproachingWallMeters, wallDist > 2.65,
               !hasScannedJunctionNear(currentPose) {
                let rad = (stepGate.activePermit?.targetHeading ?? currentPose.heading) * .pi / 180.0
                let fwd = V3(sin(rad), 0, -cos(rad))
                let stopAhead = max(1.35, min(4.2, wallDist - 1.15))
                let jPos = currentPose.position + fwd * stopAhead
                upcomingJunctionStopPos = (jPos, currentPose.time)
                log(currentPose.time, "junction.stopLineAnchored", "ahead=\(String(format: "%.2f", stopAhead))")
                return emit(OfflineCue(kind: .status, text: "前方路口，慢走准备停步观察。", interrupt: false, haptic: nil), at: currentPose.time, cooldown: 5.0)
            }
            upcomingJunctionStopPos = nil
            _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
            activeGoal = nil
            if (initialDepartureClueScan || proactiveClueHunting) && !seekingDoor && !hasScannedJunctionNear(currentPose) {
                needsInitialClueSweep = false
                recordJunctionScan(at: currentPose)
                lastCluePose = currentPose
                lastProactiveSweepAt = currentPose.time
                startSweepIfNeeded(at: currentPose, lookingFor: "路牌、目录或门牌", mode: .clueFirst)
                log(currentPose.time, "sweep.junctionClueHunt", "layout=forkOrJunction")
                return emit(OfflineCue(kind: .inspect, text: "停！前方路口，顺时针慢转一圈观察。", interrupt: true, haptic: walkingCorridor ? "warning" : nil), at: currentPose.time, cooldown: 3.5, force: walkingCorridor)
            }
            if let sweep = activeSweep, sweep.mode == .clueFirst {
                station.recordObservation(fact, at: currentPose, hadReadableRouteClue: false)
                if sweep.completedFullCircle {
                    return finishClueFirstSweep(sweep, at: currentPose)
                }
                return nil
            }
            activeSweep = nil
            station.recordObservation(fact, at: currentPose, hadReadableRouteClue: false)
            if station.isExhausted {
                return deliverHonestStop(at: currentPose)
            }
            if let next = station.nextUnscannedDirection(from: currentPose.heading) {
                let dir: TurnDirection = abs(next.angle) >= 135 ? .around : (next.angle < 0 ? .left : .right)
                let targetDeg = abs(next.angle)
                beginGuidedTurn(dir, from: currentPose, targetDegrees: targetDeg, stopDegrees: max(22, targetDeg - 18), label: "岔路口找路牌", isAimingAtSighting: false)
                return emit(OfflineCue(kind: .inspect, text: "停！岔路口，\(next.instructionZh)找路牌，到位叫停。", interrupt: walkingCorridor, haptic: walkingCorridor ? "warning" : nil), at: currentPose.time, cooldown: 4.0)
            }
            return deliverHonestStop(at: currentPose)
        }

        // 4C-bis. Explicit corridor bend / corner / T-junction (`turnLeft` / `turnRight`):
        // Whenever arriving at an unverified junction/corner without a prior directional sign command for this spot,
        // STOP and run a full 360° `.clueFirst` scan FIRST so signs/plaques on OTHER branches (e.g. `Male` 90° right vs
        // skybridge 90° left in `150341`) are never missed! Remember the bend heading only as post-360° fallback.
        if (activeGoal == nil || activeGoal?.kind == .corridorDirection),
           fact.environment == .corridorOrLobby,
           (fact.corridorLayout == .turnLeft || fact.corridorLayout == .turnRight),
           !restrictionBlocks(currentPose),
           !hasActionableVisualIcon(fact) {
            let bendOffset: Double = fact.corridorLayout == .turnLeft ? -80 : 80
            let bendHeading = turnAngle(currentPose.heading + bendOffset)
            if let sweep = activeSweep, sweep.mode == .clueFirst {
                // During a 360° sweep, NEVER fabricate a guessed `±80°` corridor from `turnLeft`/`turnRight`
                // (e.g. a doorframe edge `145702_044.jpg` whose real hallway is 15° left, not -80° into closed door SC238!).
                // Wait for actual centered `straightCorridor` frames as the user spins past the true opening!
                if sweep.completedFullCircle {
                    return finishClueFirstSweep(activeSweep ?? sweep, at: currentPose)
                }
                return nil
            }
            if (initialDepartureClueScan || proactiveClueHunting)
                && !seekingDoor
                && !hasScannedJunctionNear(currentPose)
                && !hasRecentSignDirection(near: currentPose) {
                let wasDeparture = needsInitialClueSweep && lastCluePose == nil && !walkingCorridor
                needsInitialClueSweep = false
                recordJunctionScan(at: currentPose)
                lastCluePose = currentPose
                lastProactiveSweepAt = currentPose.time
                _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
                activeGoal = nil
                startSweepIfNeeded(at: currentPose, lookingFor: "路牌、目录或门牌", mode: .clueFirst,
                                   fallbackCorridorHeading: bendHeading)
                if wasDeparture {
                    log(currentPose.time, "sweep.departureClueHunt", "fallbackBend=\(fact.corridorLayout.rawValue)")
                    return emit(OfflineCue(kind: .inspect, text: "顺时针慢转一圈，主动寻找四周的路牌。", interrupt: true, haptic: nil), at: currentPose.time, cooldown: 3.5)
                }
                log(currentPose.time, "sweep.junctionClueHunt", "fallbackBend=\(fact.corridorLayout.rawValue)")
                return emit(OfflineCue(kind: .inspect, text: "停！已到路口，顺时针慢转一圈找路牌。", interrupt: true, haptic: walkingCorridor ? "warning" : nil), at: currentPose.time, cooldown: 3.5, force: walkingCorridor)
            }
            _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
            activeGoal = nil
            activeSweep = nil
            honestStopped = false
            let isLeft = fact.corridorLayout == .turnLeft
            beginGuidedTurn(isLeft ? .left : .right, from: currentPose,
                            targetDegrees: 80,
                            stopDegrees: 62,
                            label: isLeft ? "左侧走廊" : "右侧走廊",
                            setsCorridorGoalOnFinish: true, isAimingAtSighting: true)
            let stopWord = walkingCorridor ? "停步，" : ""
            return emit(OfflineCue(kind: .turn, text: "前方走廊向\(isLeft ? "左" : "右")拐，\(stopWord)请原地向\(isLeft ? "左" : "右")转，到位叫停。", interrupt: walkingCorridor, haptic: "guidance"), at: currentPose.time, cooldown: 4.0)
        }

        // 4D. Continue following an existing directional goal if aligned, otherwise align cleanly.
        if let goal = activeGoal,
           goal.kind == .corridorDirection,
           abs(turnAngle(goal.heading - currentPose.heading)) <= 26,
           abs(turnAngle(goal.heading - capturePose.heading)) <= 26,
           !fact.confirmsClearCenterAhead {
            activeGoal = nil
        }
        if let goal = activeGoal {
            activeSweep = nil
            if abs(turnAngle(goal.heading - currentPose.heading)) <= 26 {
                return evaluateStepOrTurn(at: currentPose, goal: goal, scene: fact, scenePose: capturePose)
            }
            let diff = turnAngle(goal.heading - currentPose.heading)
            let dir: TurnDirection = abs(diff) >= 135 ? .around : (diff < 0 ? .left : .right)
            let targetDeg = abs(diff)
            beginGuidedTurn(dir, from: currentPose, targetDegrees: targetDeg, stopDegrees: max(20, targetDeg - 16), label: goal.label, setsCorridorGoalOnFinish: goal.kind == .corridorDirection, isAimingAtSighting: true)
            let turnWords = dir == .around ? "掉头向后转" : (dir == .left ? "向左转" : "向右转")
            return emit(OfflineCue(kind: .turn, text: "请原地慢慢\(turnWords)，到位我会叫停。", haptic: "guidance"), at: currentPose.time, cooldown: 4.5)
        }

        // 4E. Single clear corridor ahead (not a fork, not blocked, not restricted, and no unhandled matching icon) -> smooth continuous walk!
        if fact.confirmsClearCenterAhead && fact.corridorLayout != .forkOrJunction
            && !restrictionBlocks(currentPose) && !hasActionableVisualIcon(fact) {
            let driftOffset: Double = fact.visualDrift == .aimedLeft ? 10 : (fact.visualDrift == .aimedRight ? -10 : 0)
            let alignedHeading = turnAngle(currentPose.heading + driftOffset)

            // Protected sweep modes: NEVER let a generic empty corridor prematurely abort a proactive 360° clue scan
            // (`clueFirst`) or an adjacent restroom-door scan (`targetEntranceOnly`)!
            if let sweep = activeSweep {
                if sweep.mode == .targetEntranceOnly
                    && sweep.cumulativeDegrees < 300
                    && currentPose.time - sweep.startedAt < 18.0 {
                    return nil
                }
                if sweep.mode == .clueFirst {
                    clearExcludedCorridorHeading(near: alignedHeading)
                    clearRestrictionHeading(near: alignedHeading)
                    activeSweep?.addCandidateCorridor(alignedHeading)
                    if !(activeSweep?.completedFullCircle ?? sweep.completedFullCircle) {
                        station.recordObservation(fact, at: currentPose, hadReadableRouteClue: false)
                        return nil
                    }
                    return finishClueFirstSweep(activeSweep ?? sweep, at: currentPose)
                }
            }

            // Initial Departure 360° Clue Scan (enabled on launch & explicit rescan) + optional Mid-Walk Clue Hunt:
            if initialDepartureClueScan && needsInitialClueSweep && !journey.requiresExit && !journey.searchTarget.isClassroomDoor {
                needsInitialClueSweep = false
                recordJunctionScan(at: currentPose)
                lastCluePose = currentPose
                lastProactiveSweepAt = currentPose.time
                _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
                activeGoal = nil
                startSweepIfNeeded(at: currentPose, lookingFor: "路牌、目录或门牌", mode: .clueFirst, fallbackCorridorHeading: alignedHeading)
                log(currentPose.time, "sweep.departureClueHunt", "fallbackHeading=\(Int(alignedHeading.rounded()))")
                return emit(OfflineCue(kind: .inspect, text: "顺时针慢转一圈，主动寻找四周的路牌。", interrupt: true, haptic: nil), at: currentPose.time, cooldown: 3.5)
            }
            if proactiveClueHunting && !journey.requiresExit && !journey.searchTarget.isClassroomDoor {
                if lastCluePose == nil { lastCluePose = currentPose }
                if let anchor = lastCluePose, anchor.id.sameWorld(currentPose.id),
                   currentPose.position.groundDistance(anchor.position) >= 14.0,
                   currentPose.time - lastProactiveSweepAt >= 26.0 {
                    _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
                    activeGoal = nil
                    recordJunctionScan(at: currentPose)
                    lastCluePose = currentPose
                    lastProactiveSweepAt = currentPose.time
                    startSweepIfNeeded(at: currentPose, lookingFor: "路牌、门牌或岔口标识", mode: .clueFirst, fallbackCorridorHeading: alignedHeading)
                    log(currentPose.time, "sweep.midWalkClueHunt", "dist=\(String(format: "%.1f", currentPose.position.groundDistance(anchor.position)))")
                    return emit(OfflineCue(kind: .inspect, text: "停！顺时针慢转一圈找路牌。", interrupt: true, haptic: nil), at: currentPose.time, cooldown: 4.0)
                }
            }

            honestStopped = false
            activeSweep = nil
            let goal = ActiveGoal(heading: alignedHeading, kind: .corridorDirection, label: "沿走廊找标识", setAt: currentPose)
            activeGoal = goal
            noteCorridorTravel(heading: alignedHeading, at: currentPose)
            let driftPrefix: String = switch fact.visualDrift {
            case .aimedLeft: "向右微调，"
            case .aimedRight: "向左微调，"
            case .centered: ""
            }
            let sidePersonPrefix: String = {
                guard fact.obstacle == .person else { return "" }
                if fact.obstacleRegion == .left { return "靠右慢走，左侧有人，" }
                if fact.obstacleRegion == .right { return "靠左慢走，右侧有人，" }
                return ""
            }()
            var clearedStepsPrefix = ""
            if isInCautiousStepsZone(at: currentPose), !fact.stepsVisible,
               let prevStep = lastStepWarning,
               prevStep.pose.id.sameWorld(currentPose.id) {
                let stepDist = currentPose.position.groundDistance(prevStep.pose.position)
                if stepDist >= 1.6 {
                    cautiousStepsUntil = -.infinity
                    clearedStepsPrefix = "已走过台阶，"
                } else if currentPose.time - prevStep.time < 3.2 {
                    // Never contradict a fresh stairs caution 0.4s later with "前方走廊畅通，请向前走"!
                    return nil
                }
            }
            return evaluateStepOrTurn(at: currentPose, goal: goal, scene: fact, scenePose: capturePose, reasonPrefix: clearedStepsPrefix + sidePersonPrefix + driftPrefix)
        }

        // 4F. Visible passable side aisle (when layout is unclear) — NEVER fire on a close-up wall sign!
        let safeForSideCorridorTurn = fact.signKind == .none
            && fact.signIcon == .none
            && fact.environment == .corridorOrLobby
            && !restrictionBlocks(currentPose)
        if safeForSideCorridorTurn && (fact.passableAisle == .left || fact.passableAisle == .right) {
            _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
            let isLeft = fact.passableAisle == .left
            activeSweep = nil
            beginGuidedTurn(isLeft ? .left : .right, from: currentPose,
                            targetDegrees: 36,
                            stopDegrees: 22,
                            label: isLeft ? "左侧通道" : "右侧通道",
                            setsCorridorGoalOnFinish: true, isAimingAtSighting: true)
            return emit(OfflineCue(kind: .turn, text: "\(isLeft ? "左侧" : "右侧")有延续的通道，请原地慢慢向\(isLeft ? "左" : "右")转，到位我会叫停。", haptic: "guidance"), at: currentPose.time, cooldown: 4.0)
        }

        // 4G-pre. Post-Turn Corner Completion Rescue: if the user just finished a guided left/right corridor turn
        // slightly short (< 82° total) and is still facing the corner wall/jamb, check 3D ARKit `openDetourSide` FIRST!
        // NEVER blindly turn deeper into a solid wall jamb (`201456_200.jpg -> 208.jpg`) when the open corridor is on the OPPOSITE side!
        if !walkingCorridor,
           (fact.corridorLayout == .deadEndOrWall || fact.environment == .unclear),
           let recentTurn = lastCompletedCorridorTurn,
           currentPose.time - recentTurn.time <= 6.5,
           abs(turnAngle(currentPose.heading - recentTurn.originHeading)) < 82 {
            lastCompletedCorridorTurn = nil
            let openSide = stepGate.openDetourSide(at: currentPose)
            let chosenDir: TurnDirection = {
                if openSide == .left { return .left }
                if openSide == .right { return .right }
                return recentTurn.direction
            }()
            let isLeft = chosenDir == .left
            beginGuidedTurn(chosenDir, from: currentPose, targetDegrees: 26, stopDegrees: 16,
                            label: "补足转进走廊口", setsCorridorGoalOnFinish: true, isAimingAtSighting: true, forceOverride: true)
            return emit(OfflineCue(kind: .turn, text: "向\(isLeft ? "左" : "右")微调对准走廊口，到位叫停。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 2.0, force: true)
        }

        // 4G-jambDetour: Walking up to an asymmetric doorway jamb / pillar (`201456_181.jpg`, wall on right,
        // wide-open corridor immediately beside on left) -> sidestep around the jamb instead of spinning 360°!
        // Strictly require `fact.doorStatus == .none` so real dead-end closed doors (`124952` SD319 / `125606` SD373)
        // NEVER trigger a side detour into a fire hydrant or away from a junction!
        if walkingCorridor,
           obstacleDetour == nil,
           targetDoorApproach == nil,
           fact.corridorLayout == .deadEndOrWall,
           fact.doorStatus == .none,
           !fact.stepsVisible,
           !fact.hasClosureOrWarning {
            let openSide = stepGate.openDetourSide(at: currentPose)
            if openSide == .left || openSide == .right {
                return beginObstacleDetour(
                    side: openSide == .left ? .left : .right,
                    obstacleDist: stepGate.nearestCenterMeters(at: currentPose) ?? 0.9,
                    isGlass: false,
                    at: currentPose
                )
            }
        }

        // 4G-pre2. Deductive Door-Plaque-to-Corridor Turn: if the user just read a same-floor neighbor room plaque
        // right in front of them (e.g. standing facing door `FB319` while seeking `308`) and is facing the door/wall,
        // NEVER shout "没有线索" or spin into `honestStop`! Immediately turn 80° onto the corridor so walking 1–2 doors
        // reveals whether room numbers increase or decrease!
        if !walkingCorridor, pendingTurn == nil, activeSweep == nil,
           let sighting = lastNearbyPlaqueSighting,
           currentPose.id.sameWorld(sighting.pose.id),
           currentPose.time - sighting.time <= 8.0,
           currentPose.position.groundDistance(sighting.pose.position) <= 1.25,
           abs(turnAngle(currentPose.heading - sighting.pose.heading)) <= 36 {
            lastNearbyPlaqueSighting = nil
            station.noteReadableClue()
            honestStopped = false
            beginGuidedTurn(.left, from: currentPose, targetDegrees: 80, stopDegrees: 62,
                            label: "对准走廊核对房号增减", setsCorridorGoalOnFinish: true, isAimingAtSighting: true)
            return emit(OfflineCue(kind: .turn, text: "正对「\(sighting.code)」，请向左转对准走廊，到位叫停。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 2.5, force: true)
        }

        // 4G-guard: NEVER tell a blind user standing on or traversing stairs (or pitching phone down to check steps!)
        // to spin 360° "环绕四周" or shout "前方是墙面"!
        if isInCautiousStepsZone(at: currentPose) && fact.passableAisle == .none {
            return nil
        }
        if currentPose.pitchDown >= 34.0 && fact.environment == .unclear && fact.passableAisle == .none && activeSweep == nil {
            return emit(OfflineCue(kind: .inspect, text: "手机有点朝下了，请平举朝前。"), at: currentPose.time, cooldown: 4.5)
        }

        // 4G-boardGuard: While waiting for high-res `readTargetSign` to decode a wall-mounted directional board right
        // in front of the user (`130912_016.jpg`), NEVER let `deadEndOrWall` turn the user away from the sign!
        if isAwaitingBoardReadout(at: currentPose) && pendingTurn == nil && activeSweep == nil {
            needsTargetSignCheck = true
            return nil
        }

        // 4G. No usable clue in this direction (closed door, blank wall, lockers, dead end) -> guide 360° "环绕四周" or honest stop!
        station.recordObservation(fact, at: currentPose, hadReadableRouteClue: false)
        return guideNextScanOrHonestStop(fact: fact, at: currentPose, prefix: stagePrefix, urgentStop: walkingCorridor && fact.blocksCenterForward)
    }

    private mutating func handleNearbyRoomClue(_ nearby: String, at pose: FramePose, nowPose: FramePose) -> OfflineCue? {
        honestStopped = false
        station.resetSignApproach()
        station.noteReadableClue()

        if inferredBuildingPrefix == nil, let p = SignParser.roomParts(nearby)?.prefix, !p.isEmpty, SignParser.isPlausibleBuildingPrefix(p) {
            inferredBuildingPrefix = p
            log(nowPose.time, "reason.prefix", "inferred=\(p) from=\(nearby)")
        }

        if case .room(let targetCode) = journey.searchTarget {
            let nearbyBlock = SignParser.buildingBlock(forRoom: nearby)
            let targetBlock = SignParser.buildingBlock(forRoom: targetCode)
            if let nb = nearbyBlock, let tb = targetBlock, !SignParser.compatibleRoomPrefix(nb, tb, allowUnprefixed: false) {
                if announcedWrongBlock != nb {
                    announcedWrongBlock = nb
                    log(nowPose.time, "sign.crossBlock", "at=\(nb) target=\(tb) room=\(nearby)")
                    return emit(OfflineCue(kind: .routeClue, text: "继续直走，刚过\(nearby)在\(nb)区，目标在\(tb)区。", haptic: nil), at: nowPose.time, cooldown: 5.0)
                }
            } else if let nearbyFloor = SignParser.inferredFloor(forRoom: nearby),
                      let transferCue = updateFloorAndCheckTransfer(nearbyFloor, authoritative: false, sourceLabel: "附近门牌「\(nearby)」", at: nowPose) {
                return transferCue
            }
        }

        let verdict = roomTrail.record(nearby, at: pose, for: journey.searchTarget)
        log(nowPose.time, "sign.nearbyRoom", "room=\(nearby) verdict=\(verdict)")
        let deltaRooms: Int? = {
            guard case .room(let targetCode) = journey.searchTarget,
                  let tp = SignParser.roomParts(targetCode),
                  let np = SignParser.roomParts(nearby) else { return nil }
            return abs(np.number - tp.number)
        }()

        switch verdict {
        case .movingAway(_, let curr, _):
            lastNearbyPlaqueSighting = nil
            beginGuidedTurn(.around, from: nowPose, targetDegrees: 170, stopDegrees: 145, label: "房号远离，掉头", setsCorridorGoalOnFinish: true, isAimingAtSighting: false, forceOverride: true)
            return emit(OfflineCue(kind: .routeClue, text: "停！到了「\(curr)」，方向反了，请原地掉头，到位叫停。", interrupt: true, haptic: "warning"), at: nowPose.time, cooldown: 3.5)
        case .overshot(_, let curr, _):
            lastNearbyPlaqueSighting = nil
            beginGuidedTurn(.around, from: nowPose, targetDegrees: 170, stopDegrees: 145, label: "已走过，掉头", setsCorridorGoalOnFinish: true, isAimingAtSighting: false, forceOverride: true)
            return emit(OfflineCue(kind: .routeClue, text: "停！到了「\(curr)」，已走过「\(destinationText)」，请原地掉头，到位叫停。", interrupt: true, haptic: "warning"), at: nowPose.time, cooldown: 3.5)
        case .approaching(_, let curr):
            lastNearbyPlaqueSighting = nil
            activeGoal = ActiveGoal(heading: nowPose.heading, kind: .corridorDirection, label: "方向靠近目标", setAt: nowPose)
            let diffHint = deltaRooms.map { "，差\($0)号" } ?? ""
            return emit(OfflineCue(kind: .routeClue, text: "到了「\(curr)」，正在靠近「\(destinationText)」\(diffHint)，请直走。", haptic: "guidance"), at: nowPose.time, cooldown: 3.8)
        case .firstReference(let curr):
            let diffHint = deltaRooms.map { "（差\($0)号）" } ?? ""
            // During a `.clueFirst` 360° scan, log & announce the first nearby reference room WITHOUT killing the sweep!
            if activeSweep?.mode == .clueFirst {
                lastNearbyPlaqueSighting = (curr, nowPose, nowPose.time)
                return emit(OfflineCue(kind: .routeClue, text: "读到「\(curr)」\(diffHint)，请继续慢转扫完一圈找走廊方向。", interrupt: false, haptic: "guidance"), at: nowPose.time, cooldown: 4.5)
            }
            let facingWallOrDoor = latestScene.map {
                nowPose.time - $0.pose.time <= 6.0 && abs(turnAngle(nowPose.heading - $0.pose.heading)) <= 32 && !$0.fact.confirmsClearCenterAhead
            } ?? false
            if facingWallOrDoor && stepGate.activePermit == nil && pendingTurn == nil {
                lastNearbyPlaqueSighting = nil
                beginGuidedTurn(.left, from: nowPose, targetDegrees: 80, stopDegrees: 62,
                                label: "对准走廊核对房号增减", setsCorridorGoalOnFinish: true, isAimingAtSighting: true)
                return emit(OfflineCue(kind: .turn, text: "读到「\(curr)」\(diffHint)，请向左转对准走廊，到位叫停。", interrupt: false, haptic: "guidance"), at: nowPose.time, cooldown: 3.5)
            }
            lastNearbyPlaqueSighting = (curr, nowPose, nowPose.time)
            return emit(OfflineCue(kind: .routeClue, text: "读到「\(curr)」\(diffHint)，请沿走廊走判方向。", interrupt: false, haptic: "guidance"), at: nowPose.time, cooldown: 4.0)
        case .none:
            return nil
        }
    }

    private var isSeekingRoomNumber: Bool {
        if case .room = journey.searchTarget { return true }
        return false
    }

    private func relevantSweepIconLabel(_ icon: SignIconKind) -> String? {
        if isSeekingFloorTransfer {
            switch icon {
            case .elevator, .stairs: return icon.labelZh + "标识"
            case .directionalBoard, .directoryOrMap: return icon.labelZh
            default: return nil
            }
        }
        switch journey.searchTarget {
        case .facility(let facility):
            switch (facility, icon) {
            case (.mensRestroom, .restroomMen), (.mensRestroom, .restroomBoth),
                 (.womensRestroom, .restroomWomen), (.womensRestroom, .restroomBoth),
                 (.accessibleRestroom, .restroomAccessible), (.accessibleRestroom, .restroomBoth),
                 (.restroom, .restroomMen), (.restroom, .restroomWomen), (.restroom, .restroomBoth), (.restroom, .restroomAccessible),
                 (.lift, .elevator), (.stairs, .stairs), (.exit, .exitSign):
                return icon.labelZh + "标识"
            case (_, .directionalBoard), (_, .directoryOrMap):
                return icon.labelZh
            default:
                return nil
            }
        case .room:
            switch icon {
            case .roomPlaque, .directionalBoard, .directoryOrMap: return icon.labelZh
            default: return nil
            }
        case .named:
            switch icon {
            case .directionalBoard, .directoryOrMap, .roomPlaque: return icon.labelZh
            default: return nil
            }
        }
    }

    private func hasActionableVisualIcon(_ fact: OfflineSceneFact) -> Bool {
        guard fact.signIcon != .none else { return false }
        if isSeekingFloorTransfer {
            return fact.signIcon == .elevator || fact.signIcon == .stairs
        }
        guard case .facility(let wanted) = journey.searchTarget else { return false }
        switch (wanted, fact.signIcon) {
        case (.mensRestroom, .restroomMen), (.mensRestroom, .restroomWomen), (.mensRestroom, .restroomBoth),
             (.womensRestroom, .restroomWomen), (.womensRestroom, .restroomMen), (.womensRestroom, .restroomBoth),
             (.accessibleRestroom, .restroomAccessible), (.accessibleRestroom, .restroomBoth),
             (.restroom, .restroomMen), (.restroom, .restroomWomen), (.restroom, .restroomBoth), (.restroom, .restroomAccessible),
             (.lift, .elevator), (.stairs, .stairs), (.exit, .exitSign):
            return true
        default:
            return false
        }
    }

    /// Interpret visual facility pictograms & sign arrows directly from VLM pixels (even with ZERO text!).
    /// Explicitly distinguishes Men's / Women's / Accessible restrooms and follows visual arrow pictograms.
    private mutating func evaluateVisualSignIcon(_ fact: OfflineSceneFact, at capturePose: FramePose,
                                                 currentPose: FramePose, stagePrefix: String) -> OfflineCue? {
        guard fact.signReadable != .tooFarOrAngled, hasActionableVisualIcon(fact) else { return nil }
        if isSeekingFloorTransfer && (fact.signIcon == .elevator || fact.signIcon == .stairs) && fact.signArrow == nil {
            return enterTransferArrival(via: fact.signIcon == .stairs ? "楼梯" : "电梯", at: currentPose)
        }
        guard case .facility(let wanted) = journey.searchTarget else { return nil }

        let icon = fact.signIcon
        let hasArrow = fact.signArrow != nil || fact.signArrowBothSides
        markClueFound(at: currentPose)
        activeSweep = nil

        // 1. Wrong-gender restroom entrance protection (deduplicated within 12s/3m/45°)!
        if !hasArrow {
            if (wanted == .mensRestroom && icon == .restroomWomen) || (wanted == .womensRestroom && icon == .restroomMen) {
                let recentlyAlertedHere: Bool = {
                    guard let prev = lastWrongGenderAlert else { return false }
                    return currentPose.time - prev.time < 12.0
                        && prev.pose.id.sameWorld(currentPose.id)
                        && prev.pose.position.groundDistance(currentPose.position) < 3.0
                        && abs(turnAngle(prev.pose.heading - currentPose.heading)) < 45.0
                }()
                if recentlyAlertedHere { return nil }
                lastWrongGenderAlert = (currentPose, currentPose.time)
                _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
                if activeSweep == nil {
                    startSweepIfNeeded(at: currentPose, lookingFor: wanted.rawValue, mode: .targetEntranceOnly)
                }
                let sawZh = icon == .restroomWomen ? "女洗手间" : "男洗手间"
                log(currentPose.time, "icon.wrongGender", "wanted=\(wanted.rawValue) saw=\(sawZh)")
                return emit(OfflineCue(kind: .routeClue, text: "停！慢转找「\(wanted.rawValue)」，眼前是\(sawZh)。", interrupt: true, haptic: "warning"), at: currentPose.time, cooldown: 4.5)
            }
        }

        // 2. Directional pictogram sign with visual arrow (e.g. 🚹🚺 ← / 🛗 → / 出口 ↑)!
        if fact.signArrowBothSides {
            _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
            startSweepIfNeeded(at: currentPose, lookingFor: wanted.rawValue)
            log(currentPose.time, "icon.arrowBoth", "icon=\(icon.rawValue)")
            return emit(OfflineCue(kind: .routeClue, text: "路牌「\(icon.labelZh)」指向两侧，请停步向一侧转身对准走廊。", haptic: "guidance"), at: currentPose.time, cooldown: 4.5)
        }
        if let arrow = fact.signArrow {
            log(currentPose.time, "icon.arrow", "icon=\(icon.rawValue) arrow=\(arrow.rawValue)")
            return applyDirectionalArrow(arrow, label: "「\(icon.labelZh)」", capturePose: capturePose, currentPose: currentPose, isIcon: true)
        }

        // 3. Entrance / door pictogram WITHOUT arrow (sign is right in front of the user!).
        if fact.signRegion == .left || fact.signRegion == .right {
            _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
            let isLeft = fact.signRegion == .left
            beginGuidedTurn(isLeft ? .left : .right, from: currentPose, targetDegrees: 28, stopDegrees: 16, label: "对准\(icon.labelZh)", isAimingAtSighting: true)
            return emit(OfflineCue(kind: .turn, text: "\(stagePrefix)\(fact.signRegion.labelZh)是\(icon.labelZh)标识，请原地慢慢向\(isLeft ? "左" : "右")转正对入口，到位我会叫停。", interrupt: true, haptic: "guidance"), at: currentPose.time, cooldown: 3.5)
        }

        // Shared men+women sign when user specifically asked for men's or women's -> tell them to distinguish doors!
        if icon == .restroomBoth && (wanted == .mensRestroom || wanted == .womensRestroom) {
            _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
            startSweepIfNeeded(at: currentPose, lookingFor: wanted.rawValue, mode: .targetEntranceOnly)
            log(currentPose.time, "icon.restroomBoth", "wanted=\(wanted.rawValue)")
            return emit(OfflineCue(kind: .routeClue, text: "停！左右慢转找「\(wanted.rawValue)」门牌，前面是男女总牌。", interrupt: true, haptic: nil), at: currentPose.time, cooldown: 4.5)
        }

        // Direct matching entrance plaque right in front!
        _ = stepGate.invalidate(at: currentPose.time, reason: .targetChanged)
        let isFarDownCorridor = fact.confirmsEmptyStraightCorridor && fact.doorStatus == .none
        if isFarDownCorridor {
            let goal = ActiveGoal(heading: currentPose.heading, kind: .targetPlaque, label: "靠近\(icon.labelZh)", setAt: currentPose)
            activeGoal = goal
            if let approachCue = evaluateStepOrTurn(at: currentPose, goal: goal, scene: fact, scenePose: capturePose, reasonPrefix: "正前方发现\(icon.labelZh)标识，") {
                return approachCue
            }
            return emit(OfflineCue(kind: .routeClue, text: "正前方发现\(icon.labelZh)标识，请先站稳保持朝向，我马上确认脚前安全后带您靠近。", haptic: "guidance"), at: currentPose.time, cooldown: 4.0)
        }

        // Arrived right in front of matching facility pictogram -> enter doorway threshold guidance & state exact door status!
        let extraNote = (icon == .restroomBoth && wanted == .restroom) ? "（男女洗手间入口）" : ""
        log(currentPose.time, "icon.arrived", "icon=\(icon.rawValue) target=\(wanted.rawValue)")
        return beginOrUpdateTargetDoorApproach(
            box: nil,
            entrance: .nearby(0),
            doorHint: fact.doorStatus,
            labelOverride: icon.labelZh + extraNote,
            capturePose: capturePose,
            nowPose: currentPose
        )
    }

    private mutating func evaluateStepOrTurn(at pose: FramePose, goal: ActiveGoal, scene: OfflineSceneFact,
                                             scenePose: FramePose, reasonPrefix: String = "",
                                             allowNonReadyCues: Bool = true) -> OfflineCue? {
        if honestStopped { return nil }
        let nearTargetDoorAnchor: Bool = {
            guard goal.kind == .targetPlaque, let approach = targetDoorApproach else { return false }
            return pose.position.groundDistance(approach.anchorWorldPos) <= 1.35
        }()
        let readiness = stepGate.readiness(
            at: pose,
            targetHeading: goal.heading,
            scene: scene,
            scenePose: scenePose,
            restricted: restrictionBlocks(pose),
            allowClosedDoorApproach: goal.kind == .closedExitDoor || nearTargetDoorAnchor,
            sceneReceivedAt: latestSceneReceivedAt
        )
        switch readiness {
        case .ready:
            let smoothDoorApproach = goal.kind == .targetPlaque
                && !scene.blocksCenterForward
                && (targetDoorApproach.map { pose.position.groundDistance($0.anchorWorldPos) > 1.55 } ?? false)
            let useContinuous = (goal.kind == .corridorDirection && scene.confirmsEmptyStraightCorridor)
                || goal.kind == .detourAroundObstacle
                || smoothDoorApproach
            let pace: OfflineStepPermit.Pace = useContinuous ? .continuousCorridor : .singleCautiousStep
            let lockHeading = (useContinuous && scene.visualDrift != .centered) ? goal.heading : pose.heading
            let permit = stepGate.issuePermit(at: pose, targetHeading: lockHeading, sceneTime: scenePose.time, pace: pace)
            if useContinuous && scene.visualDrift != .centered {
                stepGate.noteDriftAlertIssued(at: pose.time, currentYawDrift: turnAngle(pose.heading - lockHeading))
            }
            let caneNote = gaveCaneReminder ? "" : "配合白杖，"
            gaveCaneReminder = true
            let text: String
            switch goal.kind {
            case .exitDoor:
                text = "\(reasonPrefix)\(caneNote)朝敞开出口迈一小步。"
            case .closedExitDoor:
                text = "\(reasonPrefix)\(caneNote)向前迈一小步靠近门口。"
            case .unreadableSign:
                text = "\(reasonPrefix)\(caneNote)向前靠近一小步读标牌。"
            case .targetPlaque:
                text = "\(reasonPrefix)\(caneNote)向前靠近「\(destinationText)」。"
            case .detourAroundObstacle:
                text = "向前走绕过障碍。"
            default:
                if useContinuous {
                    text = reasonPrefix.isEmpty ? "向前走，前方走廊畅通。" : "\(reasonPrefix)向前走。"
                } else {
                    text = "\(reasonPrefix)\(caneNote)向前迈一小步。"
                }
            }
            return emit(OfflineCue(kind: .advanceStep, text: text, interrupt: false, haptic: nil, permitID: permit.id), at: pose.time, cooldown: 2.0)

        case .misaligned(let angle):
            guard allowNonReadyCues else { return nil }
            let dir: TurnDirection = abs(angle) >= 135 ? .around : (angle < 0 ? .left : .right)
            let targetDeg = abs(angle)
            beginGuidedTurn(dir, from: pose, targetDegrees: targetDeg, stopDegrees: max(20, targetDeg - 16), label: goal.label, setsCorridorGoalOnFinish: goal.kind == .corridorDirection, isAimingAtSighting: true)
            let turnWords = dir == .around ? "请原地掉头向后转，到位我会叫停。" : "请原地慢慢向\(dir == .left ? "左" : "右")转，到位我会叫停。"
            let prefix = goal.kind == .roomTrailTurnBack ? "方向相反，" : ""
            return emit(OfflineCue(kind: .turn, text: "\(prefix)\(turnWords)", haptic: "guidance"), at: pose.time, cooldown: 4.5)

        case .hazard(let hazard):
            if hazard == .drop {
                return ingestStepWarning(source: "stepGateDrop", at: pose)
            }
            if hazard == .obstacle && goal.kind == .closedExitDoor,
               let m = stepGate.nearestCenterMeters(at: pose), m <= 1.25 {
                activeGoal = nil
                journey.reachedWaypoint(.door)
                return emit(OfflineCue(kind: .verifyArrival, text: "停！已经接近正前方的门，轻探门把手。", interrupt: true, haptic: "warning"), at: pose.time, cooldown: 4.5)
            }
            guard allowNonReadyCues else { return nil }
            if hazard == .obstacle, let detour = obstacleDetour {
                if detour.stage == .turningOut || detour.stage == .rejoiningGoal || pendingTurn != nil {
                    return nil
                }
                if pose.time - detour.startedAt < 2.2 {
                    return nil
                }
                if !detour.triedLeft || !detour.triedRight {
                    let otherSide: TurnDirection = detour.triedLeft ? .right : .left
                    return beginObstacleDetour(
                        side: otherSide,
                        obstacleDist: stepGate.nearestCenterMeters(at: pose) ?? 0.9,
                        isGlass: detour.isGlassBarrier || scene.doorStatus == .glassDoor,
                        at: pose,
                        priorTriedLeft: detour.triedLeft,
                        priorTriedRight: detour.triedRight,
                        allowImmediateSideFlip: true
                    )
                }
                obstacleDetour = nil
                activeGoal = nil
                pendingTurn = nil
                if targetDoorApproach != nil {
                    return emit(OfflineCue(kind: .inspect, text: "轻探门框推开或绕过，前方就是「\(destinationText)」。", interrupt: false, haptic: "warning"), at: pose.time, cooldown: 5.5)
                }
                startSweepIfNeeded(at: pose, lookingFor: "路牌或通道", mode: .clueFirst)
                return emit(OfflineCue(kind: .inspect, text: "停！两侧受阻，顺时针慢转一圈找路牌。", interrupt: true, haptic: "warning"), at: pose.time, cooldown: 3.5, force: true)
            }
            if hazard == .obstacle && pendingTurn == nil && activeSweep == nil && obstacleDetour == nil && (targetDoorApproach != nil || goal.kind == .targetPlaque) {
                let targetRemDist = targetDoorApproach.map { pose.position.groundDistance($0.anchorWorldPos) } ?? 9.9
                let blockedByGlassOrPlane = scene.doorStatus == .glassDoor
                    || lastGlassBarrierSpot != nil
                    || stepGate.latestFrontBlockingPlaneMeters != nil
                // Inside 1.45m of the destination doorway WITHOUT a blocking glass partition or physical ARKit wall plane
                // (`180955` t=113.5s / `181730` t=279.7s), never lunge 42° sideways into the adjacent wall on a noisy frame!
                if targetDoorApproach != nil && targetRemDist <= 1.45 && !blockedByGlassOrPlane {
                    return emit(OfflineCue(kind: .inspect, text: "轻探门框推开或绕过，前方就是「\(destinationText)」。", interrupt: false, haptic: "warning"), at: pose.time, cooldown: 5.5)
                }
                // Destination doorway is locked behind a glass partition or obstacle:
                // NEVER freeze repeating "轻探推开" — actively route around the barrier toward the open side!
                let openSide = scene.passableAisle != .none && scene.passableAisle != .center
                    ? scene.passableAisle
                    : stepGate.openDetourSide(at: pose)
                let chosen = resolveDetourSide(at: pose, explicit: openSide)
                return beginObstacleDetour(
                    side: chosen,
                    obstacleDist: stepGate.nearestCenterMeters(at: pose) ?? 1.0,
                    isGlass: scene.doorStatus == .glassDoor || lastGlassBarrierSpot != nil,
                    at: pose
                )
            }
            if hazard == .obstacle && pendingTurn == nil && activeSweep == nil && obstacleDetour == nil {
                let openSide = scene.passableAisle != .none && scene.passableAisle != .center
                    ? scene.passableAisle
                    : stepGate.openDetourSide(at: pose)
                if openSide == .left || openSide == .right {
                    return beginObstacleDetour(
                        side: openSide == .left ? .left : .right,
                        obstacleDist: stepGate.nearestCenterMeters(at: pose) ?? 1.0,
                        isGlass: scene.doorStatus == .glassDoor,
                        at: pose
                    )
                }
            }
            let seekingDoor = journey.requiresExit || journey.searchTarget.isClassroomDoor
            if hazard == .obstacle {
                if goal.kind == .corridorDirection {
                    recordExcludedCorridorHeading(pose.heading, at: pose)
                }
                activeGoal = nil
                let useClueFirst = !seekingDoor && (initialDepartureClueScan || proactiveClueHunting)
                if useClueFirst, activeSweep == nil {
                    let exp = exploreNextUntriedCorridorAtStation(at: pose)
                    if exp.handled { return exp.cue }
                }
                startSweepIfNeeded(at: pose, lookingFor: seekingDoor ? "门口" : "路牌或门牌", mode: useClueFirst ? .clueFirst : .anyPassageOrClue)
            }
            let calmText = hazard == .person
                ? "停一下，前方有人。"
                : "停！前方有障碍，顺时针慢转一圈找路。"
            return emit(OfflineCue(kind: .inspect, text: calmText, interrupt: false, haptic: hazard == .obstacle ? "warning" : nil), at: pose.time, cooldown: 6.0)

        case .restricted:
            guard allowNonReadyCues else { return nil }
            startSweepIfNeeded(at: pose, lookingFor: "可走路线")
            return emit(OfflineCue(kind: .restriction, text: "停！顺时针转身，此方向封闭。", interrupt: true, haptic: "warning"), at: pose.time, cooldown: 4.5)

        case .pitchOutOfRange(let pitch):
            guard allowNonReadyCues else { return nil }
            let hint = pitch < -12 ? "手机放低一点，抬太高了。" : "手机抬平一点，朝太低了。"
            return emit(OfflineCue(kind: .inspect, text: hint), at: pose.time, cooldown: 4.5)

        case .sceneBlocked(let why):
            if scene.stepsVisible || isInCautiousStepsZone(at: pose) {
                return ingestStepWarning(source: "sceneBlockedSteps", at: pose)
            }
            guard allowNonReadyCues else { return nil }
            if let detour = obstacleDetour {
                if detour.stage == .turningOut || detour.stage == .rejoiningGoal || pendingTurn != nil {
                    return nil
                }
                if pose.time - detour.startedAt < 2.2 {
                    return nil
                }
                if !detour.triedLeft || !detour.triedRight {
                    let otherSide: TurnDirection = detour.triedLeft ? .right : .left
                    return beginObstacleDetour(
                        side: otherSide,
                        obstacleDist: stepGate.nearestCenterMeters(at: pose) ?? 0.9,
                        isGlass: detour.isGlassBarrier || scene.doorStatus == .glassDoor,
                        at: pose,
                        priorTriedLeft: detour.triedLeft,
                        priorTriedRight: detour.triedRight,
                        allowImmediateSideFlip: true
                    )
                }
                obstacleDetour = nil
                activeGoal = nil
                pendingTurn = nil
                if targetDoorApproach != nil {
                    return emit(OfflineCue(kind: .inspect, text: "轻探门框推开或绕过，前方就是「\(destinationText)」。", interrupt: false, haptic: "warning"), at: pose.time, cooldown: 5.5)
                }
                startSweepIfNeeded(at: pose, lookingFor: "路牌或通道", mode: .clueFirst)
                return emit(OfflineCue(kind: .inspect, text: "停！两侧受阻，顺时针慢转一圈找路牌。", interrupt: true, haptic: "warning"), at: pose.time, cooldown: 3.5, force: true)
            }
            if pendingTurn == nil && activeSweep == nil && obstacleDetour == nil && (targetDoorApproach != nil || goal.kind == .targetPlaque) {
                // Destination doorway is locked behind a glass partition or obstacle -> route around it instead of looping!
                let openSide = scene.passableAisle != .none && scene.passableAisle != .center
                    ? scene.passableAisle
                    : stepGate.openDetourSide(at: pose)
                let chosen = resolveDetourSide(at: pose, explicit: openSide)
                return beginObstacleDetour(
                    side: chosen,
                    obstacleDist: stepGate.nearestCenterMeters(at: pose) ?? 1.0,
                    isGlass: scene.doorStatus == .glassDoor || lastGlassBarrierSpot != nil,
                    at: pose
                )
            }
            if goal.kind == .corridorDirection {
                recordExcludedCorridorHeading(pose.heading, at: pose)
            }
            activeGoal = nil
            let seekingDoor = journey.requiresExit || journey.searchTarget.isClassroomDoor
            let useClueFirst = !seekingDoor && (initialDepartureClueScan || proactiveClueHunting)
            if useClueFirst, activeSweep == nil {
                let exp = exploreNextUntriedCorridorAtStation(at: pose)
                if exp.handled { return exp.cue }
            }
            station.recordObservation(scene, at: pose, hadReadableRouteClue: false)
            if !useClueFirst && station.isExhausted { return deliverHonestStop(at: pose) }
            if useClueFirst { recordJunctionScan(at: pose) }
            startSweepIfNeeded(at: pose, lookingFor: seekingDoor ? "门口" : "路牌或门牌", mode: useClueFirst ? .clueFirst : .anyPassageOrClue)
            if useClueFirst && activeSweep == nil {
                return fallbackAfterDedupedSweep(at: pose)
            }
            return emit(OfflineCue(kind: .inspect, text: "顺时针慢转一圈找\(seekingDoor ? "门" : "路牌")，\(why)。", interrupt: false, haptic: nil), at: pose.time, cooldown: 4.5)

        case .needFreshScene:
            needsFreshScene = true
            if pose.time - lastWaitLogAt >= 3.0 {
                lastWaitLogAt = pose.time
                log(pose.time, "step.wait", "needFreshScene")
            }
            return nil

        case .needFreshNearField:
            if pose.time - lastWaitLogAt >= 3.0 {
                lastWaitLogAt = pose.time
                log(pose.time, "step.wait", "needFreshNearField")
            }
            return nil

        case .moving, .activeStepInProgress, .trackingUnavailable:
            return nil
        }
    }

    private mutating func guideNextScanOrHonestStop(fact: OfflineSceneFact, at pose: FramePose, prefix: String = "", urgentStop: Bool = false) -> OfflineCue? {
        if targetDoorApproach != nil {
            return emit(OfflineCue(kind: .inspect, text: "轻探门框推开或绕过，前方就是「\(destinationText)」。", interrupt: false, haptic: "warning"), at: pose.time, cooldown: 6.5)
        }
        let seekingDoor = journey.requiresExit || journey.searchTarget.isClassroomDoor
        let useClueFirst = !seekingDoor && (initialDepartureClueScan || proactiveClueHunting)
        if let sweep = activeSweep, sweep.mode == .clueFirst {
            if sweep.completedFullCircle {
                return finishClueFirstSweep(sweep, at: pose)
            }
            if prefix.isEmpty && !urgentStop { return nil }
        } else if useClueFirst && activeSweep == nil {
            // HARD ANTI-INFINITE-SPIN GUARD: if we ALREADY ran a 360° scan at this exact spot,
            // NEVER spin 360° again — immediately pivot to the next untried corridor branch to explore!
            let exp = exploreNextUntriedCorridorAtStation(at: pose)
            if exp.handled {
                return exp.cue
            }
            if station.isExhausted && hasScannedJunctionNear(pose) {
                return deliverHonestStop(at: pose)
            }
        } else if !useClueFirst && station.isExhausted {
            activeSweep = nil
            return deliverHonestStop(at: pose)
        }
        let lookingFor = seekingDoor ? "门口" : "路牌或门牌"
        let alreadySweeping = activeSweep != nil
        if useClueFirst {
            needsInitialClueSweep = false
            recordJunctionScan(at: pose)
            lastCluePose = pose
            lastProactiveSweepAt = pose.time
        }
        startSweepIfNeeded(at: pose, lookingFor: lookingFor, mode: useClueFirst ? .clueFirst : .anyPassageOrClue)
        if useClueFirst && activeSweep == nil {
            return fallbackAfterDedupedSweep(at: pose)
        }
        let kind: OfflineCue.Kind = urgentStop ? .emergencyStop : (prefix.isEmpty ? .inspect : .routeClue)
        if alreadySweeping && prefix.isEmpty && !urgentStop {
            // Stay quiet while the user is already actively sweeping; only gently prompt if they paused.
            return nil
        }
        let stopPrefix = urgentStop ? "停！前方尽头，" : ""
        let haptic: String? = urgentStop ? "warning" : nil
        if seekingDoor {
            return emit(OfflineCue(kind: kind, text: "\(stopPrefix)\(prefix)顺时针环绕四周扫一圈找门。", interrupt: urgentStop, haptic: haptic), at: pose.time, cooldown: 4.0, force: urgentStop)
        }
        return emit(OfflineCue(kind: kind, text: "\(stopPrefix)\(prefix)顺时针慢转一圈找路牌。", interrupt: urgentStop, haptic: haptic), at: pose.time, cooldown: 4.0, force: urgentStop)
    }

    /// When a `clueFirst` 360° scan already ran at this exact station, NEVER repeat a 2nd 360° spin or spin endlessly
    /// in place (`转向未扫方向找路牌` × 3 in `174528`!): actively explore the best observed real corridor (including
    /// the verified return corridor axis if all forward walls are closed!), capping blind unscanned turns to AT MOST 1!
    private mutating func fallbackAfterDedupedSweep(at pose: FramePose) -> OfflineCue? {
        recordExcludedCorridorHeading(pose.heading, at: pose)
        // 0. If we JUST saw our actual destination doorway/sign (`Male D375`, `< 20s` & `< 4m` away) before hitting a glass side wall
        //    (`181730` t=289.4s), turn back toward that doorway rather than U-turning 179° away down the long corridor!
        if let sighting = lastTargetPlateSighting,
           pose.time - sighting.time <= 20.0,
           pose.position.groundDistance(sighting.position) <= 4.5,
           !isExcludedCorridorHeading(sighting.heading, at: pose) {
            let diff = turnAngle(sighting.heading - pose.heading)
            if abs(diff) >= 20.0 && abs(diff) <= 135.0 {
                honestStopped = false
                let dir: TurnDirection = diff < 0 ? .left : .right
                let targetDeg = max(24, abs(diff))
                beginGuidedTurn(dir, from: pose, targetDegrees: targetDeg, stopDegrees: max(14, targetDeg - 12), label: "转回\(destinationText)门口", setsCorridorGoalOnFinish: false, isAimingAtSighting: true, forceOverride: true)
                let turnWord = dir == .left ? "向左转" : "向右转"
                log(pose.time, "explore.recentTargetSighting", "hdg=\(Int(sighting.heading.rounded())) diff=\(Int(diff.rounded()))")
                return emit(OfflineCue(kind: .turn, text: "\(turnWord)找刚才看到的「\(destinationText)」，到位叫停。", interrupt: true, haptic: "guidance"), at: pose.time, cooldown: 0, force: true)
            }
        }
        // 1. Prefer any observed open corridor heading at this junction (within 6.5m & 150s) that isn't excluded!
        let nearbyOpen = recentOpenCorridorHeadings
            .filter { pose.time - $0.time <= 150.0 && pose.position.groundDistance($0.position) <= 6.5 }
            .map(\.heading)
            .filter { !isExcludedCorridorHeading($0, at: pose) && abs(turnAngle($0 - pose.heading)) >= 24.0 }
        let chosenCorridor: Double? = {
            if let direct = nearbyOpen.min(by: { abs(turnAngle($0 - pose.heading)) < abs(turnAngle($1 - pose.heading)) }) {
                return direct
            }
            if let corr = lastKnownCorridor,
               corr.pose.id.sameWorld(pose.id),
               pose.time - corr.time <= 120.0 {
                let backH = turnAngle(corr.heading + 180.0)
                if !isExcludedCorridorHeading(backH, at: pose) && abs(turnAngle(backH - pose.heading)) >= 24.0 {
                    return backH
                }
            }
            return nil
        }()
        if let corrH = chosenCorridor {
            honestStopped = false
            let diff = turnAngle(corrH - pose.heading)
            let dir: TurnDirection = abs(diff) >= 145 ? .around : (diff < 0 ? .left : .right)
            let targetDeg = min(170, max(30, abs(diff)))
            let stopDeg = max(16, targetDeg - 13)
            beginGuidedTurn(dir, from: pose, targetDegrees: targetDeg, stopDegrees: stopDeg, label: "转向走廊主动探路", setsCorridorGoalOnFinish: true, isAimingAtSighting: true, forceOverride: true)
            let turnWord = dir == .around ? "掉头向后转" : (dir == .left ? "向左转" : "向右转")
            log(pose.time, "explore.rememberedCorridor", "hdg=\(Int(corrH.rounded())) diff=\(Int(diff.rounded()))")
            return emit(OfflineCue(kind: .turn, text: "\(turnWord)沿走廊探路，到位叫停。", interrupt: true, haptic: "guidance"), at: pose.time, cooldown: 0, force: true)
        }
        // 2. If ZERO open corridors are known yet, allow AT MOST ONE blind unscanned-sector turn per physical station!
        let blindCountHere: Int = {
            guard let bt = blindUnscannedTurnCountAtStation,
                  pose.position.groundDistance(bt.position) <= 2.4,
                  pose.time - bt.time <= 150.0 else { return 0 }
            return bt.count
        }()
        if blindCountHere < 1, !station.isExhausted, let next = station.nextUnscannedDirection(from: pose.heading) {
            honestStopped = false
            blindUnscannedTurnCountAtStation = (pose.position, blindCountHere + 1, pose.time)
            let dir: TurnDirection = abs(next.angle) >= 135 ? .around : (next.angle < 0 ? .left : .right)
            let targetDeg = abs(next.angle)
            beginGuidedTurn(dir, from: pose, targetDegrees: targetDeg, stopDegrees: max(20, targetDeg - 16), label: "转向未扫方向找走廊", setsCorridorGoalOnFinish: true, isAimingAtSighting: false, forceOverride: true)
            return emit(OfflineCue(kind: .turn, text: "此方向不通，\(next.instructionZh)找走廊，到位叫停。", interrupt: false, haptic: "guidance"), at: pose.time, cooldown: 4.0)
        }
        return deliverHonestStop(at: pose)
    }

    private mutating func deliverHonestStop(at pose: FramePose) -> OfflineCue? {
        honestStopped = true
        activeSweep = nil
        pendingTurn = nil
        pendingBoardReadout = nil
        needsTargetSignCheck = false
        _ = stepGate.invalidate(at: pose.time, reason: .targetChanged)
        activeGoal = nil
        guard !station.honestStopDelivered else { return nil }
        station.markHonestStopDelivered()
        let text = station.honestStopExplanation(for: journey.searchTarget, insideRoom: journey.requiresExit)
        log(pose.time, "honestStop", text)
        return emit(OfflineCue(kind: .honestStop, text: text, interrupt: true, haptic: "warning"), at: pose.time, cooldown: 0)
    }
}
