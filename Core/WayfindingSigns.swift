import Foundation

extension SignLine {
    static let corroboratedConfidence = 0.78

    /// Landmarks use Double. Preserve the inclusive consensus threshold across Vision's Float boundary.
    var landmarkConfidence: Double {
        confidence == Float(Self.corroboratedConfidence) ? Self.corroboratedConfidence : Double(confidence)
    }
}

/// A sign's layout matters. A floor label in a tenant list describes the tenant,
/// whereas a landing plate at the lift describes the traveler's current location.
struct RouteSite: Equatable, Hashable {
    var level: String?
    var landmark: String?
    var arrow: SignArrow?
}

enum SignSymbol: String, Codable, CaseIterable {
    case room, elevator, exit, restroom, accessible, directory, clinic, shop, stairs, unknown
}

struct SignMeaning: Codable, Equatable {
    var symbol: SignSymbol
    var text: String? = nil
    var arrow: SignArrow? = nil

    /// Merge partial descriptions only when they came from the same exposure.
    func agrees(with other: Self) -> Bool {
        guard symbol == other.symbol || symbol == .unknown || other.symbol == .unknown,
              arrow == nil || other.arrow == nil || arrow == other.arrow else { return false }
        guard let text, let otherText = other.text else { return true }
        return WayfindingParser.sameInscription(text, otherText)
    }

    func addingDetails(from other: Self) -> Self {
        .init(symbol: symbol == .unknown ? other.symbol : symbol, text: text ?? other.text, arrow: arrow ?? other.arrow)
    }

    /// A directional panel describes a route. A second entry observation and a local
    /// proximity check are required before an unlettered sign can become a finish candidate.
    func representsEntrance(for target: Destination) -> Bool {
        guard arrow == nil, case .facility(let facility) = target else { return false }
        if let text, !WayfindingParser.isPlate(SignParser.normalize(text), for: target) { return false }
        switch (symbol, facility) {
        case (.restroom, .restroom), (.restroom, .mensRestroom), (.restroom, .womensRestroom),
             (.accessible, .accessibleRestroom), (.elevator, .lift), (.exit, .exit), (.stairs, .stairs): return true
        default: return false
        }
    }
    func agrees(withLocal inscription: String) -> Bool {
        if let text, !WayfindingParser.compatibleInscription(inscription, text) { return false }
        let rows = inscription.split(whereSeparator: \.isNewline)
        guard rows.count == 1, let arrow else { return true }
        let glyphs = SignArrow.allCases.filter { rows[0].contains($0.rawValue) }
        return glyphs.isEmpty || glyphs == [arrow]
    }
}

enum SignArrow: String, CaseIterable, Codable {
    case left = "←", right = "→", ahead = "↑", down = "↓", upperLeft = "↖", upperRight = "↗", lowerLeft = "↙", lowerRight = "↘"
    var words: String {
        switch self {
        case .left: return "左"; case .right: return "右"; case .ahead: return "前方"; case .down: return "下方"
        case .upperLeft: return "左前方"; case .upperRight: return "右前方"; case .lowerLeft: return "左下方"; case .lowerRight: return "右下方"
        }
    }
    var pattern: String {
        switch self {
        case .left: return #"←|⬅|⇦|向左|左转|左侧|往左|\b(?:TURN )?LEFT\b"#
        case .right: return #"→|➡|⇨|向右|右转|右侧|往右|\b(?:TURN )?RIGHT\b"#
        case .ahead: return #"↑|⬆|⇧|直行|向前|\b(?:STRAIGHT(?: AHEAD)?|AHEAD)\b"#
        case .down: return #"↓|⬇|⇩"#
        default: return rawValue
        }
    }
}

enum VisualSetting: String { case room, publicCorridor, outside, shop }
struct SceneClues: Equatable {
    var setting: VisualSetting?
    /// Position in the camera image only. A classifier cannot verify a traversable opening.
    var door: String?
    var geometricDoor = false
    var doorBoxes: [CGRect] = []
}

enum TargetSign: Equatable {
    case plate, listed(RouteSite), ambiguous, mention
}
struct RouteChoice: Equatable, Hashable {
    let name: String
    let site: RouteSite
    var label: String {
        [name, site.level, site.landmark, site.arrow.map { "箭头向\($0.words)" }].compactMap { $0 }.joined(separator: " · ")
    }
}
struct WayfindingSigns: Equatable {
    var choices: [RouteChoice] = []
    var restricted = false
    var currentLevel: String?
    var target: TargetSign?
    var rangeEvidence: String? = nil
    var roomRanges: [RoomRangeClue] = []
    var overviewLevel: String? = nil
    var isFloorMap = false
    var nearbyRoom: String?
    var transfer: String?
    var transferArrow: SignArrow?
    var onward: SignArrow?
    var portal: String?
    var portalArrow: SignArrow?
    var blockHintLabel: String? = nil
    var blockHintArrow: SignArrow? = nil
    var wallBlockLetter: String? = nil
    var oppositeFacility: Facility? = nil
    var targetBox: ImageBox? = nil
    var scene = SceneClues()
    var signboard = false
}

extension Destination {
    var isClassroomDoor: Bool { ["门", "门口", "教室门", "教室门口", "教室的门", "教室的门口", "房间门口"].contains(text) }
    /// Keep the original strict room / facility entry for standard room and facility identifiers.
    init?(wayfinding input: String) {
        if let parsed = Destination(input) { self = parsed; return }
        // Recognizer partials replace each other. A completed utterance can also contain an explicit correction.
        let revised = input.replacingOccurrences(of: #"^.*[，,。！! ](?:不对|我说错了|说错了|改成|改去)[，,。 ]*"#,with:"",options:.regularExpression)
        let text = revised.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"^(?:请带我去|請帶我去|请帮我找|請幫我找|帮我找|带我去|导航到|我想去|我要去|我想找|我要找|寻找|去|找|(?:TAKE ME TO|FIND|LOOK FOR)\s+)\s*"#, with: "", options: [.regularExpression,.caseInsensitive])
            .trimmingCharacters(in: CharacterSet(charactersIn: " 。.!！?？"))
            .replacingOccurrences(of:#"^(?:商场|医院|学校)(?:里边的|里面的|里的|的)"#,with:"",options:.regularExpression)
        if let parsed = Destination(text) { self = parsed; return }
        // Spoken dictation frequently inserts spaces inside alphanumeric room codes ("S B 230" -> "SB230",
        // "B S G 33" -> "BSG33", "S B 二三零" -> "SB230"). Strict Destination(_:) stays unchanged.
        if text.contains(where: \.isWhitespace),
           text.range(of: #"^(?:(?:ROOM|CLASSROOM|RM\.?)\s+|(?:房间号|房間號|房号|房號|房间|房間|教室)\s*)?[A-Za-z0-9\s零一二两兩三四五六七八九十百千万〇幺]+(?:\s*(?:[号號]?(?:教室|房间|房間|室)|[号號]))?$"#,
                      options: [.regularExpression, .caseInsensitive]) != nil {
            let compact = text
                .replacingOccurrences(of: #"^(?:(?:ROOM|CLASSROOM|RM\.?)\s+|(?:房间号|房間號|房号|房號|房间|房間|教室)\s*)"#, with: "", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: #"\s*(?:[号號]?(?:教室|房间|房間|室)|[号號])$"#, with: "", options: .regularExpression)
                .filter { !$0.isWhitespace }
            if let parsed = Destination(compact), case .room = parsed {
                self = parsed
                return
            }
        }
        guard (1...64).contains(text.count), text.rangeOfCharacter(from: .letters) != nil,
              text.range(of: #"^[\p{L}\p{M}\p{N} &’'·.．\-（）()]+$"#, options: .regularExpression) != nil else { return nil }
        self = .named(text)
    }
}

enum WayfindingParser {
    private static let floorPattern = #"(?<![A-Z0-9])(?:B[1-9][0-9]?(?:F)?|(?:L|F)[0-9]{1,2}|[0-9]{1,2}\s*F|(?:FLOOR|LEVEL)\s*(?:(?:B\s*)?[0-9]{1,2}|LG|G)|[0-9]{1,2}(?:ST|ND|RD|TH)\s+FLOOR|(?:LOWER\s+)?GROUND\s+FLOOR|LG|GF)(?![A-Z0-9])|(?:地下|负|負|第)?[零一二两兩三四五六七八九十0-9G]{1,3}\s*[楼樓层層]"#
    private static let boardPattern = #"目录|目錄|导览|導覽|导视|導視|概览|概覽|指南|索引|分布|分佈|平面图|疏散图|房间列表|房間列表|房号列表|房號列表|一览|導引|\b(?:DIRECTO(?:R(?:Y|IES|S)?)?|ORECTO(?:RY)?|INDEX|FLOOR PLAN|ROOM LIST|EXIT PLAN|EVACUATION(?:\s+EXIT)?\s+PLAN|STORE GUIDE)\b"#
    private static let floorMapPattern = #"平面图|疏散图|导览图|分布图|楼层概览|您在此|您在这里|你在此|\b(?:FLOOR PLAN|EXIT PLAN|EVACUATION(?:\s+EXIT)?\s+PLAN|YOU ARE HERE|NOAREHERE)\b"#
    private static let herePattern = #"您在此|您在这里|你在此|当前位置|当前楼层|所在楼层|本层|本層|\b(?:YOU ARE HERE|CURRENT (?:FLOOR|LEVEL)|YOU ARE ON)\b"#
    private static let restrictedPattern = #"停用|暂停|暫停|维修|維修|检修|故障|关闭|關閉|禁止|封闭|封閉|临时封闭|暂不开放|暂停开放|施工|绕行|员工专用|内部区域|非出口|非请莫入|勿入|请勿进入|请勿通行|\b(?:CLOSED|TEMPORARILY CLOSED|NO (?:ENTRY|EXIT|ACCESS)|NOT AN EXIT|STAFF ONLY|AUTHORIZED PERSONNEL ONLY|OUT OF (?:ORDER|SERVICE)|UNDER CONSTRUCTION|DETOUR|KEEP OUT|DO NOT (?:ENTER|USE|CROSS))\b"#
    private static let nonPlateNoticePattern = #"自习|可使用时间|开放时间|海报|培训|讲座|活动|通知|公告|日程|课表|\b(?:AVAILABLE TIME|OPEN HOURS|SELF[- ]?STUDY|SCHEDULE|POSTER|TRAINING|EVENT|SEMINAR TIME)\b"#
    private static let landmarkPattern = #"(?:[A-Z0-9东東西南北中]{1,3}\s*[座区區翼栋棟馆館]|[\p{Han}]{2,6}(?:大楼|大樓)|(?:WING|ZONE|BLOCK|BUILDING)\s+[A-Z0-9]+|(?:EAST|WEST|NORTH|SOUTH) WING)"#
    private static let sectionHeaderPattern = #"(?:\b(?:BLOCK|WING|ZONE|BUILDING|AREA|SECTOR|HALL|LECTURE\s+THEATRES?)\b|[A-Z0-9东東西南北中]{1,2}\s*[区區座翼栋棟馆館]|阶梯教室|教学楼|办公区|实验楼)"#
    private static let decoration = CharacterSet(charactersIn: " \t\n:：|/、·•.,，。–—-[]()（）")
    private static func parts(_ pattern: String, _ text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }
    private static func has(_ pattern: String, _ text: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
    static func isRestriction(_ inscription: String) -> Bool {
        has(restrictedPattern, SignParser.normalize(inscription))
    }
    private static func strip(_ pattern: String, _ text: String) -> String { text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression) }
    private static func key(_ input: String) -> String { SignParser.normalize(input).filter { !$0.isWhitespace } }
    // Compare complete printed labels. A longer clinic or brand name cannot be
    // promoted to a match by dropping its suffix. Preserve the original OCR for display.
    private static func sameName(_ lhs: String, _ rhs: String) -> Bool {
        let a = key(lhs), b = key(rhs)
        if a == b { return true }
        guard a.count == b.count, a.unicodeScalars.contains(where: { !$0.isASCII }), b.unicodeScalars.contains(where: { !$0.isASCII }) else { return false }
        let fold = StringTransform("Hant-Hans")
        return (a.applyingTransform(fold, reverse: false) ?? a) == (b.applyingTransform(fold, reverse: false) ?? b)
    }
    private static let bilingualLabel = try! NSRegularExpression(pattern: #"^(?:([\p{Han}·]{2,32})[\s/|·]+([\p{Latin}][\p{Latin} &’.\-']{1,55})|([\p{Latin}][\p{Latin} &’.\-']{1,55})[\s/|·]+([\p{Han}·]{2,32}))$"#)
    private static func names(on text: String) -> [String] {
        let ns = text as NSString
        guard let match = bilingualLabel.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return [text] }
        return [text] + (1..<match.numberOfRanges).compactMap { index in
            let span = match.range(at: index)
            return span.location == NSNotFound ? nil : ns.substring(with: span)
        }
    }
    private static func level(_ match: String) -> String? {
        let compact = match.filter { !$0.isWhitespace }
        if compact == "GF" || compact == "GROUNDFLOOR" || compact == "LEVELG" || compact == "FLOORG" || compact == "G层" || compact == "G楼" || compact == "G層" || compact == "G樓" { return "GF" }
        if compact == "LG" || compact == "LOWERGROUNDFLOOR" || compact == "LEVELLG" || compact == "FLOORLG" { return "LG" }
        let chinese = ["零":0,"一":1,"二":2,"两":2,"兩":2,"三":3,"四":4,"五":5,"六":6,"七":7,"八":8,"九":9]
        let word = match.filter { chinese[String($0)] != nil || $0 == "十" }
        let number: Int?
        if let integer = Int(match.filter(\.isNumber).filter(\.isASCII)) { number = integer }
        else if let ten = word.firstIndex(of: "十") {
            let tens = chinese[String(word[..<ten])] ?? 1, ones = chinese[String(word[word.index(after: ten)...])] ?? 0
            number = tens * 10 + ones
        } else { number = chinese[String(word)] }
        guard let number, (0...99).contains(number) else { return nil }
        let basement = match.contains("B") || match.hasPrefix("地下") || match.hasPrefix("负") || match.hasPrefix("負")
        return basement ? "B\(number)" : "\(number)F"
    }
    private static func floorTokens(_ row: String) -> Set<String> { Set(parts(floorPattern, row).compactMap(level)) }
    private static func isFloorPlate(_ row: String) -> Bool {
        !floorTokens(row).isEmpty && strip(floorPattern, strip(herePattern, row)).trimmingCharacters(in: decoration).isEmpty
    }
    private static func arrows(_ text: String) -> [SignArrow] { SignArrow.allCases.filter { has($0.pattern, text) } }
    private static func label(_ row: String) -> String {
        var name = strip(boardPattern, strip(floorPattern, row))
        for arrow in SignArrow.allCases { name = strip(arrow.pattern, name) }
        return name.trimmingCharacters(in: decoration)
    }
    private struct Row {
        var text: String
        let column: Int
        var bounds: CGRect
    }

    private static func isSectionHeader(_ row: String) -> Bool {
        guard SignParser.distinctRoomCodes(in: [row]).isEmpty else { return false }
        let hasFacility = Facility.allCases.contains { f in f.aliases.contains { row.contains($0) } }
        guard !hasFacility else { return false }
        if has(sectionHeaderPattern, row) { return true }
        // Arrow paired with an explicit zone/block letter (e.g. "←B", "←D", "←BW", "D→") — NEVER a bare arrow alone!
        return has(#"^(?:[←→↑↓⬅➡⬆⬇]\s*[A-Z]{1,2}|[A-Z]{1,2}\s*[←→↑↓⬅➡⬆⬇])$"#, row.trimmingCharacters(in: .whitespaces))
    }

    /// Recover a graphical/low-confidence Unicode arrow (`←`/`→`/`↑`) fused onto a bold section banner
    /// (e.g., `BLOCK` at conf 1.00 paired with `←B区` at conf 0.30 on the same banner line).
    private static func weakSectionArrow(for row: Row, in lines: [SignLine]) -> SignArrow? {
        guard !row.bounds.isEmpty else { return nil }
        let glyphArrows: [(String, SignArrow)] = [
            ("←", .left), ("⬅", .left), ("⇦", .left),
            ("→", .right), ("➡", .right), ("⇨", .right),
            ("↑", .ahead), ("⬆", .ahead), ("⇧", .ahead),
            ("↓", .down), ("⬇", .down), ("⇩", .down)
        ]
        var found: Set<SignArrow> = []
        for line in lines where line.confidence >= 0.25 && !line.bounds.isEmpty {
            let yOverlap = min(line.bounds.maxY, row.bounds.maxY + 0.04) - max(line.bounds.minY, row.bounds.minY - 0.04)
            guard yOverlap > 0 else { continue }
            let xGap = max(0, max(line.bounds.minX - row.bounds.maxX, row.bounds.minX - line.bounds.maxX))
            guard xGap <= 0.28 else { continue }
            for (glyph, arrow) in glyphArrows where line.text.contains(glyph) {
                found.insert(arrow)
            }
        }
        return found.count == 1 ? found.first : nil
    }

    /// Repeated stacks of floor headings reveal separate directory columns, even
    /// when perspective shifts one translation above or below its counterpart.
    private static func headingCenters(_ lines: [SignLine]) -> [CGFloat] {
        let headings = lines.filter { !$0.bounds.isEmpty && isFloorPlate($0.text) && !has(herePattern, $0.text) }
            .sorted { $0.bounds.midX < $1.bounds.midX }
        var stacks: [[SignLine]] = []
        for line in headings {
            if let left = stacks.last?.first, line.bounds.midX - left.bounds.midX <= 0.14 {
                stacks[stacks.count - 1].append(line)
            } else { stacks.append([line]) }
        }
        let centers = stacks.compactMap { stack -> CGFloat? in
            guard Set(stack.flatMap { floorTokens($0.text) }).count >= 2 else { return nil }
            return stack.map(\.bounds.midX).reduce(0, +) / CGFloat(stack.count)
        }
        return centers.count >= 2 ? centers : []
    }

    private static func rows(_ lines: [SignLine], minConfidence: Float = 0.65) -> [Row] {
        let strong = lines.filter { $0.confidence >= minConfidence }.map { SignLine(SignParser.normalize($0.text), confidence: $0.confidence, bounds: $0.bounds) }
        let centers = headingCenters(strong)
        let columns = Dictionary(grouping: strong) { line -> Int in
            guard !line.bounds.isEmpty, let nearest = centers.indices.min(by: {
                abs(centers[$0] - line.bounds.midX) < abs(centers[$1] - line.bounds.midX)
            }) else { return 0 }
            return abs(centers[nearest] - line.bounds.midX) < 0.27 ? nearest : -1
        }
        return columns.keys.sorted().flatMap { column -> [Row] in
            var groups: [[SignLine]] = []
            for line in columns[column]!.sorted(by: { $0.bounds.midY > $1.bounds.midY }) {
                if !line.bounds.isEmpty, let i = groups.firstIndex(where: { group in
                    guard let first = group.first, !first.bounds.isEmpty else { return false }
                    return abs(first.bounds.midY - line.bounds.midY) <= 0.48 * min(first.bounds.height, line.bounds.height)
                }) { groups[i].append(line) } else { groups.append([line]) }
            }
            return groups.flatMap { group -> [Row] in
                var result: [Row] = []
                var last: SignLine?
                for item in group.sorted(by: { $0.bounds.minX < $1.bounds.minX }) {
                    if let last, item.bounds.minX - last.bounds.maxX < 0.27 {
                        result[result.count - 1].text += " " + item.text
                        if !item.bounds.isEmpty {
                            result[result.count - 1].bounds = result[result.count - 1].bounds.isEmpty
                                ? item.bounds
                                : result[result.count - 1].bounds.union(item.bounds)
                        }
                    } else {
                        result.append(Row(text: item.text, column: column, bounds: item.bounds))
                    }
                    last = item
                }
                return result
            }
        }
    }
    private static func matches(_ row: String, destination: Destination, flexiblePrefix: Bool = false) -> Bool {
        switch destination {
        case .room(let wanted):
            let cleaned = label(row)
            let read = SignParser.analyze([SignLine(cleaned)], for: destination)
            if [.target, .directory, .mention, .range].contains(read.kind) { return true }
            guard flexiblePrefix else { return false }
            if SignParser.distinctRoomCodes(in: [cleaned]).contains(where: { SignParser.roomCodeMatchesFlexible($0, target: wanted) }) {
                return true
            }
            return SignParser.extractRoomRanges(in: cleaned, arrow: nil, for: destination, flexiblePrefix: true).contains(where: \.containsTarget)
        case .named(let name):
            let cleaned = label(row)
            let landmarkRemoved = strip(landmarkPattern, cleaned).trimmingCharacters(in: decoration)
            return [cleaned, landmarkRemoved].contains { names(on: $0).contains { sameName($0, name) } }
                || sameName(row, name)
        case .facility(let facility): return names(on: label(row)).contains { item in facility.aliases.contains { sameName($0, item) } }
        }
    }
    /// An abbreviated spoken place can correspond to several tenants or service desks.
    /// Only offer names actually printed on a directory. The traveler chooses one.
    private static func similar(_ row: String, to target: Destination) -> String? {
        guard case .named(let name) = target else { return nil }
        let visible = strip(landmarkPattern, label(row)).trimmingCharacters(in: decoration)
        let query = key(name), candidate = key(visible)
        guard (2...64).contains(candidate.count), query.count >= 2, query != candidate,
              candidate.range(of: #"^[\p{L}\p{N}·&’'\-]+$"#, options: .regularExpression) != nil else { return nil }
        if candidate.contains(query) || (candidate.count >= 3 && query.contains(candidate)) { return visible }
        // Permit one substitution in a longer name as a question, never as an arrival match.
        if candidate.count >= 4, query.count == candidate.count,
           zip(candidate, query).filter({ $0 != $1 }).count == 1 { return visible }
        return nil
    }
    private static func isSharedSlashDoorPlaque(_ row: String, for wanted: String) -> Bool {
        let trimmed = SignParser.normalize(row).trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.range(of: #"^(?:(?:ROOM|CLASSROOM|RM\.?|教室)\s*[-:：]?\s*)?[A-Z]{0,3}[0-9]{2,4}[A-Z]?\s*/\s*[A-Z]{0,3}[0-9]{2,4}[A-Z]?$"#, options: .regularExpression) != nil else {
            return false
        }
        let codes = Array(SignParser.distinctRoomCodes(in: [trimmed]))
        guard codes.count == 2,
              codes.contains(where: { SignParser.roomCodeMatchesFlexible($0, target: wanted) }),
              let p0 = SignParser.roomParts(codes[0]),
              let p1 = SignParser.roomParts(codes[1]),
              p0.prefix == p1.prefix,
              abs(p0.number - p1.number) <= 6 else { return false }
        return true
    }

    static func isPlate(_ row: String, for target: Destination, flexiblePrefix: Bool = false) -> Bool {
        switch target {
        case .room(let wanted):
            if SignParser.analyze([SignLine(row)], for: target).kind == .target { return true }
            guard flexiblePrefix else { return false }
            if isSharedSlashDoorPlaque(row, for: wanted) { return true }
            let codes = SignParser.distinctRoomCodes(in: [row])
            guard codes.count == 1, let only = codes.first, SignParser.roomCodeMatchesFlexible(only, target: wanted) else { return false }
            return SignParser.analyze([SignLine(row)], for: .room(only)).kind == .target
        case .named(let name): return names(on: row).contains { sameName($0, name) }
        case .facility(let facility): return names(on: row).contains { item in facility.aliases.contains { sameName($0, item) } }
        }
    }
    static func read(_ frame: FrameResult, for target: Destination, landmark: String? = nil, offlineRelaxed: Bool = false) -> WayfindingSigns {
        read(frame, for: target, landmark: landmark, directory: false, offlineRelaxed: offlineRelaxed)
    }

    private static func read(_ rawFrame: FrameResult, for target: Destination, landmark: String?, directory: Bool, offlineRelaxed: Bool = false) -> WayfindingSigns {
        if offlineRelaxed && !directory && SignParser.isPredominantlyPosterFrame(rawFrame.lines, for: target) {
            return WayfindingSigns()
        }
        let explicitTargetRoom: String? = {
            if case .room(let c) = target { return c }
            return nil
        }()
        let repairedLines: [SignLine] = offlineRelaxed
            ? rawFrame.lines.compactMap { line in
                guard !SignParser.isNoiseOrPosterLine(line.text) else { return nil }
                let fixed = SignParser.repairOfflineOCRText(line.text, for: target)
                guard !fixed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                return SignLine(fixed, confidence: line.confidence, bounds: line.bounds)
            }
            : rawFrame.lines
        let frame = offlineRelaxed
            ? FrameResult(lines: repairedLines, reading: SignParser.analyze(repairedLines, for: target), scene: rawFrame.scene)
            : rawFrame
        let minRowConf: Float = offlineRelaxed ? 0.46 : 0.65
        let layout = rows(frame.lines, minConfidence: minRowConf)
        let ordered = layout.map(\.text)
        let context = frame.lines.filter { $0.confidence >= 0.45 }.map(\.text).joined(separator: " ")
        let weakContext = frame.lines.filter { $0.confidence >= 0.30 }.map(\.text).joined(separator: " ")
        var result = WayfindingSigns()
        result.restricted = isRestriction(context)
        let headings = ordered.filter { isFloorPlate($0) && !has(herePattern, $0) }
        let hasFloorGroups = Set(headings.flatMap(floorTokens)).count >= 2 && headings.count < ordered.count
        let normWeakContext = SignParser.normalize(weakContext)
        let weakRoomLines = frame.lines.filter { $0.confidence >= 0.36 && !SignParser.isNoiseOrPosterLine($0.text) }
        let allWeakRooms = offlineRelaxed
            ? SignParser.plausibleWayfindingRoomCodes(in: weakRoomLines.map(\.text), keeping: explicitTargetRoom)
            : SignParser.distinctRoomCodes(in: weakRoomLines.map(\.text))
        let rowsWithRoomsCount = layout.filter {
            !(offlineRelaxed
                ? SignParser.plausibleWayfindingRoomCodes(in: [$0.text], keeping: explicitTargetRoom)
                : SignParser.distinctRoomCodes(in: [$0.text])).isEmpty
        }.count
        let hasAnyRoomRange = weakRoomLines.contains {
            !SignParser.extractRoomRanges(in: $0.text, arrow: nil, for: target, flexiblePrefix: true).isEmpty
        }
        let hasDirectoryCategory = has(
            #"\b(?:DEPARTMENT|STAFF|OFFICES?|LABORATOR|LECTURE|THEAT[R]?E|THEALRE|TEACHING\s+SPACE|LEARNING\s*&\s*TEACHING|WATER\s+SUPPLY|CLASSROOMS)\b|办公室|实验室|系|学院|阶梯教室|教学空间|饮水处"#,
            normWeakContext
        )
        // A dual-code door plaque printing the SAME room number in old+new formats (e.g. `B363` + `SB363`) has 1 physical room, not 2!
        let distinctPhysicalRoomNumbers = Set(allWeakRooms.compactMap { SignParser.roomParts($0)?.number })
        let hasMultiRoomDirectory = offlineRelaxed && (
            distinctPhysicalRoomNumbers.count >= 3
            || hasAnyRoomRange
            || (distinctPhysicalRoomNumbers.count >= 2 && (rowsWithRoomsCount >= 2 || hasDirectoryCategory))
        )
        result.isFloorMap = has(floorMapPattern, normWeakContext)
        result.signboard = directory || result.isFloorMap || has(boardPattern, normWeakContext) || hasFloorGroups || hasMultiRoomDirectory
        let here = ordered.filter { has(herePattern, $0) }.flatMap { floorTokens($0) }
        // A floor heading on a directory describes entries. A standalone landing sign can update location.
        if Set(here).count == 1 { result.currentLevel = here.first }
        else if !result.signboard, !ordered.isEmpty, ordered.allSatisfy(isFloorPlate) {
            let floors = Set(ordered.flatMap(floorTokens))
            if floors.count == 1 { result.currentLevel = floors.first }
        }
        // Single-floor overview / directory / building-header signs (e.g. "LEVEL G · DIRECTORY", "BS · LEVEL G", "GF · BSG01-BSG34").
        let allBoardFloors = Set(ordered.flatMap(floorTokens))
        if allBoardFloors.count == 1, let singleFloor = allBoardFloors.first,
           (result.signboard || result.currentLevel != nil || !ordered.filter(isFloorPlate).isEmpty) {
            result.overviewLevel = singleFloor
        }
        var headers: [Int: String] = [:]
        struct SectionHeaderArrow {
            let arrow: SignArrow
            let bounds: CGRect
        }
        var sectionArrows: [Int: [SectionHeaderArrow]] = [:]
        func horizontallyAligned(_ rowBounds: CGRect, with headerBounds: CGRect) -> Bool {
            if rowBounds.isEmpty || headerBounds.isEmpty { return true }
            if headerBounds.width >= 0.52 { return true }
            let xOverlap = min(rowBounds.maxX, headerBounds.maxX) - max(rowBounds.minX, headerBounds.minX)
            return xOverlap > -0.06 || abs(rowBounds.midX - headerBounds.midX) <= 0.26
        }
        var entries: [RouteSite] = [], isPlateCandidate = false, conflict = false
        var matchedTargetBounds: [CGRect] = []
        var portals: [String: Set<SignArrow>] = [:]
        var transportRows: [(String, SignArrow?)] = [], landmarkDirections: Set<SignArrow> = []
        for item in layout {
            let row = item.text
            let levels = floorTokens(row), directions = arrows(row)
            if isFloorPlate(row) {
                sectionArrows[item.column] = []
            } else if isSectionHeader(row) {
                var list = sectionArrows[item.column] ?? []
                if directions.count == 1, let dir = directions.first {
                    list.removeAll { horizontallyAligned(item.bounds, with: $0.bounds) }
                    list.append(SectionHeaderArrow(arrow: dir, bounds: item.bounds))
                } else if directions.isEmpty, let weakDir = weakSectionArrow(for: item, in: frame.lines) {
                    list.removeAll { horizontallyAligned(item.bounds, with: $0.bounds) }
                    list.append(SectionHeaderArrow(arrow: weakDir, bounds: item.bounds))
                } else if directions.count > 1 {
                    list.removeAll { horizontallyAligned(item.bounds, with: $0.bounds) }
                }
                sectionArrows[item.column] = list
            }
            let inheritedArrow = sectionArrows[item.column]?.last(where: { horizontallyAligned(item.bounds, with: $0.bounds) })?.arrow
            let effectiveArrow: SignArrow? = directions.count == 1
                ? directions.first
                : (directions.isEmpty ? inheritedArrow : nil)
            if directions.count <= 1 {
                for clue in SignParser.extractRoomRanges(in: row, arrow: effectiveArrow, for: target, flexiblePrefix: offlineRelaxed) {
                    if !result.roomRanges.contains(clue) { result.roomRanges.append(clue) }
                }
            }
            if result.signboard, isFloorPlate(row), !has(herePattern, row) { headers[item.column] = levels.count == 1 ? levels.first : nil; continue }
            let header = item.column >= 0 ? headers[item.column] : nil
            if has(herePattern, row) { continue }
            if directions.count <= 1 {
                let trimmed = label(row)
                let name = has(#"\bENTRANCE\b|入口|正门|正門"#, trimmed) ? "入口" : (has(#"\bEXIT\b|出口"#, trimmed) ? "出口" : nil)
                if let name { portals[name, default: []].formUnion(directions) }
            }
            if matches(row, destination: target, flexiblePrefix: offlineRelaxed) {
                if directions.count > 1 || levels.count > 1 { conflict = true }
                let zone = parts(landmarkPattern, row).first.flatMap { key($0) == key(target.text) ? nil : $0 }
                entries.append(RouteSite(level: levels.first ?? header, landmark: zone, arrow: effectiveArrow))
                isPlateCandidate = isPlateCandidate || isPlate(row, for: target, flexiblePrefix: offlineRelaxed)
                if !item.bounds.isEmpty { matchedTargetBounds.append(item.bounds) }
            } else if !isSectionHeader(row) && !directions.isEmpty {
                // Another non-header directional item terminates only horizontally aligned preceding headers.
                sectionArrows[item.column]?.removeAll { horizontallyAligned(item.bounds, with: $0.bounds) }
            }
            if result.signboard, !has(boardPattern,row), !matches(row, destination: target, flexiblePrefix: offlineRelaxed),
               let name = similar(row, to: target), levels.count <= 1, directions.count <= 1 {
                let choice = RouteChoice(name: name, site: RouteSite(level: levels.first ?? header, landmark: parts(landmarkPattern,row).first, arrow: directions.first))
                if !result.choices.contains(choice), result.choices.count < 5 { result.choices.append(choice) }
            }
            if let landmark, key(label(row)) == key(landmark) { landmarkDirections.formUnion(directions) }
            if directions.count <= 1 {
                let transfers = Set(names(on: label(row)).compactMap(transitName))
                if transfers.count == 1, let transfer = transfers.first { transportRows.append((transfer, directions.first)) }
            }
        }
        let targetUnionBounds: CGRect? = matchedTargetBounds.isEmpty ? nil : matchedTargetBounds.dropFirst().reduce(matchedTargetBounds[0]) { $0.union($1) }
        if offlineRelaxed, let u = targetUnionBounds, !u.isEmpty {
            let box = ImageBox(
                max(0, min(1, Double(u.minX))),
                max(0, min(1, 1.0 - Double(u.maxY))),
                max(0, min(1, Double(u.maxX))),
                max(0, min(1, 1.0 - Double(u.minY)))
            )
            if box.valid { result.targetBox = box }
        }
        if conflict || Set(entries).count > 1 { result.target = .ambiguous }
        else if let site = entries.first {
            let extra = ordered.filter { !isPlate($0, for: target, flexiblePrefix: offlineRelaxed) && !["ROOM","CLASSROOM","教室"].contains($0) }
            let lowContext = frame.lines.contains { $0.confidence >= 0.45 && $0.confidence < 0.65 && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            let minPlateConf: Float = offlineRelaxed ? 0.48 : 0.65
            let hasConfidentTargetLine = frame.lines.contains {
                $0.confidence >= minPlateConf && matches(SignParser.normalize($0.text), destination: target, flexiblePrefix: offlineRelaxed)
            }
            let cleanSharedSlashPlaque: Bool = {
                guard offlineRelaxed, !result.signboard, !result.restricted, site == RouteSite(),
                      case .room(let code) = target, rowsWithRoomsCount == 1, allWeakRooms.count == 2 else { return false }
                return ordered.contains { isSharedSlashDoorPlaque($0, for: code) }
                    && !has(#"[←→↑↓⬅➡⬆⬇]|\b(?:BLOCK|WING|LEVEL|FLOOR)\b"#, normWeakContext)
            }()
            let localPlaqueClean: Bool = {
                guard offlineRelaxed, isPlateCandidate, hasConfidentTargetLine, !result.restricted, site == RouteSite() else { return false }
                let isCompactIsolatedTarget = targetUnionBounds.map { !$0.isEmpty && $0.width <= 0.28 && $0.height <= 0.22 } ?? false
                guard !result.signboard || isCompactIsolatedTarget else { return false }
                let localArea = targetUnionBounds.map { $0.insetBy(dx: -0.16, dy: -0.14) } ?? CGRect(x: 0, y: 0, width: 1, height: 1)
                let nearbyLines = frame.lines.filter {
                    guard $0.confidence >= 0.35 else { return false }
                    if $0.bounds.isEmpty || targetUnionBounds == nil { return true }
                    return localArea.intersects($0.bounds)
                }
                let localJoined = SignParser.normalize(nearbyLines.map(\.text).joined(separator: " "))
                if has(#"[←→↑↓⬅➡⬆⬇]|\b(?:BLOCK|WING|LEVEL|FLOOR)\b"#, localJoined) { return false }
                if has(boardPattern, localJoined) || has(floorMapPattern, localJoined) || has(hasDirectoryCategory ? #"\b(?:DEPARTMENT|STAFF|OFFICES?|LABORATOR|LECTURE|CLASSROOMS)\b|办公室|实验室|阶梯教室"# : "$^", localJoined) { return false }
                if has(nonPlateNoticePattern, localJoined) || SignParser.isEquipmentLabel(localJoined) || isRestriction(localJoined) { return false }
                switch target {
                case .facility:
                    return !result.signboard
                case .room(let code):
                    if cleanSharedSlashPlaque { return true }
                    let localRooms = SignParser.plausibleWayfindingRoomCodes(in: nearbyLines.map(\.text), keeping: code)
                    return !localRooms.isEmpty && localRooms.allSatisfy { SignParser.roomCodeMatchesFlexible($0, target: code) }
                case .named:
                    return false
                }
            }()
            let distinctOrderedRooms = offlineRelaxed
                ? SignParser.plausibleWayfindingRoomCodes(in: ordered, keeping: explicitTargetRoom)
                : SignParser.distinctRoomCodes(in: ordered)
            let singleMatchingRoomInOrdered: Bool = {
                guard case .room(let code) = target else { return false }
                if offlineRelaxed {
                    if cleanSharedSlashPlaque { return true }
                    return !distinctOrderedRooms.isEmpty && distinctOrderedRooms.allSatisfy { SignParser.roomCodeMatchesFlexible($0, target: code) }
                }
                return distinctOrderedRooms == [code]
            }()
            if frame.reading.kind == .range {
                result.target = .listed(site)
                result.rangeEvidence = frame.reading.evidence
            } else if let matchedRange = result.roomRanges.first(where: \.containsTarget) {
                result.target = .listed(site)
                result.rangeEvidence = matchedRange.text
            } else if isPlateCandidate && hasConfidentTargetLine && extra.isEmpty && !lowContext && !result.signboard && site == RouteSite() {
                result.target = .plate
            } else if cleanSharedSlashPlaque {
                result.target = .plate
            } else if localPlaqueClean && (frame.reading.kind != .directory || (targetUnionBounds != nil && !result.signboard)) {
                result.target = .plate
            } else if case .room(let code) = target, hasConfidentTargetLine, !result.signboard, !result.restricted, site == RouteSite(),
                      frame.reading.kind != .directory,
                      !has(nonPlateNoticePattern, SignParser.normalize(context)),
                      !SignParser.isEquipmentLabel(context),
                      context.range(of: #"[0-2]?[0-9]\s*[:：]\s*[0-5][0-9]"#, options: .regularExpression) == nil,
                      singleMatchingRoomInOrdered,
                      !has(#"[←→↑↓⬅➡⬆⬇]|\b(?:BLOCK|WING|LEVEL|FLOOR)\b"#, SignParser.normalize(frame.lines.filter { $0.confidence >= 0.30 }.map(\.text).joined(separator: " "))),
                      (offlineRelaxed
                          ? Set(SignParser.plausibleWayfindingRoomCodes(in: frame.lines.filter { $0.confidence >= 0.30 }.map(\.text), keeping: code).compactMap { SignParser.roomParts($0)?.number }).count <= 1
                          : SignParser.distinctRoomCodes(in: frame.lines.filter { $0.confidence >= 0.30 }.map(\.text)).count <= 1),
                      (printedRoomPair(in: frame.lines.filter { $0.confidence >= 0.65 }).map {
                          sameInscription($0.number.text, code) || (offlineRelaxed && SignParser.roomCodeMatchesFlexible($0.number.text, target: code))
                       } == true
                       || (isPlateCandidate && extra.count <= 3 && extra.allSatisfy { row in
                           row.count <= 36 && row.rangeOfCharacter(from: .decimalDigits) == nil
                               && arrows(row).isEmpty && !has(boardPattern, row) && !has(nonPlateNoticePattern, row)
                               && !isRestriction(row) && floorTokens(row).isEmpty
                       })) {
                result.target = .plate
            } else if !result.signboard && site == RouteSite() { result.target = .mention }
            else { result.target = .listed(site) }
        }
        if result.target == .ambiguous, !conflict {
            result.choices = entries.reduce(into: []) { choices, site in
                let choice = RouteChoice(name: target.text, site: site)
                if !choices.contains(choice) { choices.append(choice) }
            }
        } else if result.target != nil { result.choices = [] }
        if result.target == nil, case .room = target, frame.reading.kind == .range {
            result.target = .listed(RouteSite())
            result.rangeEvidence = frame.reading.evidence
        } else if result.target == nil, case .room = target, let matchedRange = result.roomRanges.first(where: \.containsTarget) {
            result.target = .listed(RouteSite(arrow: matchedRange.arrow))
            result.rangeEvidence = matchedRange.text
        }
        if result.target == nil, frame.reading.kind == .directory { result.target = .mention }
        // A directory with a highlighted row read below threshold must never be promoted to a local plate,
        // EXCEPT a genuine standalone slash-paired double-room door plaque (e.g. `FB257/FB259`) with zero directory clues!
        let allowSlashDoorPlate: Bool = {
            guard offlineRelaxed, !result.signboard, case .room(let code) = target else { return false }
            if rowsWithRoomsCount == 1, allWeakRooms.count == 2, ordered.contains(where: { isSharedSlashDoorPlaque($0, for: code) }) {
                return true
            }
            // Dual-code door plaque printing the SAME room number in old+new formats (`B363` + `SB363`).
            return !allWeakRooms.isEmpty && allWeakRooms.allSatisfy { SignParser.roomCodeMatchesFlexible($0, target: code) }
        }()
        if result.target == .plate && frame.reading.kind == .directory && !allowSlashDoorPlate { result.target = .mention }
        if landmarkDirections.count == 1 { result.onward = landmarkDirections.first }
        if let chosen = transportRows.first(where: { $0.0 == "电梯" }) ?? transportRows.first,
           !(result.signboard && chosen.1 == nil), Set(transportRows.filter { $0.0 == chosen.0 }.map(\.1)).count == 1 {
            result.transfer = chosen.0; result.transferArrow = chosen.1
        }
        if !result.signboard, result.currentLevel == nil, !ordered.isEmpty,
           !SignParser.isEquipmentLabel(context), !SignParser.isNoiseOrPosterLine(context),
           !has(#"[←→↑↓⬅➡⬆⬇]|\b(?:LEVEL|FLOOR|BLOCK|WING)\b"#, SignParser.normalize(weakContext)),
           (offlineRelaxed
               ? Set(SignParser.plausibleWayfindingRoomCodes(in: frame.lines.filter { $0.confidence >= 0.30 }.map(\.text)).compactMap { SignParser.roomParts($0)?.number }).count <= 1
               : SignParser.distinctRoomCodes(in: frame.lines.filter { $0.confidence >= 0.30 }.map(\.text)).count <= 1),
           ordered.allSatisfy({ ["ROOM","CLASSROOM","教室"].contains($0) || SignParser.analyze([SignLine($0)], for: .room("00000")).kind == .neighbor }),
           ordered.compactMap({ row -> String? in
               let reading = SignParser.analyze([SignLine(row)], for: .room("00000")); return reading.kind == .neighbor ? reading.evidence : nil
           }).count >= 1 {
            let candidate = ordered.map { SignParser.analyze([SignLine($0)], for: .room("00000")) }.first { $0.kind == .neighbor }?.evidence
            if let candidate, (!offlineRelaxed || !SignParser.plausibleWayfindingRoomCodes(in: [candidate], keeping: explicitTargetRoom).isEmpty) {
                if case .room(let wanted) = target, (offlineRelaxed ? SignParser.roomCodeMatchesFlexible(candidate, target: wanted) : (candidate == wanted)) {
                    // Target room already handled above; never record target itself as nearbyRoom!
                } else {
                    result.nearbyRoom = candidate
                }
            }
        }
        // Real campus plaques pair a room code with its room function title (e.g. "SB323 / Storeroom", "BSG35 / Stationery Room"),
        // a dual campus tag ("B363 / SB3MW1"), a slash double-door ("FB257/FB259"), or a QR booking caption ("ROOM - BSG33").
        if result.nearbyRoom == nil, result.target == nil, !result.signboard, !SignParser.isEquipmentLabel(context), !SignParser.isNoiseOrPosterLine(context) {
            let minPlaqueConf: Float = offlineRelaxed ? 0.45 : 0.78
            let lines = frame.lines.filter { $0.confidence >= minPlaqueConf }.map { SignParser.normalize($0.text).filter { !$0.isWhitespace } }
            let headers = ["ROOM-", "ROOM:", "教室:", "房间:", "房間:"]
            let named = Set(lines.compactMap { line -> String? in
                guard let header = headers.first(where: line.hasPrefix) else { return nil }
                let code = String(line.dropFirst(header.count))
                return code.first?.isLetter == true && code.range(of: #"^[A-Z]{1,3}[0-9]{1,5}[A-Z]{0,2}$"#, options: .regularExpression) != nil ? code : nil
            })
            let standalonePattern = offlineRelaxed ? #"^[A-Z]{0,3}[0-9]{2,5}[A-Z]{0,2}$"# : #"^[A-Z]{1,3}[0-9]{1,5}[A-Z]{0,2}$"#
            let standalone = Set(lines.filter { $0.range(of: standalonePattern, options: .regularExpression) != nil })
            if !result.restricted, named.count == 1, named == standalone {
                result.nearbyRoom = named.first
            } else if case .room(let wanted) = target,
                      let wantedParts = SignParser.roomParts(wanted),
                      frame.reading.kind != .range,
                      !has(#"自习|海报|培训|讲座|\b(?:SELF[- ]?STUDY|POSTER|TRAINING|EVENT)\b"#, SignParser.normalize(context)),
                      !has(#"[←→↑↓⬅➡⬆⬇]|\b(?:LEVEL|FLOOR|BLOCK|WING)\b"#, SignParser.normalize(weakContext)) {
                let allPlausibleWeak = offlineRelaxed
                    ? SignParser.plausibleWayfindingRoomCodes(in: frame.lines.filter { $0.confidence >= 0.30 }.map(\.text), keeping: wanted)
                    : SignParser.distinctRoomCodes(in: frame.lines.filter { $0.confidence >= 0.30 }.map(\.text))
                let distinctWeakNumbers = Set(allPlausibleWeak.compactMap { SignParser.roomParts($0)?.number })
                let isSharedNeighborDoor: Bool = {
                    guard offlineRelaxed, rowsWithRoomsCount == 1, distinctWeakNumbers.count == 2 else { return false }
                    return ordered.contains { row in
                        row.range(of: #"^[A-Z]{0,3}[0-9]{2,4}[A-Z]?\s*/\s*[A-Z]{0,3}[0-9]{2,4}[A-Z]?$"#, options: .regularExpression) != nil
                    }
                }()
                if (offlineRelaxed ? (distinctWeakNumbers.count <= 1 || isSharedNeighborDoor) : allPlausibleWeak.count <= 1) {
                    let orderedCodes = (offlineRelaxed
                        ? SignParser.plausibleWayfindingRoomCodes(in: ordered, keeping: wanted)
                        : SignParser.distinctRoomCodes(in: ordered)
                    ).filter {
                        !(offlineRelaxed ? SignParser.roomCodeMatchesFlexible($0, target: wanted) : ($0 == wanted))
                    }.sorted()
                    // Prefer the prefixed form (e.g. `SB363` over `363`) when dual-code or slash-paired.
                    let chosenCandidate = orderedCodes.max(by: { $0.count < $1.count })
                    if (offlineRelaxed ? (!orderedCodes.isEmpty && (distinctWeakNumbers.count <= 1 || isSharedNeighborDoor)) : (orderedCodes.count == 1)),
                       let candidate = chosenCandidate,
                       let parts = SignParser.roomParts(candidate) {
                        if offlineRelaxed {
                            let crossBlockValid = !parts.prefix.isEmpty && parts.number >= 100 && SignParser.isPlausibleBuildingPrefix(parts.prefix)
                            let validPlaqueToken = standalone.contains(candidate) || crossBlockValid || isSharedNeighborDoor
                            let sameDigitClass = parts.prefix.isEmpty == wantedParts.prefix.isEmpty || (parts.number >= 100 && wantedParts.number >= 100)
                            if validPlaqueToken && sameDigitClass && (crossBlockValid || SignParser.compatibleRoomPrefix(parts.prefix, wantedParts.prefix, allowUnprefixed: true)) {
                                result.nearbyRoom = candidate
                            }
                        } else if standalone.contains(candidate),
                                  (!wantedParts.prefix.isEmpty && parts.prefix == wantedParts.prefix) || (named == [candidate]) {
                            result.nearbyRoom = candidate
                        }
                    }
                }
            }
        }
        if offlineRelaxed, result.target == nil, case .facility(let wanted) = target,
           wanted == .mensRestroom || wanted == .womensRestroom {
            let opposite: Facility = wanted == .mensRestroom ? .womensRestroom : .mensRestroom
            if ordered.contains(where: { matches($0, destination: .facility(opposite)) }) {
                result.oppositeFacility = opposite
            }
        }
        if !result.signboard, portals.count == 1, let (name, directions) = portals.first, directions.count <= 1 {
            result.portal = name; result.portalArrow = directions.first
        }
        // Cross-block directional board matching (e.g. "← Block D" / "D区 →" / "SD →" when looking for SD305).
        if result.target == nil, case .room(let wanted) = target {
            let block = SignParser.buildingBlock(forRoom: wanted)
            let letter = SignParser.blockLetter(forRoom: wanted)
            for line in frame.lines where line.confidence >= 0.30 && !SignParser.isNoiseOrPosterLine(line.text) {
                let norm = SignParser.normalize(line.text)
                let lineArrows = arrows(norm)
                guard lineArrows.count == 1, let arrow = lineArrows.first else { continue }
                let matchesLetter = letter.map { l in
                    let trimmed = norm.trimmingCharacters(in: .whitespaces)
                    return has(#"\b(?:BLOCK|WING|BLDG|BUILDING|ZONE)\s*\#(l)\b|\b\#(l)\s*(?:BLOCK|WING|BLDG|BUILDING|ZONE)\b|\#(l)\s*(?:区|區|栋|棟|座|楼|樓)"#, norm)
                        || has(#"^(?:[←→↑↓⬅➡⬆⬇]\s*\#(l)|\#(l)\s*[←→↑↓⬅➡⬆⬇])$"#, trimmed)
                } ?? false
                let matchesBlock = block.map { b in
                    b.count >= 2 && has(#"\b\#(b)\b(?:\s*(?:BLOCK|WING|BUILDING|区|區|楼|樓))?"#, norm)
                } ?? false
                if matchesLetter || matchesBlock {
                    result.blockHintLabel = letter.map { "Block \($0)（\(block ?? $0)区）" } ?? (block ?? wanted)
                    result.blockHintArrow = arrow
                    break
                }
            }
            if offlineRelaxed, result.blockHintArrow == nil {
                for line in frame.lines where line.confidence >= 0.50 && line.bounds.height >= 0.045 {
                    let trimmed = SignParser.normalize(line.text).trimmingCharacters(in: .whitespacesAndNewlines)
                    if ["A", "B", "C", "D"].contains(trimmed) {
                        result.wallBlockLetter = trimmed
                        break
                    }
                }
            }
        }
        // A same-frame plaque must not hide the independent scene classification. Geometry is
        // only an image-space clue and still enters the usual confirmation/voting path.
        result.scene = frame.scene
        let publicHere = #"(?:您在此|你在此|当前位置|所在位置|目前位于)[\s:：·-]*(?:公共)?(?:走廊|通廊|大堂)|\b(?:YOU ARE HERE|CURRENT LOCATION)[\s:·-]*(?:(?:PUBLIC|MAIN|NORTH|EAST|SOUTH|WEST)\s+)?(?:CORRIDOR|HALLWAY|LOBBY)\b"#
        if ordered.contains(where: { arrows($0).isEmpty && has(publicHere, $0) }) {
            result.scene.setting = frame.scene.setting == .room ? nil : .publicCorridor
        }
        return result
    }
    private static func transitName(_ text: String) -> String? {
        let value = key(text)
        if ["电梯","電梯","客梯","无障碍电梯","LIFT","LIFTS","ELEVATOR","ELEVATORS"].contains(value) { return "电梯" }
        if ["楼梯","樓梯","STAIRS","STAIRCASE"].contains(value) { return "楼梯" }
        if ["扶梯","自动扶梯","ESCALATOR","ESCALATORS"].contains(value) { return "扶梯" }
        return nil
    }
}

extension Landmark {
    /// Screen text. The speech layer applies SignReading.spoken to this string.
    func signReadout(at pose: FramePose, target: String) -> String? {
        let lifetime = 0..<Self.signLifetime
        guard kind == .sign, pose.id.sameWorld(last.id), pose.normal,
              lifetime.contains(pose.time - last.time),
              let destination = Destination(wayfinding: target) else { return nil }
        let recent = lifetime.contains(pose.time - (signObservedAt ?? last.time))
        let local = lifetime.contains(pose.time - (labelObservedAt ?? last.time)) ? label : nil
        guard let fact = WayfindingParser.rememberedFact(recent ? sign : nil, local: local,
                                                         conflicting: recent && signConflict, for: destination) else { return nil }
        let capture = lastReadPose
        let sameStation = (pose.position - capture.position).length <= 0.38
        guard sameStation || point != nil, let angle = bearing(at: pose), angle.isFinite else {
            return "位置已变化，请转动手机重新查看标牌。"
        }
        if let footprint = projectedBox(at: pose), footprint.valid {
            let x = footprint.center.0
            let side = x < 0.38 ? "左侧" : (x > 0.62 ? "右侧" : "前方")
            // A fresh inscription can survive a pan, or be reacquired using a triangulated point.
            if pose.time - capture.time <= 2, sameStation || abs(angle) <= 18 {
                return "手机\(side)有标牌。" + fact
            }
            // Delayed OCR describes its capture. Only recall it while the phone still has that view.
            if sameStation, pose.sameView(as: capture, within: 12) {
                return "刚才在手机\(side)读到标牌。" + fact
            }
        }
        guard abs(angle) > 18 else { return "请转动手机重新查看标牌。" }
        let side = abs(angle) >= 165 ? "后方" : (angle < 0 ? "左侧" : "右侧")
        return "请转动手机，查看\(side)的标牌。"
    }
}

extension WayfindingParser {
    private static func inscriptions(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Read a complete identifier and a separate, explicitly labelled copy. No destination
    /// string is available here. A directory, range or partial number cannot supply the pair.
    static func printedRoomPair(in lines: [SignLine]) -> (number: SignLine, caption: SignLine)? {
        guard !lines.contains(where: { isRestriction($0.text) }) else { return nil }
        let id = #"[A-Z]{0,3}[0-9]{1,4}[A-Z]?"#
        let caption = #"^(?:CLASSROOM|ROOM|RM\.?)\s*[-:：]?\s*"#
        func rows(matching pattern: String) -> [SignLine] {
            lines.filter { !$0.bounds.isEmpty && $0.confidence >= 0.3 &&
                SignParser.normalize($0.text).trimmingCharacters(in: .whitespaces)
                    .range(of: pattern, options: .regularExpression) != nil }
        }
        let numbers = rows(matching: "^" + id + "$"), captions = rows(matching: caption + id + "$")
        guard numbers.count == 1, captions.count == 1 else { return nil }
        let number = numbers[0], label = captions[0]
        guard compatibleInscription(number.text, label.text), !number.bounds.intersects(label.bounds),
              max(number.bounds.minX, label.bounds.minX) < min(number.bounds.maxX, label.bounds.maxX) else { return nil }
        return (number, label)
    }

    static func sameInscription(_ lhs: String, _ rhs: String) -> Bool {
        let a = inscriptions(lhs), b = inscriptions(rhs)
        return a.count == b.count && zip(a, b).allSatisfy { sameName($0, $1) }
    }

    static func compatibleInscription(_ lhs: String, _ rhs: String) -> Bool {
        if sameInscription(lhs, rhs) { return true }
        // OCR can include the printed arrow or ROOM prefix while the structured label omits it.
        func legend(_ text: String) -> String {
            var value = SignParser.normalize(text)
            for glyph in SignArrow.allCases { value = value.replacingOccurrences(of: glyph.rawValue, with: " ") }
            return value.replacingOccurrences(of: #"^(?:CLASSROOM|ROOM|RM\.?)\s*[-:：]?\s*(?=[A-Z]{0,3}\d)"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
        let a = inscriptions(lhs).map(legend), b = inscriptions(rhs).map(legend)
        return a.count == 1 && b.count == 1 && !a[0].isEmpty && sameName(a[0], b[0])
    }

    /// Return only grounded identifiers, known symbols and arrows. Arbitrary text on the
    /// sign never becomes free-form speech, a movement command or an arrival event.
    fileprivate static func rememberedFact(_ meaning: SignMeaning?, local: String?, conflicting: Bool, for goal: Destination) -> String? {
        guard meaning != nil || local != nil || conflicting else { return nil }
        let inspect = "请转动手机，核对标识和同一行的文字。"
        let symbol = meaning?.symbol ?? .unknown
        let rows = inscriptions(local ?? meaning?.text ?? "")
        let lines = rows.map { SignLine($0) }
        let reading = SignParser.analyze(lines, for: goal)
        if reading.kind == .restricted || rows.contains(where: isRestriction) {
            return "牌上有限制提示，请核对现场原文。"
        }
        let disagrees = local.map { meaning?.agrees(withLocal: $0) == false } ?? false
        if conflicting || disagrees {
            if local != nil, case .room = goal, reading.kind == .target || reading.kind == .neighbor {
                return "本机读到门牌「\(reading.evidence)」，请核对牌面。"
            }
            return "牌面读数有冲突。" + inspect
        }
        let directory = symbol == .directory || (rows.count > 1 && reading.kind == .range)
        let facts = read(.init(lines: lines, reading: reading), for: goal, landmark: nil, directory: directory)
        let board = facts.signboard
        if facts.target == .ambiguous { return "目录中有不同的目标条目，请移动手机核对同一行。" }
        let matching = rows.filter { matches(SignParser.normalize($0), destination: goal) }
        // The relay sends a separate box per printed row. An arrow on a whole board has no such association.
        let scoped = rows.count <= 1 && (!board || !matching.isEmpty) ? meaning?.arrow : nil
        let rowGlyphs = Set(matching.flatMap { row in SignArrow.allCases.filter { row.contains($0.rawValue) } })
        let evidence = rows.count == 1 ? (local ?? "") + (meaning?.text ?? "") : ""
        let singleRowGlyphs = Set(SignArrow.allCases.filter { evidence.contains($0.rawValue) })
        if rowGlyphs.count > 1 || singleRowGlyphs.count > 1 { return inspect }
        if let scoped, let printed = singleRowGlyphs.first, scoped != printed { return inspect }
        var arrow = rowGlyphs.first ?? scoped
        if !matching.isEmpty {
            var detail = board ? "目录列有" : "牌面文字提到"
            detail += "「\(reading.kind == .range ? reading.evidence : goal.text)」"
            if case .listed(let site) = facts.target, let level = site.level { detail += "，楼层标注为\(level)" }
            if let arrow { detail += "，牌上箭头向\(arrow.words)" }
            return detail + "。"
        }
        if board { return "这是一块目录牌。请移动手机查看目标所在的一行。" }
        // A locally read neighbouring room can establish context when seeking another room.
        if let local, case .room = goal {
            let neighbor = SignParser.analyze([SignLine(local)], for: goal)
            if neighbor.kind == .neighbor { return "附近门牌写有「\(neighbor.evidence)」。" }
        }
        let name: String?
        switch (symbol, goal) {
        case (.elevator, .facility(.lift)), (.exit, .facility(.exit)), (.stairs, .facility(.stairs)),
             (.restroom, .facility(.restroom)), (.restroom, .facility(.mensRestroom)), (.restroom, .facility(.womensRestroom)),
             (.accessible, .facility(.accessibleRestroom)):
            name = goal.text
        case (.accessible, .named(let label)) where label.contains("无障碍") || label.contains("無障礙") || key(label) == "ACCESSIBLE": name = "无障碍"
        case (.clinic, .named(let label)) where ["诊室", "诊所", "门诊", "CLINIC"].contains(key(label)): name = "门诊"
        case (.shop, .named(let label)) where ["商店", "店铺", "SHOP"].contains(key(label)): name = "商店"
        case (.room, .room): return rows.isEmpty ? inspect : nil
        case (.room, _) where goal.isClassroomDoor: return inspect
        default: name = nil
        }
        guard let name else { return nil }
        // If another facility is printed, the icon and text cannot establish one direction.
        let isGoalRestroom: Bool = { if case .facility(let f) = goal { return f.isRestroom }; return false }()
        if Facility.allCases.contains(where: { facility in
            guard goal != .facility(facility) else { return false }
            if isGoalRestroom && facility.isRestroom { return false }
            return SignParser.analyze(lines, for: .facility(facility)).kind != .unclear
        }) { arrow = nil }
        return "牌面有\(name)图标" + (arrow.map { "，牌上箭头向\($0.words)" } ?? "") + "。"
    }

    /// Associate circular chevron badges (`(^)`, `(<)`, `(>)`, `(v)`) and standalone printed arrow glyphs
    /// (in Vision bottom-left normalized coordinates) onto every text row belonging to their horizontal row
    /// or vertical directory section (e.g., `4F DIRECTORY` where one left-column `(^)` or `(<)` badge heads
    /// 3–5 rows such as `Staff Offices EB406-EB438` and `Classrooms EB470 / EB475/EB476/EB480`).
    static func attachSectionBadgeArrows(_ lines: [SignLine], badges: [(arrow: SignArrow, bounds: CGRect)]) -> [SignLine] {
        // Also collect standalone printed arrow tokens from OCR (e.g., boxed `[↑]` on an overhead corridor banner).
        var allBadges = badges.filter { !$0.bounds.isEmpty }
        let arrowGlyphMap: [(String, SignArrow)] = [
            ("←", .left), ("⬅", .left), ("⇦", .left),
            ("→", .right), ("➡", .right), ("⇨", .right),
            ("↑", .ahead), ("⬆", .ahead), ("⇧", .ahead),
            ("↓", .down), ("⬇", .down), ("⇩", .down)
        ]
        for line in lines where line.confidence >= 0.45 && !line.bounds.isEmpty {
            let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count <= 2 else { continue }
            if let (_, arrow) = arrowGlyphMap.first(where: { trimmed.contains($0.0) }) {
                let duplicate = allBadges.contains {
                    $0.arrow == arrow
                        && abs($0.bounds.midX - line.bounds.midX) <= 0.05
                        && abs($0.bounds.midY - line.bounds.midY) <= 0.05
                }
                if !duplicate {
                    allBadges.append((arrow: arrow, bounds: line.bounds))
                }
            }
        }
        guard !allBadges.isEmpty else { return lines }

        let headerLines = lines.filter { line in
            guard line.confidence >= 0.45, !line.bounds.isEmpty else { return false }
            let norm = SignParser.normalize(line.text)
            return isFloorPlate(norm) || has(boardPattern, norm)
        }

        return lines.map { line in
            guard line.confidence >= 0.40, !line.bounds.isEmpty,
                  !SignParser.isNoiseOrPosterLine(line.text) else { return line }
            let norm = SignParser.normalize(line.text)
            // Skip floor plates, board titles, standalone arrows, or lines that already carry an arrow.
            if !arrows(norm).isEmpty || isFloorPlate(norm) || has(boardPattern, norm) { return line }
            let trimmed = norm.trimmingCharacters(in: decoration)
            guard trimmed.count >= 2 else { return line }

            let lb = line.bounds
            // 1. Same-row badge directly to the left (including right-aligned room columns on 2-column directory boards!) or right of this line.
            let sameRow = allBadges.filter { badge in
                let bb = badge.bounds
                let yTol = max(0.036, bb.height * 1.25, lb.height * 1.25)
                guard abs(bb.midY - lb.midY) <= yTol else { return false }
                let leftGap = lb.minX - bb.maxX
                let rightGap = bb.minX - lb.maxX
                let isLeft = leftGap >= -0.03 && leftGap <= 0.68 && !allBadges.contains { other in
                    other.bounds != bb
                        && abs(other.bounds.midY - lb.midY) <= yTol * 1.3
                        && other.bounds.midX > bb.midX + 0.03
                        && other.bounds.maxX <= lb.minX + 0.03
                }
                let isRight = rightGap >= -0.03 && rightGap <= 0.18
                return isLeft || isRight
            }
            if let bestSameRow = sameRow.min(by: {
                let da = min(abs(lb.minX - $0.bounds.maxX), abs($0.bounds.minX - lb.maxX))
                let db = min(abs(lb.minX - $1.bounds.maxX), abs($1.bounds.minX - lb.maxX))
                return da < db
            }) {
                return SignLine(line.text + " " + bestSameRow.arrow.rawValue, confidence: line.confidence, bounds: line.bounds)
            }

            // 2. Left-column section badge heading multiple stacked lines below it across BOTH columns of a directory board
            // (e.g. `2F DIRECTORY` where `(>)`, `(<)`, `(^)` sit on the left and room numbers `FB296 / FB208 / FB251 / FB257/FB259` sit on the right),
            // strictly partitioned at the next lower badge so arrows NEVER bleed into the section below!
            let sectionCandidates = allBadges.filter { badge in
                let bb = badge.bounds
                let leftGap = lb.minX - bb.maxX
                guard leftGap >= -0.03 && leftGap <= 0.68 else { return false }
                let dy = bb.midY - lb.midY
                guard dy >= -0.025 && dy <= 0.24 else { return false }
                // Reject if another badge in the same left margin sits vertically between this badge and `line`!
                let separatedByLowerBadge = allBadges.contains { other in
                    guard other.bounds != bb else { return false }
                    let sameMargin = abs(other.bounds.midX - bb.midX) <= 0.14 || other.bounds.maxX <= lb.minX + 0.03
                    return sameMargin
                        && other.bounds.midY < bb.midY - 0.022
                        && other.bounds.midY >= lb.minY - 0.015
                }
                guard !separatedByLowerBadge else { return false }
                // Reject if a floor/board header sits vertically between the badge and this row.
                let separatedByHeader = headerLines.contains { hdr in
                    hdr.bounds.midY < bb.midY && hdr.bounds.midY > lb.midY
                        && abs(hdr.bounds.midX - lb.midX) <= 0.55
                }
                return !separatedByHeader
            }
            if let bestSection = sectionCandidates.min(by: { ($0.bounds.midY - lb.midY) < ($1.bounds.midY - lb.midY) }) {
                return SignLine(line.text + " " + bestSection.arrow.rawValue, confidence: line.confidence, bounds: line.bounds)
            }
            return line
        }
    }
}
