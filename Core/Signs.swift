import Foundation
import CoreGraphics

struct SignLine: Equatable {
    let text: String
    let confidence: Float
    let bounds: CGRect

    init(_ text: String, confidence: Float = 1, bounds: CGRect = .zero) {
        self.text = text
        self.confidence = confidence
        self.bounds = bounds
    }
}

struct FrameResult: Equatable {
    let lines: [SignLine]
    let reading: SignReading
    var scene = SceneClues()
}

enum Facility: String, CaseIterable {
    case lift = "电梯", exit = "出口", stairs = "楼梯"
    case mensRestroom = "男洗手间", womensRestroom = "女洗手间", accessibleRestroom = "无障碍洗手间"
    case restroom = "洗手间"

    var isRestroom: Bool {
        switch self {
        case .restroom, .mensRestroom, .womensRestroom, .accessibleRestroom: return true
        default: return false
        }
    }

    var aliases: [String] {
        switch self {
        case .lift: return ["电梯", "電梯", "LIFT", "LIFTS", "ELEVATOR", "ELEVATORS"]
        case .exit: return ["出口", "安全出口", "紧急出口", "EXIT", "EMERGENCY EXIT", "WAY OUT"]
        case .stairs: return ["楼梯", "樓梯", "安全楼梯", "STAIRS", "STAIR", "STAIRCASE", "STAIRWAY"]
        case .mensRestroom: return ["男洗手间", "男卫生间", "男厕", "男厕所", "男洗手間", "男衛生間", "男廁", "男廁所", "MEN", "MENS", "MEN'S", "MALE", "GENTS", "GENTLEMEN", "MEN'S RESTROOM", "MEN RESTROOM", "MEN'S TOILET", "MALE TOILET", "MALE WASHROOM", "MEN'S WASHROOM"]
        case .womensRestroom: return ["女洗手间", "女卫生间", "女厕", "女厕所", "女洗手間", "女衛生間", "女廁", "女廁所", "WOMEN", "WOMENS", "WOMEN'S", "FEMALE", "LADIES", "WOMEN'S RESTROOM", "WOMEN RESTROOM", "WOMEN'S TOILET", "FEMALE TOILET", "FEMALE WASHROOM", "WOMEN'S WASHROOM"]
        case .accessibleRestroom: return ["无障碍洗手间", "无障碍卫生间", "无障碍厕所", "无障碍厕", "无障碍", "残障洗手间", "残障卫生间", "残障厕", "無障礙洗手間", "無障礙衛生間", "ACCESSIBLE RESTROOM", "ACCESSIBLE TOILET", "ACCESSIBLE WASHROOM", "DISABLED TOILET", "DISABLED RESTROOM", "DISABLED", "DISABLE", "ACCESSIBLE", "WHEELCHAIR", "HANDICAP RESTROOM", "HANDICAP"]
        case .restroom: return ["洗手间", "卫生间", "洗手間", "衛生間", "男女洗手间", "公共洗手间", "厕所", "廁所", "RESTROOM", "RESTROOMS", "TOILET", "TOILETS", "WC", "WASHROOM", "WASHROOMS"]
        }
    }
}

enum Destination: Equatable {
    case room(String), facility(Facility), named(String)

    init?(_ input: String) {
        var value = SignParser.normalize(input).trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count <= 100 else { return nil }
        value = value.replacingOccurrences(of: #"[。.!！?？]+$"#, with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: #"^(?:请帮我找|請幫我找|帮我找|幫我找|我想找|我要找|我想去|我要去|请找|請找|寻找|尋找|找|去|(?:FIND|LOOK FOR)\s+)\s*"#, with: "", options: .regularExpression)
        if let facility = Facility.allCases.first(where: { $0.aliases.contains(value) }) {
            self = .facility(facility)
        } else if let id = Self.roomID(fromEntry: value) {
            self = .room(id)
        } else { return nil }
    }

    /// Only user entry accepts spoken number forms. Printed identifiers keep their exact spelling.
    private static func roomID(fromEntry text: String) -> String? {
        let prefixes = #"^(?:(?:ROOM|CLASSROOM|RM\.?)\s+|(?:房间号|房間號|房号|房號|房间|房間|教室)\s*)"#
        let suffixes = #"\s*(?:[号號]?(?:教室|房间|房間|室)|[号號])$"#
        let value = text.replacingOccurrences(of: prefixes, with: "", options: .regularExpression)
            .replacingOccurrences(of: suffixes, with: "", options: .regularExpression)
        let digitNames = Array("零一二三四五六七八九")
        let normalized = value.replacingOccurrences(of: "〇", with: "零").replacingOccurrences(of: "幺", with: "一")
            .replacingOccurrences(of: "两", with: "二").replacingOccurrences(of: "兩", with: "二").replacingOccurrences(of: "萬", with: "万")
        var id = normalized
        if let span = normalized.range(of: #"[零一二三四五六七八九十百千万]+"#, options: .regularExpression), normalized[span].contains(where: { "十百千万".contains($0) }) {
            let words = String(normalized[span])
            guard normalized[..<span.lowerBound].allSatisfy({ $0.isASCII && $0.isUppercase }),
                  normalized[span.upperBound...].allSatisfy({ $0.isASCII && $0.isUppercase }) else { return nil }
            let format = NumberFormatter()
            format.locale = Locale(identifier: "zh_CN")
            format.numberStyle = .spellOut
            // The round trip rejects truncated or ambiguous phrases such as 三百五.
            guard let number = format.number(from: words), (1...99999).contains(number.intValue),
                  let canonical = format.string(from: number),
                  canonical.replacingOccurrences(of: "两", with: "二").replacingOccurrences(of: "〇", with: "零") == words else { return nil }
            id.replaceSubrange(span, with: number.stringValue)
        } else {
            id = normalized.map { character in digitNames.firstIndex(of: character).map(String.init) ?? String(character) }.joined()
        }
        return SignParser.fullRoom.firstMatch(in: id, range: NSRange(id.startIndex..., in: id)) == nil ? nil : id
    }

    var text: String {
        switch self { case .room(let value), .named(let value): return value; case .facility(let item): return item.rawValue }
    }
}

enum SignKind: String { case target, facility, range, directory, mention, restricted, neighbor, unclear }

struct SignReading: Equatable {
    let kind: SignKind
    let evidence: String
    var isMatch: Bool { kind == .target || kind == .facility }
    static let unclear = SignReading(kind: .unclear, evidence: "")

    var title: String {
        switch kind {
        case .target: return "读到目标房号"
        case .facility: return "读到设施标识"
        case .range: return "范围包含目标"
        case .directory: return "目录提到目标"
        case .mention: return "文字提到目标"
        case .restricted: return "读到限制提示"
        case .neighbor: return "读到其他房号"
        case .unclear: return "暂未读清"
        }
    }
    func sentence(for target: Destination) -> String {
        let code = Self.spoken(target.text)
        switch kind {
        case .target: return "标识上读到\(code)，请确认门牌。"
        case .facility: return "标识上读到\(target.text)，请核对现场标识。"
        case .range: return "标识写着\(Self.spoken(evidence))，这个范围包含目标号码。"
        case .directory: return "这张目录提到\(code)，请继续核对独立标识。"
        case .mention: return "文字里出现\(code)，请确认标牌。"
        case .restricted: return "画面里同时读到\(target.text)和限制提示，请核对现场原文。"
        case .neighbor: return "读到\(Self.spoken(evidence))，正在找\(code)。"
        case .unclear: return "暂未读清。请站定，缓慢调整手机角度，或寻求现场协助。"
        }
    }
    static func spoken(_ text: String) -> String {
        let digits = Array("零一二三四五六七八九")
        return text.map { c in
            if c.isASCII, let n = c.wholeNumberValue, (0...9).contains(n) { return String(digits[n]) }
            return c == "–" ? "到" : String(c)
        }.joined()
    }
}

struct RoomRangeClue: Equatable, Codable {
    let first: String
    let last: String
    let arrow: SignArrow?
    let containsTarget: Bool

    var text: String { "\(first)–\(last)" }
}

/// Layout, not the target number, is the only input to the optional Core ML context classifier.
struct LayoutFeatures {
    let numbers: Int, lines: Int, separators: Int, directoryWords: Int
    var values: [String: Int] { ["numbers": numbers, "lines": lines, "separators": separators, "directoryWords": directoryWords] }
}

struct SignParser {
    private static let token = #"[A-Z]{0,3}[0-9]{1,5}[A-Z]{0,2}"#
    private static let boundaryStart = #"(?<![A-Z0-9])"#, boundaryEnd = #"(?![A-Z0-9])"#
    static let fullRoom = try! NSRegularExpression(pattern: "^" + token + "$")
    private static let rooms = try! NSRegularExpression(pattern: boundaryStart + token + boundaryEnd)
    private static let ranges = try! NSRegularExpression(pattern: boundaryStart + "(" + token + #")\s*(?:[-–—~至到]|\bTO\b)\s*("# + token + ")" + boundaryEnd)
    private static let door = try! NSRegularExpression(pattern: #"^\s*(?:(?:ROOM|RM\.?|CLASSROOM|教室|房间|房間|室)\s*)?("# + token + #")(?:\s*(?:室|教室|房间|房間))?\s*$"#)
    private static let parts = try! NSRegularExpression(pattern: #"^([A-Z]*)([0-9]+)([A-Z]*)$"#)
    private static let rangeGlue = try! NSRegularExpression(pattern: #"(?:[-–—~至到]|\bTO)\s*$|^\s*(?:[-–—~至到]|TO\b)"#)
    private static let phoneOrLongID = try! NSRegularExpression(pattern: #"(?<![A-Z0-9])(?:0[0-9]{2,3}\s*[-–—]\s*[0-9]{6,8}|[0-9]{3,4}\s*[-–—]\s*[0-9]{7,8}|[0-9]{6,14})(?![A-Z0-9])"#)
    private static let clockTime = try! NSRegularExpression(pattern: #"(?<![A-Z0-9])[0-2]?[0-9]\s*[:：]\s*[0-5][0-9](?:\s*[-–—~至到]\s*[0-2]?[0-9]\s*[:：]\s*[0-5][0-9])?(?![A-Z0-9])"#)
    private static let unitQuantity = try! NSRegularExpression(pattern: #"(?<![A-Z0-9])[0-9]{1,5}\s*(?:KG|PERS\.?|PERSON|PEOPLE|人|年|月|日|CM|MM|KM|HZ|DB|KW|ML|%)(?![A-Z0-9])"#)
    private static let equipmentNotice = try! NSRegularExpression(pattern: #"(?:RATED\s+LOAD|RATED\s+PASSENGER|ELEVATOR\s+SERVICE|EMERGENCY\s+CONTACT|特种设备|额定载重|额定载荷|救援联系|校园服务中心)"#)
    private static let brandingHeaderNotice = try! NSRegularExpression(pattern: #"(?:XI['’`]?AN\s+J[IL1]AOTONG[- ]*L[IL1]VERPOO[LF](?:\s+UN[IL1]VERS[IL1]TY)?|西[交文实受天]利[物や]?[浦满滿][大文][学學]|礼物浦|J[IL1]AOTONG|L[IL1]VERPOO[LF]|YTIAZEVINU|XJTLU(?![- ]?SCIENCE))"#)
    private static let noiseOrPosterNotice = try! NSRegularExpression(pattern: #"(?:FIRE\s*HYDRA?N?T|HYDRAST|FIRE\s*TELE?PHONE|FIRE\s*ALARM|EXTINGUISHER|PROHIBITED\s+BEFORE\s+FIRE|消[防火]栓|销火栓|火[警丰豐][电電][话話活]|灭火[器品]?|严禁堆物|POSTER\s*EXHIBITION|RESEARCH\s*POSTER|POSER\s+ETISITON|RESEARTH\s+POSER|课题海报|标题海|深题海|海报展|学术海报|科研论文|期刊论文|奖励奖项|荣誉证书|近期活动|实验服|严禁饮食|EXHIBITION|JOURNAL\s+ARTICLES|RECENT\s+PUBLICATIONS?|UNIVERSITY\s+PUBLICATIONS?|SYNTEGRATIVE|AWARD\s*&\s*HONOR|HONORS?\s+AND\s+AWARDS?|CERTIFICATE\s+OF|PARTICIPATION|IMPLEMENTATION\s+ROADMAP|EVOLUTIONARY\s+ANALYSIS|PRELIMINARY\s+RESULTS?|RIBOSOME|ESCHERICHIA|E\.\s*COLI|RECOMBINANT|PROMOTER\s+SPACER|NEURAL[- ]NETWORK|TARGETED\s+DELIVERY|PLATFORM\s+FOR|WEAR\s+YOUR\s+LAB\s+COAT|CHEW\s+GUM|DRINK,?\s+OR\s+EAT|WHILE\s+WORKING\s+IN\s+THE\s+LAB|BIOSAFETY|IGEM|XJTLU[- ]?SCIENCE|小程序|公众号|校友专属|西浦校友|扫码|二维码|欢迎关注|社团招新|WECHAT|MINI\s*PROGRAM|QR\s*CODE|RESEARCH\s+CENT(?:ER|RE)|ASSISTANT\s+PROFESSOR|ASSOCIATE\s+PROFESSOR|ASSOCIATE\s+DIRECTOR|POSTDOC(?:TORAL)?|SENIOR\s+TECHNICIAN|\bPH\.?D\.?\b|\bNOTICE\s+BOARD\b|\bOFFICE\s+HOURS?\b|CAPTAIN\s+BIRD|博德船长|LIGHT\s+AND\s+WINGS|博学明道|笃行任事|LABA\s+DIENA|MERHABA|BONJOUR|GUTEN\s+TAG|XIN\s+CHAO|NATIVE\s+LANGUAGE|\bSZIA\b|\bCZESC\b|\bHALLO\b|\bCIAO\b|EDUCATE\s+TECHNICAL|MANAGERIAL\s+PROFESSIONALS|RESEARCH[- ]LED\s+INTERNATIONAL|(?:R?E?SEARCH|H)\s+STRATEG|西浦科研|科研战[略路]|WHAT\s+SUPPORT\s+IS\s+NEED|FIVE[- ]*(?:YEAR|TEAR)|RESEARCH\s+ETHIC|SOCIALIST\s+RULE\s+OF\s+LAW|DEVELOPING\s+RESEARCH|CONSTRUCTING\s+RESEARCH|NURTURING\s+ENTREPRENEUR|AT\s+THE\s+CORE\s+OF|研究伦理|二十大报告|产教融合|科教融汇|战略|SCIENTIFIC\s+ENGLISH|IMPROVE\s+YOUR\s+SCI|\bALC\b|SPEAKEASY|ENGLISH\s+LANGUAGE|ACADEMIC\s+SKILLS|FOR\s+[A-Z0-9]{2,6}\s+USE\s+ONLY|AY2[0-9]/2[0-9]|蓝色西浦|红五星|党建与?思想政治|思想政治教育|科教创新区|独墅湖科教)"#)
    private static let staffBioWallCue = try! NSRegularExpression(pattern: #"(?:RESEARCH\s+CENT(?:ER|RE)|ASSISTANT\s+PROFESSOR|ASSOCIATE\s+PROFESSOR|ASSOCIATE\s+DIRECTOR|POSTDOC(?:TORAL)?|SENIOR\s+TECHNICIAN|\bPH\.?D\.?\b|\b(?:DR|PROF)\.?\s+[A-Z]{2,}|\bNOTICE\s+BOARD\b|\bOFFICE\s+HOURS?\b|\bMON\s+TUE\s+WED\b|CAPTAIN\s+BIRD|博德船长|LIGHT\s+AND\s+WINGS|博学明道|笃行任事|LABA\s+DIENA|MERHABA|BONJOUR|GUTEN\s+TAG|XIN\s+CHAO|LIVERBIRD|UNIVERSITY\s+PUBLICATIONS?|SYNTEGRATIVE|NATIVE\s+LANGUAGE|\bSZIA\b|\bCZESC\b|\bHALLO\b|\bCIAO\b|\bHOLA\b|EDUCATE\s+TECHNICAL|MANAGERIAL\s+PROFESSIONALS|(?:R?E?SEARCH|H)\s+STRATEG|西浦科研|科研战[略路]|WHAT\s+SUPPORT\s+IS\s+NEED|FIVE[- ]*(?:YEAR|TEAR)|RESEARCH\s+ETHIC|SOCIALIST\s+RULE\s+OF\s+LAW|DEVELOPING\s+RESEARCH|AT\s+THE\s+CORE\s+OF|研究伦理|二十大报告|SCIENTIFIC\s+ENGLISH|IMPROVE\s+YOUR\s+SCI|\bALC\b|SPEAKEASY|ENGLISH\s+LANGUAGE|ACADEMIC\s+SKILLS|蓝色西浦|红五星|党建与?思想政治|思想政治教育|科教创新区)"#)
    private static let nonWayfindingPosterTokens: Set<String> = [
        "110", "119", "120", "122", "911", "999",
        "ECOLI", "TNBC", "IGEM", "CAS9", "DNA", "RNA", "MRNA", "TRNA", "RRNA", "ATP", "PCR", "GFP",
        "FIG1", "FIG2", "FIG3", "FIG4", "FIG5", "FIG6",
        "B12", "H2O", "CO2", "T4", "T7", "P53", "PH7", "2D", "3D", "4G", "5G", "A3", "A4"
    ]
    private static let directoryWords = ["目录", "索引", "索引图", "平面图", "疏散图", "楼层概览", "楼层导览", "楼层索引", "房间列表", "房間列表", "房号列表", "房號列表", "一览", "導覽", "導引", "DIRECTORY", "INDEX", "DIRECTORIES", "FLOOR PLAN", "ROOM LIST", "EXIT PLAN", "EVACUATION"]
    // A restriction elsewhere on the same sign warrants caution. Its scope can be ambiguous.
    private static let facilityRestriction = try! NSRegularExpression(pattern: #"(?:停用|暂停|暫停|维修|維修|检修|檢修|故障|关闭|關閉|禁止|封闭|封閉|临时封闭|暂不开放|暂停开放|绕行|非.{0,3}出口|不得|勿用|施工|\b(?:NO|NOT|CLOSED|RESTRICTED|UNAVAILABLE|OUT OF (?:SERVICE|ORDER)|DO NOT USE|STAFF ONLY|DETOUR|UNDER CONSTRUCTION)\b)"#)

    static func stripNonRoomNumbers(_ text: String) -> String {
        var result = text
        for regex in [phoneOrLongID, clockTime, unitQuantity] {
            result = regex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..., in: result), withTemplate: " ")
        }
        return result
    }

    /// Remove university crest/header text from a line while preserving any printed room code or function label on the same line.
    static func stripBrandingHeader(_ text: String) -> String {
        let norm = normalize(text)
        guard !matches(brandingHeaderNotice, norm).isEmpty else { return text }
        let stripped = brandingHeaderNotice.stringByReplacingMatches(in: norm, range: NSRange(norm.startIndex..., in: norm), withTemplate: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-·•|:")))
        return stripped
    }

    static func isEquipmentLabel(_ text: String) -> Bool {
        let normalized = normalize(text)
        return !matches(equipmentNotice, normalized).isEmpty
    }

    static func isNoiseOrPosterLine(_ text: String) -> Bool {
        let normalized = normalize(text)
        if !matches(noiseOrPosterNotice, normalized).isEmpty || !matches(equipmentNotice, normalized).isEmpty {
            return true
        }
        if !matches(brandingHeaderNotice, normalized).isEmpty {
            // Standalone university branding/glass-stripe line with no room code, arrow, or facility word is noise;
            // if OCR merged a room code onto the same line (e.g. "SB323 Xi'an Jiaotong-Liverpool University"), keep it!
            let remainder = stripBrandingHeader(text)
            if remainder.count <= 2 { return true }
            let hasWayfindingToken = !plausibleWayfindingRoomCodes(in: [remainder]).isEmpty
                || SignArrow.allCases.contains(where: { remainder.contains($0.rawValue) })
                || Facility.allCases.contains(where: { namesFacility($0, in: remainder) })
            return !hasWayfindingToken
        }
        return false
    }

    static func distinctRoomCodes(in lines: [String]) -> Set<String> {
        let joined = stripNonRoomNumbers(lines.map { normalize($0) }.joined(separator: " "))
        return Set(matches(rooms, joined).map { (joined as NSString).substring(with: $0.range) })
    }

    /// Room-like tokens filtered against emergency hotline numbers (`119`), calendar years (`2024..2030`), and biology/poster abbreviations (`FIG1`, `B12`, `T7`).
    static func plausibleWayfindingRoomCodes(in lines: [String], keeping explicitTarget: String? = nil) -> Set<String> {
        let raw = distinctRoomCodes(in: lines)
        let keepNorm = explicitTarget.map { normalize($0).filter { !$0.isWhitespace } }
        return raw.filter { code in
            if let keepNorm, roomCodeMatchesFlexible(code, target: keepNorm) { return true }
            if nonWayfindingPosterTokens.contains(code) { return false }
            guard let p = roomParts(code) else { return false }
            if !isPlausibleBuildingPrefix(p.prefix) { return false }
            // Unprefixed 4-digit calendar years (1990..2035) on posters/certificates are not campus room numbers unless explicitly sought.
            if p.prefix.isEmpty && p.suffix.isEmpty && (1990...2035).contains(p.number) { return false }
            // Single-digit OCR noise like `X3C` (1-letter prefix + single digit) is never an unprompted campus room number.
            if p.number < 10 && p.prefix.count <= 1 { return false }
            // Single-digit/two-digit tokens like "1", "2", "3", "38" on numbered poster bullet lists are not standalone room numbers.
            if p.prefix.isEmpty && p.number < 100 { return false }
            return true
        }
    }

    /// True when the visible OCR frame is dominated by an academic research poster, faculty portrait/bio wall,
    /// office-hours notice board, campus culture/motto wall, or lab safety notice with zero genuine wayfinding
    /// sign/directory/target evidence — preventing VLM & BOARD hijacking!
    static func isPredominantlyPosterFrame(_ lines: [SignLine], for target: Destination) -> Bool {
        let confident = lines.filter { $0.confidence >= 0.30 && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !confident.isEmpty else { return false }
        let explicitTargetCode: String? = {
            if case .room(let c) = target { return c }
            return nil
        }()
        var posterLineCount = 0
        var staffBioLineCount = 0
        var tinyDenseLineCount = 0
        var longProseLineCount = 0
        var cleanWayfindingLines: [String] = []
        let academicPosterCue = #"\b(?:ABSTRACT|INTRODUCTION|METHODOLOGY|METHODS|CONCLUSION|CONCLUSIONS|SIGNIFICANCE|REFERENCES|FUTURE\s+PERSPECTIVES|MOLECULAR|SIMULATION|SIMULATIONS|PROTEIN|MOLECULE|INHIBITOR|INHIBITORS|DEGRADATION|GLYCOLYSIS|METASTASIS|SUPERVISOR|SCREENING|THERAPEUTIC|EXPERIMENT|EXPERIMENTS)\b"#
        for line in confident {
            let norm = normalize(line.text)
            if !matches(staffBioWallCue, norm).isEmpty {
                staffBioLineCount += 1
            }
            if !matches(noiseOrPosterNotice, norm).isEmpty || norm.range(of: academicPosterCue, options: .regularExpression) != nil {
                posterLineCount += 1
                continue
            }
            if !line.bounds.isEmpty && line.bounds.height <= 0.028 && norm.count >= 12 {
                tinyDenseLineCount += 1
            }
            if norm.count >= 26 && norm.split(separator: " ").count >= 4 {
                longProseLineCount += 1
            }
            if !isNoiseOrPosterLine(line.text) {
                let cleaned = stripBrandingHeader(line.text)
                if !cleaned.isEmpty { cleanWayfindingLines.append(cleaned) }
            }
        }
        guard posterLineCount >= 1 || staffBioLineCount >= 2 || tinyDenseLineCount >= 5 || longProseLineCount >= 4 else { return false }
        let joinedClean = normalize(cleanWayfindingLines.joined(separator: " "))
        // Never suppress if a real directory header, printed arrow, or facility sign is also in view!
        if joinedClean.range(of: #"[←→↑↓⬅➡⬆⬇]|\b(?:DIRECTORY|ORECTORY|FLOOR\s*PLAN|ELEVATOR|LIFT|TOILET|RESTROOM|WASHROOM|MALE|FEMALE|MEN|WOMEN|DISABLE|DISABLED|STAIR|STAIRS|EXIT)\b|洗手间|卫生间|男厕|女厕|电梯|楼梯|目录|导览|平面图"#, options: .regularExpression) != nil {
            return false
        }
        // A faculty/student portrait wall or office-hours notice board (`>= 2` bio/culture cues like `Dr.`, `Prof.`, `PhD`,
        // `Assistant Professor`, `Research Center`, `Notice Board`) prints office room numbers under portraits (e.g. `TC-A4008`, `SC321`).
        // Unless the user's explicit target room code itself appears, treat the whole wall as a non-wayfinding poster!
        if staffBioLineCount >= 2 {
            if let explicitTargetCode {
                let matchedTarget = plausibleWayfindingRoomCodes(in: cleanWayfindingLines, keeping: explicitTargetCode)
                    .contains { roomCodeMatchesFlexible($0, target: explicitTargetCode) }
                return !matchedTarget
            }
            return true
        }
        let cleanRooms = plausibleWayfindingRoomCodes(in: cleanWayfindingLines, keeping: explicitTargetCode)
        // When seeking a facility (no explicit room code), a poster/bulletin board beside ONE incidental classroom door
        // (`Improve your Scientific English with ALC!` + `SB221`) is still a poster frame, NOT a wayfinding signboard!
        if explicitTargetCode == nil && posterLineCount >= 2 && cleanRooms.count <= 1 {
            return true
        }
        if !cleanRooms.isEmpty {
            return false
        }
        return true
    }

    static func roomParts(_ id: String) -> (prefix: String, number: Int, suffix: String)? {
        let clean = normalize(id).filter { !$0.isWhitespace }
        guard let (p, n, s) = components(clean), let value = Int(n) else { return nil }
        return (p, value, s)
    }

    private static let nonBuildingPrefixes: Set<String> = [
        "ISO", "MAX", "MIN", "TEL", "FAX", "VOL", "RMB", "USD", "HKD", "LED", "USB",
        "MHZ", "GHZ", "KWH", "RPM", "NO", "ID", "VIP", "CEO", "PM", "AM", "CM", "MM", "KM", "KG"
    ]

    static func isPlausibleBuildingPrefix(_ prefix: String) -> Bool {
        let p = prefix.uppercased()
        if p.isEmpty { return true }
        guard (1...3).contains(p.count), p.unicodeScalars.allSatisfy({ (65...90).contains($0.value) }) else { return false }
        return !nonBuildingPrefixes.contains(p)
    }

    /// True when two room prefixes refer to the same campus building wing
    /// (exact match, single-letter wing shorthand like `"D"` for `"SD"`, or unprefixed room entry like `"308"` in building `"FB"`).
    static func compatibleRoomPrefix(_ lhs: String, _ rhs: String, allowUnprefixed: Bool = true) -> Bool {
        let a = lhs.uppercased(), b = rhs.uppercased()
        if a == b { return true }
        let cardinals: Set<Character> = ["S", "N", "E", "W"]
        if a.count == 1 && b.count == 2, let first = b.first, cardinals.contains(first), String(b.dropFirst()) == a {
            return true
        }
        if b.count == 1 && a.count == 2, let first = a.first, cardinals.contains(first), String(a.dropFirst()) == b {
            return true
        }
        if allowUnprefixed {
            if a.isEmpty && isPlausibleBuildingPrefix(b) { return true }
            if b.isEmpty && isPlausibleBuildingPrefix(a) { return true }
        }
        return false
    }

    /// True when a printed room code matches the user's target room code (exact, wing shorthand `SD254`↔`D254`, or building-prefixed `FB308`↔`308`).
    static func roomCodeMatchesFlexible(_ seen: String, target: String, allowUnprefixed: Bool = true) -> Bool {
        let a = normalize(seen).filter { !$0.isWhitespace }
        let b = normalize(target).filter { !$0.isWhitespace }
        if a == b { return true }
        guard let ca = components(a), let cb = components(b),
              let na = Int(ca.1), let nb = Int(cb.1),
              na == nb, ca.2 == cb.2 else { return false }
        if ca.0.isEmpty != cb.0.isEmpty {
            guard allowUnprefixed, na >= 100 || (ca.1.count == cb.1.count && ca.1.count >= 2) else { return false }
        }
        return compatibleRoomPrefix(ca.0, cb.0, allowUnprefixed: allowUnprefixed)
    }

    /// Infer the current building/wing prefix (e.g. `"FB"` from `"FB319"` or `"FB · LEVEL 3"`).
    static func inferBuildingPrefix(from lines: [SignLine]) -> String? {
        let confident = lines.filter { $0.confidence >= 0.48 && !isNoiseOrPosterLine($0.text) && !isEquipmentLabel($0.text) }
        for line in confident {
            for code in distinctRoomCodes(in: [line.text]) {
                if let p = roomParts(code), !p.prefix.isEmpty, (100...2999).contains(p.number), isPlausibleBuildingPrefix(p.prefix) {
                    return p.prefix
                }
            }
        }
        let joined = normalize(confident.map(\.text).joined(separator: " "))
        let hasFloorWord = joined.contains("LEVEL") || joined.contains("FLOOR") || canonicalFloor(joined) != nil
        if hasFloorWord {
            let knownWings: Set<String> = ["FB", "SD", "SB", "SA", "SC", "CB", "EB", "EE", "MA", "MB", "BS", "IR", "AS", "HS", "GM", "PB"]
            let tokens = joined.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            if let wing = tokens.first(where: { knownWings.contains($0) }) {
                return wing
            }
        }
        return nil
    }

    static func extractRoomRanges(in row: String, arrow: SignArrow?, for target: Destination, flexiblePrefix: Bool = false) -> [RoomRangeClue] {
        let clean = stripNonRoomNumbers(normalize(row))
        let ns = clean as NSString
        var out: [RoomRangeClue] = []
        for r in matches(ranges, clean) {
            let a = ns.substring(with: r.range(at: 1))
            let b = ns.substring(with: r.range(at: 2))
            guard let l = components(a), let u = components(b),
                  l.0 == u.0 || u.0.isEmpty, l.2 == u.2,
                  let start = Int(l.1), let end = Int(u.1), start < end else { continue }
            let fullB = u.0.isEmpty ? (l.0 + u.1 + u.2) : b
            let matched: Bool
            if case .room(let id) = target {
                if contains(id, left: a, right: b) {
                    matched = true
                } else if flexiblePrefix, let t = components(id),
                          compatibleRoomPrefix(l.0, t.0, allowUnprefixed: true), l.2 == t.2,
                          let num = Int(t.1), (start...end).contains(num),
                          (l.0.isEmpty == t.0.isEmpty || num >= 100 || l.1.count == t.1.count) {
                    matched = true
                } else {
                    matched = false
                }
            } else {
                matched = false
            }
            let clue = RoomRangeClue(first: a, last: fullB, arrow: arrow, containsTarget: matched)
            if !out.contains(clue) { out.append(clue) }
        }
        return out
    }

    private static func namesFacility(_ facility: Facility, in text: String) -> Bool {
        facility.aliases.contains { alias in
            if alias.unicodeScalars.allSatisfy(\.isASCII) {
                return text.range(of: boundaryStart + alias + boundaryEnd, options: .regularExpression) != nil
            }
            return text.contains(alias)
        }
    }

    static func normalize(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.uppercased()
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: #"\b(CLASSROOM|ROOM|RM\.?)(?=[0-9])"#, with: "$1 ", options: .regularExpression)
    }

    /// Recover common real-world Apple Vision single-character OCR homoglyphs on campus signs (`5B230`->`SB230`,
    /// `5D102`->`SD102`, `5A238`->`SA238`, standalone `Mate`->`Male`, `Femate`->`Female`).
    static func repairOfflineOCRText(_ raw: String, for target: Destination, inferredPrefix: String? = nil) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return raw }
        if !matches(brandingHeaderNotice, normalize(s)).isEmpty {
            let stripped = stripBrandingHeader(s)
            if !stripped.isEmpty { s = stripped }
        }
        let upper = s.uppercased()
        if ["MATE", "MAFE", "MALF"].contains(upper) { return "Male" }
        if ["FEMATE", "FEMAIE", "FEMALF"].contains(upper) { return "Female" }
        if ["DISOBLE", "DISABIE", "DISABLF", "DISABL", "DISABIED"].contains(upper) { return "Disable" }
        s = s.replacingOccurrences(of: #"(?<![A-Za-z0-9])5([ABCDGabcdg][0-9]{2,4})(?![A-Za-z0-9])"#, with: "S$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?<![A-Za-z0-9])(?:58|S8)([0-9]{3})(?![A-Za-z0-9])"#, with: "SB$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?<![A-Za-z0-9])([FECfec])8([0-9]{3})(?![A-Za-z0-9])"#, with: "$1B$2", options: .regularExpression)
        let prefixHint: String = {
            if case .room(let code) = target, let p = roomParts(code)?.prefix, !p.isEmpty { return p.uppercased() }
            return (inferredPrefix ?? "").uppercased()
        }()
        if prefixHint == "SD" || prefixHint == "D" {
            s = s.replacingOccurrences(of: #"(?<![A-Za-z0-9])(?:50|S0)([0-9]{3})(?![A-Za-z0-9])"#, with: "SD$1", options: .regularExpression)
        }
        if prefixHint == "B" || prefixHint == "SB" || upper.range(of: #"^8[1-5][0-9]{2}$"#, options: .regularExpression) != nil {
            s = s.replacingOccurrences(of: #"(?<![A-Za-z0-9])8([1-5][0-9]{2})(?![A-Za-z0-9])"#, with: "B$1", options: .regularExpression)
        }
        return s
    }
    private static func matches(_ regex: NSRegularExpression, _ text: String) -> [NSTextCheckingResult] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }
    static func layout(_ input: [String]) -> LayoutFeatures {
        let text = stripNonRoomNumbers(input.joined(separator: " "))
        let numberSet = Set(matches(rooms, text).map { (text as NSString).substring(with: $0.range) })
        return LayoutFeatures(numbers: numberSet.count, lines: input.count, separators: text.filter { "/|、•".contains($0) }.count, directoryWords: directoryWords.filter(text.contains).count)
    }
    private static func components(_ id: String) -> (String, String, String)? {
        guard let match = matches(parts, id).first else { return nil }
        let ns = id as NSString
        return (ns.substring(with: match.range(at: 1)), ns.substring(with: match.range(at: 2)), ns.substring(with: match.range(at: 3)))
    }
    private static func contains(_ id: String, left: String, right: String) -> Bool {
        guard let t = components(id), let l = components(left), let r = components(right), l.0 == t.0, (r.0.isEmpty || r.0 == l.0), l.2 == t.2, r.2 == t.2,
              let start = Int(l.1), let end = Int(r.1), let number = Int(t.1), start <= end else { return false }
        if [t.1,l.1,r.1].contains(where: { $0.count > 1 && $0.hasPrefix("0") }), !(l.1.count == r.1.count && l.1.count == t.1.count) { return false }
        return (start...end).contains(number)
    }
    static func analyze(_ observations: [SignLine], for target: Destination, suggestsDirectory: ((LayoutFeatures) -> Bool)? = nil) -> SignReading {
        let sorted = observations.filter { $0.confidence >= 0.50 && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let lines = sorted.map { normalize($0.text).trimmingCharacters(in: .whitespacesAndNewlines) }
        let strong = zip(sorted, lines).filter { $0.0.confidence >= 0.65 }.map(\.1)
        let content = lines.joined(separator: " "), strongContent = strong.joined(separator: " ")
        let features = layout(lines)
        switch target {
        case .named(let name):
            let reference = normalize(name).filter { !$0.isWhitespace }
            guard strong.contains(where: { $0.filter { !$0.isWhitespace } == reference }) else { return .unclear }
            return SignReading(kind: features.directoryWords > 0 ? .directory : .mention, evidence: name)
        case .facility(let facility):
            guard namesFacility(facility, in: strongContent) else { return .unclear }
            if !matches(facilityRestriction, content).isEmpty {
                return SignReading(kind: .restricted, evidence: facility.rawValue)
            }
            let multipleFacilities = Facility.allCases.contains { other in
                guard other != facility else { return false }
                if facility.isRestroom && other.isRestroom {
                    // Only treat men's + women's together on one panel as a shared/directory sign,
                    // never double-counting "男洗手间" against generic "洗手间".
                    let oppositeGenders = (facility == .mensRestroom && other == .womensRestroom)
                        || (facility == .womensRestroom && other == .mensRestroom)
                    return oppositeGenders && namesFacility(other, in: content)
                }
                return namesFacility(other, in: content)
            }
            let listed = features.directoryWords > 0 || features.separators > 0 || multipleFacilities
            return SignReading(kind: listed ? .directory : .facility, evidence: facility.rawValue)
        case .room(let id):
            // Identify whole ranges before considering individual endpoints. Joining OCR lines also
            // preserves a range when Vision separates its digits from the separator.
            let cleanContent = stripNonRoomNumbers(content)
            let cleanStrong = stripNonRoomNumbers(strongContent)
            let rangeMatches = matches(ranges, cleanContent)
            let confidentRanges = matches(ranges, cleanStrong).map { (cleanStrong as NSString).substring(with: $0.range) }
            for r in rangeMatches {
                let ns = cleanContent as NSString
                let a = ns.substring(with: r.range(at: 1)), b = ns.substring(with: r.range(at: 2))
                if contains(id, left: a, right: b), confidentRanges.contains(ns.substring(with: r.range)) {
                    return SignReading(kind: .range, evidence: "\(a)–\(b)")
                }
            }
            let remainder = NSMutableString(string: cleanContent)
            for r in rangeMatches.reversed() { remainder.replaceCharacters(in: r.range, with: " ") }
            let tokens = matches(rooms, remainder as String).map { remainder.substring(with: $0.range) }
            let strongTokens = Set(matches(rooms, cleanStrong).map { (cleanStrong as NSString).substring(with: $0.range) })
            if tokens.contains(id), strongTokens.contains(id) {
                if features.directoryWords > 0 || features.separators > 0 || features.numbers > 1 || suggestsDirectory?(features) == true {
                    return SignReading(kind: .directory, evidence: id)
                }
                let isSplitRange = lines.contains { !matches(rangeGlue, $0).isEmpty }
                let standalone = strong.contains { line in
                    matches(door, line).contains { (line as NSString).substring(with: $0.range(at: 1)) == id }
                }
                let contextIsDoor = lines.allSatisfy { strongLine in
                    strongLine == "ROOM" || strongLine == "CLASSROOM" || strongLine == "教室" || !matches(door, strongLine).isEmpty
                }
                return SignReading(kind: standalone && contextIsDoor && !isSplitRange ? .target : .mention, evidence: id)
            }
            if !isEquipmentLabel(content),
               let neighbor = strong.first(where: { !matches(door, stripNonRoomNumbers($0)).isEmpty }),
               let m = matches(door, stripNonRoomNumbers(neighbor)).first {
                let cleaned = stripNonRoomNumbers(neighbor)
                let code = (cleaned as NSString).substring(with: m.range(at: 1))
                if !rangeMatches.isEmpty || code == id { return .unclear }
                return SignReading(kind: .neighbor, evidence: code)
            }
            return .unclear
        }
    }

    /// Infer canonical floor (`"GF"`, `"1F"`, `"2F"`, `"3F"`, `"B1"`) from a room code like `SD305` -> `"3F"`,
    /// `SB230` -> `"2F"`, `SD102` -> `"1F"`, `BSG33` -> `"GF"`, `402` -> `"4F"`.
    static func inferredFloor(forRoom code: String) -> String? {
        guard let parts = roomParts(code) else { return nil }
        let prefix = parts.prefix.uppercased()
        if prefix.hasSuffix("GF") || prefix.hasSuffix("G") || prefix == "G" {
            return "GF"
        }
        if prefix.hasPrefix("LG") || prefix == "B" || prefix == "B1" {
            return "B1"
        }
        if (100...999).contains(parts.number) {
            return "\(parts.number / 100)F"
        }
        if (1000...2999).contains(parts.number) {
            return "\(parts.number / 100)F"
        }
        return nil
    }

    /// Extract building/block prefix (e.g. `SD305` -> `"SD"`, `SB230` -> `"SB"`, `BSG33` -> `"BS"`).
    static func buildingBlock(forRoom code: String) -> String? {
        guard let parts = roomParts(code), !parts.prefix.isEmpty else { return nil }
        let p = parts.prefix.uppercased()
        if p.count >= 3 && p.hasSuffix("G") {
            return String(p.dropLast())
        }
        return p
    }

    /// Extract single wing/block letter for signs like `Block B` / `Block D` (`SD305` -> `"D"`, `SB230` -> `"B"`).
    static func blockLetter(forRoom code: String) -> String? {
        guard let block = buildingBlock(forRoom: code) else { return nil }
        if block.count == 2 && (block.hasPrefix("S") || block.hasPrefix("N") || block.hasPrefix("E") || block.hasPrefix("W")) {
            return String(block.suffix(1))
        }
        if block.count == 1 && block != "G" { return block }
        return nil
    }

    private static let floorBasementRegex = try! NSRegularExpression(pattern: #"(?:^|\b)(?:B|BASEMENT\s*)([1-9])(?:F)?(?:\b|$)"#)
    private static let floorPrefixRegex = try! NSRegularExpression(pattern: #"(?:^|\b)(?:LEVEL|FLOOR|L|F)\s*([1-9][0-9]?)(?:\b|$)"#)
    private static let floorSuffixRegex = try! NSRegularExpression(pattern: #"(?:^|\b)([1-9][0-9]?)\s*(?:F|FL|楼|樓|层|層)(?:\b|$)"#)

    /// Normalize floor labels (`"LEVEL 3"`, `"3楼"`, `"F3"`, `"3F"`, `"LEVEL G"`, `"GF"`, `"B1"`, `"LG"`) into `"GF"`, `"1F"`, `"2F"`, `"3F"`, `"B1"`, etc.
    static func canonicalFloor(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !s.isEmpty else { return nil }
        if s == "GF" || s == "G" || s == "G/F" || s.contains("GROUND") || s == "LEVEL G" || s == "FLOOR G" {
            return "GF"
        }
        if s == "LG" || s == "LG/F" { return "B1" }
        if let m = matches(floorBasementRegex, s).first {
            return "B" + (s as NSString).substring(with: m.range(at: 1))
        }
        if let m = matches(floorPrefixRegex, s).first {
            return (s as NSString).substring(with: m.range(at: 1)) + "F"
        }
        if let m = matches(floorSuffixRegex, s).first {
            return (s as NSString).substring(with: m.range(at: 1)) + "F"
        }
        let zhFloors: [(String, String)] = [
            ("一楼", "1F"), ("一层", "1F"), ("二楼", "2F"), ("二层", "2F"), ("三楼", "3F"), ("三层", "3F"),
            ("四楼", "4F"), ("四层", "4F"), ("五楼", "5F"), ("五层", "5F"), ("六楼", "6F"), ("六层", "6F"),
            ("负一", "B1"), ("地下一", "B1"), ("负二", "B2"), ("地下二", "B2")
        ]
        for (pat, norm) in zhFloors where s.contains(pat) { return norm }
        return nil
    }

    /// Numeric ordering for comparing floors (`B2=-2`, `B1=-1`, `GF=0`, `1F=1`, `2F=2`, `3F=3`, ...).
    static func floorRank(_ floor: String) -> Int? {
        let f = canonicalFloor(floor) ?? floor.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if f == "GF" || f == "G" { return 0 }
        if f.hasPrefix("B"), let n = Int(f.dropFirst()), n >= 1 { return -n }
        if f.hasSuffix("F"), let n = Int(f.dropLast()), n >= 1 { return n }
        return nil
    }

    /// True when two floors definitely require taking an elevator or stairs.
    /// Treats `GF` and `1F` conservatively as compatible unless explicitly separated by a directory.
    static func floorsDefinitelyDifferent(_ a: String, _ b: String) -> Bool {
        let ca = canonicalFloor(a) ?? a.uppercased()
        let cb = canonicalFloor(b) ?? b.uppercased()
        if ca == cb { return false }
        if (ca == "GF" && cb == "1F") || (ca == "1F" && cb == "GF") { return false }
        guard let ra = floorRank(ca), let rb = floorRank(cb) else { return false }
        return ra != rb
    }

    static func floorDisplayZh(_ floor: String) -> String {
        let f = canonicalFloor(floor) ?? floor.uppercased()
        if f == "GF" || f == "G" { return "一楼（G层）" }
        if f.hasPrefix("B"), let n = Int(f.dropFirst()) { return "地下\(n)层" }
        if f.hasSuffix("F"), let n = Int(f.dropLast()) { return "\(n)楼" }
        return f
    }
}
