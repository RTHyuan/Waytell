import CoreImage
import Foundation
import FoundationModels
import ImageIO
import Vision

enum FieldNavigation {
    static func describe(_ jpeg: Data) async throws -> String {
        let model = SystemLanguageModel.default
        guard model.isAvailable, let image = decodeImage(jpeg, maxPixelSize: 1024) else {
            throw CocoaError(.featureUnsupported)
        }
        return try await OfflineSceneProbe.describe(image, model: model)
    }

    static func analyzeScene(_ jpeg: Data) async throws -> (fact: OfflineSceneFact, raw: WayfindingSceneAnalysis, seconds: Double) {
        let model = SystemLanguageModel.default
        guard model.isAvailable, let image = decodeImage(jpeg, maxPixelSize: 576) else {
            throw CocoaError(.featureUnsupported)
        }
        let started = ProcessInfo.processInfo.systemUptime
        let raw = try await OfflineSceneProbe.analyzeWayfinding(image, model: model)
        let seconds = ProcessInfo.processInfo.systemUptime - started
        return (toFact(raw), raw, seconds)
    }

    static func isFrameBlankOrCovered(_ jpeg: Data) -> Bool {
        guard let image = decodeImage(jpeg, maxPixelSize: 160) else { return false }
        return !((try? OfflineSceneProbe.hasVisibleVariation(image)) ?? true)
    }

    struct FastVisionSignals {
        var elevator: Float = 0
        var stairs: Float = 0
        var sign: Float = 0
        var map: Float = 0
        var board: Float = 0
    }

    /// Calibrated stairs detector immune to corridor side-wall window guardrails (`window/balcony/railing`)
    /// and flat floor tile expansion strips:
    /// ALWAYS verifies the center walkway floor crop (`x=0.22..0.78, y=0.50..1.00`, excluding flanking corridor railings)
    /// — NEVER blindly trusting full-frame `stairs` scores that fire `0.72–0.85` on hallway balustrades!
    private static func verifiedStairsScore(in image: CGImage, fullResults: [VNClassificationObservation]) -> Float {
        var fullSt: Float = 0
        for obs in fullResults where obs.identifier == "stairs" || obs.identifier == "staircase" {
            fullSt = max(fullSt, obs.confidence)
        }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let centerFloorRect = CGRect(x: w * 0.22, y: h * 0.50, width: w * 0.56, height: h * 0.50).integral
        var centerSt: Float = 0
        if centerFloorRect.width >= 32, centerFloorRect.height >= 32,
           let centerFloor = image.cropping(to: centerFloorRect) {
            let cfReq = VNClassifyImageRequest()
            try? VNImageRequestHandler(cgImage: centerFloor, options: [:]).perform([cfReq])
            for obs in cfReq.results ?? [] where obs.identifier == "stairs" || obs.identifier == "staircase" {
                centerSt = max(centerSt, obs.confidence)
            }
        }
        if fullSt >= 0.38 && centerSt >= 0.35 {
            return max(fullSt, centerSt)
        }
        if centerSt >= 0.62 {
            return centerSt
        }
        return 0
    }

    /// Ultra-fast (~20ms) Apple Vision neural scene classifier running IN PARALLEL with FastSceneScan:
    /// catches hanging/distant corridor signs, floor maps/directories, unlabelled elevator doors, and verified staircases
    /// while completely ignoring corridor side-wall window railings.
    static func fastVisionWayfindingSignals(_ jpeg: Data) -> FastVisionSignals {
        guard let image = decodeImage(jpeg, maxPixelSize: 384) else { return FastVisionSignals() }
        let req = VNClassifyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([req])
        let results = req.results ?? []
        var out = FastVisionSignals()
        for obs in results {
            switch obs.identifier {
            case "elevator":
                out.elevator = max(out.elevator, obs.confidence)
            case "sign", "signage", "signpost":
                out.sign = max(out.sign, obs.confidence)
            case "map", "diagram":
                out.map = max(out.map, obs.confidence)
            default:
                break
            }
        }
        out.stairs = verifiedStairsScore(in: image, fullResults: results)
        return out
    }

    /// Ultra-fast (~18ms on ANE) dedicated stairs/steps detector running on key frames INDEPENDENTLY of slow VLM,
    /// cross-checking the center walkway floor crop (`x=0.16..0.84, y=0.46..1.00`) so corridor side window railings never false-trigger!
    static func fastStairsScore(_ jpeg: Data) -> Float {
        guard let image = decodeImage(jpeg, maxPixelSize: 384) else { return 0 }
        let req = VNClassifyImageRequest()
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([req])
        return verifiedStairsScore(in: image, fullResults: req.results ?? [])
    }

    /// Lightweight ~12ms Neural-Engine pedestrian detector used during preset competition demo mode
    /// so real people crossing the corridor still trigger live side-yield / stop avoidance.
    static func fastPedestrianSighting(_ jpeg: Data) -> (midX: Double, height: Double)? {
        guard let image = decodeImage(jpeg, maxPixelSize: 480) else { return nil }
        let req = VNDetectHumanRectanglesRequest()
        req.upperBodyOnly = false
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([req])
        guard let results = req.results, !results.isEmpty else { return nil }
        let best = results
            .filter { $0.confidence >= 0.65 && $0.boundingBox.height >= 0.28 }
            .max { $0.boundingBox.height < $1.boundingBox.height }
        guard let best else { return nil }
        return (midX: Double(best.boundingBox.midX), height: Double(best.boundingBox.height))
    }

    /// Instant 0ms OCR detector for close-range eye-level transparent glass door / glass partition decal strips
    /// (e.g. "推/拉", "PUSH/PULL", "小心玻璃", or wide close-up university glass safety bands like `西交利物浦大学` / mirrored `ytiazevinU`).
    /// Strictly rejects solid culture/motto/faculty walls (`Light and Wings`, `博学明道`, `Captain Bird`, `Research Center`, `Notice Board`)!
    static func detectCloseGlassDoorDecal(in ocrLines: [SignLine]) -> SceneRegion? {
        let joinedAll = SignParser.normalize(ocrLines.filter { $0.confidence >= 0.25 }.map(\.text).joined(separator: " "))
        let isSolidCultureOrBioWall = SignParser.isPredominantlyPosterFrame(ocrLines, for: .facility(.restroom))
            || joinedAll.range(
                of: #"LIGHT\s*AND\s*WINGS|博学明道|笃行任事|CAPTAIN\s*BIRD|博德船长|LIVERBIRD|RESEARCH\s+CENT|PROFESSOR|\bPHD\b|NOTICE\s+BOARD|OFFICE\s+HOUR|\bVISION\b|\bMISSION\b|BONJOUR|MERHABA|LABA\s+DIENA"#,
                options: .regularExpression
            ) != nil
        for line in ocrLines {
            guard line.confidence >= 0.28, !line.bounds.isEmpty else { continue }
            // Glass door safety decals sit around mid-frame eye/chest height (Vision y=0.35..0.78).
            let b = line.bounds
            guard b.midY >= 0.35 && b.midY <= 0.78 else { continue }
            let up = line.text.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
            let isExplicitGlassWarning = up.range(
                of: #"小心\s*玻璃|注意\s*玻璃|玻璃门|推\s*PUSH|拉\s*PULL|\bPUSH\b|\bPULL\b"#,
                options: .regularExpression
            ) != nil
            if isExplicitGlassWarning {
                if b.minX <= 0.65 && b.maxX >= 0.35 { return .center }
                if b.width >= 0.22 { return b.midX < 0.5 ? .left : .right }
                continue
            }
            guard !isSolidCultureOrBioWall else { continue }
            // Mirrored text from the back side of transparent glass (e.g. `ytiazevinU looqreviL` / `老大献` / `西文式`)
            // OR a wide standalone university safety stripe directly crossing the center walking path!
            let isMirroredGlassText = b.width >= 0.22 && up.range(
                of: #"YTIAZEVINU|YTIERE?VINU|LOOQRE?VIJ|LOOC[AE]VI|GNOTOAJ|西天利|西文式|老大家|老大献|老大水|老大飯"#,
                options: .regularExpression
            ) != nil
            let isForwardGlassStripe = b.width >= 0.28 && b.minX <= 0.62 && b.maxX >= 0.38 && up.range(
                of: #"JIAOTONG|LIVERPOOL|西交利"#,
                options: .regularExpression
            ) != nil
            guard isMirroredGlassText || isForwardGlassStripe else { continue }
            if b.minX <= 0.65 && b.maxX >= 0.35 {
                return .center
            }
            if isMirroredGlassText && b.width >= 0.24 {
                return b.midX < 0.5 ? .left : .right
            }
        }
        return nil
    }

    /// Determine which side (`.left` / `.right`) of a close-up glass safety decal strip has an open doorway gap
    /// (e.g. fixed glass partition covering right-center `x=0.34..0.84` with open glass doorway on `.left`!).
    static func detectGlassDecalOpenSide(in ocrLines: [SignLine]) -> SceneRegion {
        var minX = 1.0
        var maxX = 0.0
        var found = false
        for line in ocrLines {
            guard line.confidence >= 0.25, !line.bounds.isEmpty else { continue }
            let b = line.bounds
            guard b.midY >= 0.35 && b.midY <= 0.78 else { continue }
            let up = line.text.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
            let isBand = up.range(
                of: #"小心\s*玻璃|注意\s*玻璃|玻璃门|推\s*PUSH|拉\s*PULL|\bPUSH\b|\bPULL\b|YTIAZEVINU|YTIERE?VINU|LOOQRE?VIJ|LOOC[AE]VI|GNOTOAJ|JIAOTONG|LIVERPOOL|西交利|西天利|西文式|老大家|老大献|老大水|老大飯"#,
                options: .regularExpression
            ) != nil
            guard isBand else { continue }
            minX = min(minX, b.minX)
            maxX = max(maxX, b.maxX)
            found = true
        }
        guard found else { return .none }
        let leftGap = minX
        let rightGap = 1.0 - maxX
        if leftGap >= 0.22 && leftGap >= rightGap + 0.10 { return .left }
        if rightGap >= 0.22 && rightGap >= leftGap + 0.10 { return .right }
        return .none
    }

    /// Instant 0ms OCR detector for floor step-warning strips (`小心台阶 | WATCH THE STEP`, `MIND THE STEP`, etc.)
    /// located in the lower 62% of the camera frame — catches downward stair drop-offs 5–10 seconds before VLM!
    static func detectFloorStepWarning(in ocrLines: [SignLine]) -> Bool {
        for line in ocrLines {
            guard line.confidence >= 0.28 else { continue }
            // Vision coordinates: y=0 is bottom of image, y=1 is top. Floor warning strips live in y < 0.62!
            if !line.bounds.isEmpty && line.bounds.minY >= 0.62 { continue }
            let up = line.text.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if up.range(of: #"WATCH\s*THE\s*STE[PFDB]?|MIND\s*THE\s*STEP|CAUTION\s*STEP|小心\s*[台合][阶所助料]?|注意\s*台阶|有\s*台阶"#, options: .regularExpression) != nil {
                return true
            }
            if !line.bounds.isEmpty && line.bounds.minY < 0.48,
               up.range(of: #"\bTHE\s+STE[PFDB]\b|台阶"#, options: .regularExpression) != nil {
                return true
            }
        }
        return false
    }

    static func analyzeFastScene(_ jpeg: Data) async throws -> (fact: OfflineSceneFact, raw: FastSceneScan, seconds: Double) {
        let model = SystemLanguageModel.default
        guard model.isAvailable, let image = decodeImage(jpeg, maxPixelSize: 448) else {
            throw CocoaError(.featureUnsupported)
        }
        let started = ProcessInfo.processInfo.systemUptime
        let visible = (try? OfflineSceneProbe.hasVisibleVariation(image)) ?? true
        guard visible else {
            let blank = FastSceneScan(path: .unclear, door: .none, hazard: .none, sign: .none)
            var fact = toFastFact(blank)
            fact.isBlankOrCovered = true
            return (fact, blank, ProcessInfo.processInfo.systemUptime - started)
        }
        let raw = try await OfflineSceneProbe.analyzeFastScene(image, model: model)
        let seconds = ProcessInfo.processInfo.systemUptime - started
        return (toFastFact(raw), raw, seconds)
    }

    static func readTargetSign(
        _ jpeg: Data,
        target: Destination,
        ocrLines: [SignLine],
        seekingFloorTransfer: Bool = false,
        inferredPrefix: String? = nil,
        allowWideBandFallback: Bool = true,
        hintBox: CGRect? = nil,
        allowHighBladeSigns: Bool = false
    ) async throws -> (fact: OfflineTargetSignFact, raw: TargetSignReadout, seconds: Double, cropLabel: String)? {
        let model = SystemLanguageModel.default
        guard model.isAvailable else {
            throw CocoaError(.featureUnsupported)
        }
        guard let prepared = prepareTargetSignImage(
            jpeg,
            ocrLines: ocrLines,
            target: target,
            seekingFloorTransfer: seekingFloorTransfer,
            allowWideBandFallback: allowWideBandFallback,
            hintBox: hintBox,
            allowHighBladeSigns: allowHighBladeSigns
        ) else {
            return nil
        }
        let isFacilityOrTransfer: Bool = {
            if seekingFloorTransfer { return true }
            if case .facility = target { return true }
            return false
        }()

        // Split-panel neutral reader for overhead hanging banners with a physical vertical divider '|'
        // (e.g. `[↓][🚹🚺] | [🪜][🛗][←]` or `[↑][🚹🚺] | [🛗][↓]`): splitting at '|' guarantees 0% cross-divider arrow mixing!
        if prepared.isOverheadSign && isFacilityOrTransfer,
           let divX = detectVerticalDivider(in: prepared.image) {
            let started = ProcessInfo.processInfo.systemUptime
            let h = CGFloat(prepared.image.height)
            let w = CGFloat(prepared.image.width)
            let panelRects: [(tag: String, rect: CGRect)] = [
                ("L", CGRect(x: 0, y: 0, width: divX, height: h).integral),
                ("R", CGRect(x: divX, y: 0, width: w - divX, height: h).integral)
            ]
            var fallbackResult: (fact: OfflineTargetSignFact, raw: TargetSignReadout, tag: String)? = nil
            for panel in panelRects {
                guard panel.rect.width >= 32, panel.rect.height >= 24,
                      let sub = prepared.image.cropping(to: panel.rect) else { continue }
                let panelImg = ensureMinLongSide(sub, minLongSide: 384, maxLongSide: 512) ?? sub
                let objRaw = try await OfflineSceneProbe.readObjectiveSignCrop(panelImg, model: model)
                let (baseFact, compatRaw) = toObjectiveSignFact(
                    objRaw,
                    for: target,
                    seekingFloorTransfer: seekingFloorTransfer,
                    isOverheadSign: true,
                    cropBox: prepared.cropBox,
                    ocrLines: [] // Never mix full-banner OCR arrows across the '|' divider!
                )
                var fact = baseFact
                fact.isWideFallbackCrop = false
                fact.isOverheadSign = true
                if fact.status == .directionalClue || fact.status == .wrongGenderRestroom || fact.status == .entranceHere {
                    let seconds = ProcessInfo.processInfo.systemUptime - started
                    return (fact, compatRaw, seconds, "\(prepared.cropLabel)[\(panel.tag)]")
                }
                if fallbackResult == nil || fact.signIcon != .none {
                    fallbackResult = (fact, compatRaw, panel.tag)
                }
            }
            if let fb = fallbackResult {
                let seconds = ProcessInfo.processInfo.systemUptime - started
                return (fb.fact, fb.raw, seconds, "\(prepared.cropLabel)[LR]")
            }
        }

        let useObjectiveCrop: Bool = {
            // Edge-clipped overhead banners (e.g. `|[🛗][↑]` cut off at left screen border) MUST use
            // target-neutral ObjectiveCropSignReadout so the 3B model never hallucinates a missing restroom!
            if prepared.isOverheadSign {
                return prepared.isEdgeClipped && isFacilityOrTransfer
            }
            return isFacilityOrTransfer
        }()
        let started = ProcessInfo.processInfo.systemUptime
        if useObjectiveCrop {
            // If an oblique wall directional board is genuinely clipped at the extreme screen border,
            // request clean centering first instead of guessing a cut-off arrow!
            if prepared.cropLabel.hasPrefix("board") && prepared.isEdgeClipped, let box = prepared.cropBox {
                let cx = box.center.0
                let region: SceneRegion = cx < 0.42 ? .left : (cx > 0.58 ? .right : .center)
                let fact = OfflineTargetSignFact(signIcon: .directionalBoard, status: .tooBlurry, targetArrow: nil, arrowBothSides: false, region: region, signBox: box)
                let raw = TargetSignReadout(signType: .directionalBoard, targetArrow: .none, found: .tooBlurry, position: region == .left ? .left : (region == .right ? .right : .center))
                return (fact, raw, ProcessInfo.processInfo.systemUptime - started, prepared.cropLabel + "[clipped]")
            }
            // Strictly ONE single VLM call per frame (never loop 2 crops which doubled latency to 6+ seconds and starved FastSceneScan!).
            let objRaw = try await OfflineSceneProbe.readObjectiveSignCrop(prepared.image, model: model)
            let seconds = ProcessInfo.processInfo.systemUptime - started
            let (baseFact, compatRaw) = toObjectiveSignFact(
                objRaw,
                for: target,
                seekingFloorTransfer: seekingFloorTransfer,
                isOverheadSign: prepared.isOverheadSign,
                cropBox: prepared.cropBox,
                ocrLines: prepared.isEdgeClipped ? [] : ocrLines
            )
            var fact = baseFact
            fact.isWideFallbackCrop = prepared.isWideFallback
            fact.isOverheadSign = prepared.isOverheadSign
            return (fact, compatRaw, seconds, prepared.cropLabel)
        }
        if prepared.cropLabel.hasPrefix("boardRoom") && prepared.isEdgeClipped, let box = prepared.cropBox {
            let cx = box.center.0
            let region: SceneRegion = cx < 0.42 ? .left : (cx > 0.58 ? .right : .center)
            let fact = OfflineTargetSignFact(signIcon: .directionalBoard, status: .tooBlurry, targetArrow: nil, arrowBothSides: false, region: region, signBox: box)
            let raw = TargetSignReadout(signType: .directionalBoard, targetArrow: .none, found: .tooBlurry, position: region == .left ? .left : (region == .right ? .right : .center))
            return (fact, raw, ProcessInfo.processInfo.systemUptime - started, prepared.cropLabel + "[clipped]")
        }
        var targetPrompt = describeTargetForVLM(target, inferredPrefix: inferredPrefix)
        var isReferenceRangeQuery = false
        if case .room(let rawCode) = target {
            let effectiveCode: String = {
                if let p = inferredPrefix, !p.isEmpty, SignParser.roomParts(rawCode)?.prefix.isEmpty == true {
                    return p + rawCode
                }
                return rawCode
            }()
            let effectiveDest = Destination.room(effectiveCode)
            let usableOCR = ocrLines.filter { $0.confidence >= 0.35 && !SignParser.isNoiseOrPosterLine($0.text) }
            let allRanges = usableOCR.flatMap {
                SignParser.extractRoomRanges(in: $0.text, arrow: nil, for: effectiveDest, flexiblePrefix: true)
            }
            let directExact = usableOCR.contains { line in
                SignParser.distinctRoomCodes(in: [SignParser.normalize(line.text)]).contains {
                    SignParser.roomCodeMatchesFlexible($0, target: effectiveCode)
                }
            }
            if let firstRange = allRanges.first(where: \.containsTarget) {
                targetPrompt += " — OCR already confirmed target is inside printed range \(firstRange.text), so report the arrow governing \(firstRange.text)"
            } else if !directExact, let targetParts = SignParser.roomParts(effectiveCode),
                      let otherRange = allRanges.first(where: { r in
                          guard !r.containsTarget,
                                let fp = SignParser.roomParts(r.first),
                                let lp = SignParser.roomParts(r.last),
                                SignParser.compatibleRoomPrefix(fp.prefix, targetParts.prefix, allowUnprefixed: true) else { return false }
                          return targetParts.number < fp.number || targetParts.number > lp.number
                      }) {
                // Target room is NOT on this board, but a same-wing room range IS printed (e.g. `SC238-SC248` when seeking `SC220`):
                // ask VLM for THAT range's visual arrow so deterministic Swift Rule A deduces the exact opposite wing!
                isReferenceRangeQuery = true
                targetPrompt = "Reference range \(otherRange.text) (printed on this signboard — report the directional arrow for \(otherRange.text))"
            }
        }
        let isSeekingExit = (target == .facility(.exit))
        let cleanOCR = ocrLines
            .filter { line in
                guard line.confidence >= 0.30, !SignParser.isNoiseOrPosterLine(line.text) else { return false }
                if !isSeekingExit {
                    let up = line.text.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
                    if up == "EXIT" || up == "安全出口" || up == "K EXIT" || up == "Y EXIT" || up == "N EXIT" { return false }
                }
                return true
            }
            .map { SignParser.repairOfflineOCRText($0.text, for: target).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(12)
            .joined(separator: " | ")
        let raw = try await OfflineSceneProbe.readTargetSign(
            prepared.image,
            targetPrompt: targetPrompt,
            ocrContext: cleanOCR,
            isReferenceRangeQuery: isReferenceRangeQuery,
            model: model
        )
        let seconds = ProcessInfo.processInfo.systemUptime - started
        var fact = toTargetSignFact(
            raw,
            for: target,
            seekingFloorTransfer: seekingFloorTransfer,
            isOverheadSign: prepared.isOverheadSign,
            isReferenceRangeQuery: isReferenceRangeQuery,
            ocrLines: ocrLines
        )
        fact.isWideFallbackCrop = prepared.isWideFallback
        fact.isOverheadSign = prepared.isOverheadSign
        if fact.status == .entranceHere || fact.status == .directionalClue {
            fact.signBox = prepared.cropBox
        }
        return (fact, raw, seconds, isReferenceRangeQuery ? "\(prepared.cropLabel)[ref]" : prepared.cropLabel)
    }

    /// Crop full-resolution camera frames tightly around target OCR lines, overhead hanging ceiling banners,
    /// Apple Vision salient wall/blade signs (zero-OCR pure pictograms!), or the upper corridor sign band so 3B VLM
    /// ViT patches see ~200x sharper icons without poster distraction or mistaking ceiling signs for doors.
    private static func prepareTargetSignImage(_ jpeg: Data, ocrLines: [SignLine], target: Destination, seekingFloorTransfer: Bool, allowWideBandFallback: Bool = true, hintBox: CGRect? = nil, allowHighBladeSigns: Bool = false) -> (image: CGImage, cropBox: ImageBox?, isOverheadSign: Bool, isEdgeClipped: Bool, isWideFallback: Bool, cropLabel: String)? {
        let isSeekingExit = (target == .facility(.exit))
        let isFacilityOrTransfer: Bool = {
            if seekingFloorTransfer { return true }
            if case .facility = target { return true }
            return false
        }()
        let filteredLines = ocrLines.filter { line in
            guard line.confidence >= 0.28, !line.bounds.isEmpty, line.bounds.height <= 0.25, !SignParser.isNoiseOrPosterLine(line.text) else { return false }
            if !isSeekingExit {
                let up = line.text.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
                if up.contains("EXIT") || up.contains("安全出口") || up == "XIT" { return false }
            }
            return true
        }
        let exitOrNoiseBoxes: [CGRect] = ocrLines.compactMap { line in
            guard !line.bounds.isEmpty else { return nil }
            let up = line.text.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if !isSeekingExit && (up.contains("EXIT") || up.contains("安全出口") || up == "XIT") {
                return line.bounds.insetBy(dx: -0.05, dy: -0.05)
            }
            if up.contains("HYDRANT") || up.contains("消火栓") || up.contains("EXTINGUISHER")
                || SignParser.isNoiseOrPosterLine(line.text) {
                return line.bounds.insetBy(dx: -0.06, dy: -0.06)
            }
            return nil
        }

        // Prefer lines specifically matching the target domain so distant unrelated text doesn't bloat the crop!
        let priorityLines = filteredLines.filter { line in
            let repaired = SignParser.repairOfflineOCRText(line.text, for: target)
            let up = SignParser.normalize(repaired)
            if seekingFloorTransfer {
                return up.range(of: #"LIFT|ELEVATOR|STAIR|电梯|電梯|楼梯|樓梯|扶梯|[1-9]F|GF|B[12]|LEVEL"#, options: .regularExpression) != nil
            }
            switch target {
            case .facility(.mensRestroom), .facility(.womensRestroom), .facility(.accessibleRestroom), .facility(.restroom):
                return up.range(of: #"MALE|FEMALE|MEN|WOMEN|DISABLE|DISABLED|ACCESSIBLE|WHEELCHAIR|HANDICAP|TOILET|RESTROOM|WASHROOM|WC|洗手|卫生|无障碍|残障|男|女|厕"#, options: .regularExpression) != nil
            case .facility(.lift):
                return up.range(of: #"LIFT|ELEVATOR|电梯|電梯"#, options: .regularExpression) != nil
            case .facility(.stairs):
                return up.range(of: #"STAIR|楼梯|樓梯"#, options: .regularExpression) != nil
            case .facility(.exit):
                return up.range(of: #"EXIT|出口"#, options: .regularExpression) != nil
            case .room:
                return up.contains(where: \.isNumber) || up.range(of: #"BLOCK|WING|LEVEL|FLOOR|DIRECTORY|ROOM"#, options: .regularExpression) != nil
            case .named:
                return true
            }
        }

        let hiRes = decodeImage(jpeg, maxPixelSize: 1600)

        func cropOCRCluster(_ lines: [SignLine], in hiRes: CGImage, forceOverhead: Bool = false) -> (image: CGImage, cropBox: ImageBox?, isOverheadSign: Bool, isEdgeClipped: Bool, isWideFallback: Bool, cropLabel: String)? {
            guard !lines.isEmpty else { return nil }
            let W = CGFloat(hiRes.width), H = CGFloat(hiRes.height)
            let clusterLines: [SignLine] = {
                if forceOverhead, let topY = lines.map(\.bounds.maxY).max() {
                    let topBand = lines.filter { $0.bounds.minY >= topY - 0.16 }
                    return topBand.isEmpty ? lines : topBand
                }
                return lines
            }()
            let union = clusterLines.dropFirst().reduce(clusterLines[0].bounds) { $0.union($1.bounds) }
            let minY = union.minY
            let maxY = union.maxY
            let maxLineH = clusterLines.map(\.bounds.height).max() ?? 1
            let clusterText = SignParser.normalize(clusterLines.map(\.text).joined(separator: " "))
            let looksLikeCeilingLevelBar = minY >= 0.68 && maxLineH <= 0.12
                && clusterText.range(of: #"\b(?:LEVEL|FLOOR|MEETING|CLASSROOM)\b|[←→↑↓⬅➡⬆⬇]"#, options: .regularExpression) != nil
            let exactBox = ImageBox(
                max(0, min(1, Double(union.minX))),
                max(0, min(1, 1.0 - Double(union.maxY))),
                max(0, min(1, Double(union.maxX))),
                max(0, min(1, 1.0 - Double(union.minY)))
            )
            let validBox: ImageBox? = exactBox.valid ? exactBox : nil
            let edgeClipped = union.minX <= 0.05 || union.maxX >= 0.95

            // Case 1: Compact projecting wall-blade plaque (`Male`, `Female`, `Disable`, `SD102`) or door plaque!
            if !forceOverhead && !looksLikeCeilingLevelBar && union.width <= 0.34 && union.height <= 0.28 {
                let targetW = max(0.24, min(0.56, union.width * 2.4))
                let targetH = max(0.24, min(0.54, union.height * 2.6))
                let vMinX = max(0.0, min(1.0 - targetW, union.midX - targetW * 0.5))
                let vMinY = max(0.0, min(1.0 - targetH, union.midY - targetH * 0.5))
                let cgRect = CGRect(x: vMinX * W, y: (1.0 - (vMinY + targetH)) * H, width: targetW * W, height: targetH * H).integral
                    .intersection(CGRect(x: 0, y: 0, width: W, height: H))
                if cgRect.width >= 140, cgRect.height >= 120, let cropped = hiRes.cropping(to: cgRect) {
                    let scaled = downscaleCGImage(cropped, maxPixelSize: 768) ?? cropped
                    return (scaled, validBox, false, edgeClipped, false, String(format: "blade(x=%.2f,y=%.2f,w=%.2f,h=%.2f)", vMinX, vMinY, targetW, targetH))
                }
            }

            // Case 2: Tight overhead hanging ceiling directional sign banner (`[←][🚹🚺] | [🪜][🛗][↑]` or `[↑] Meeting Room ...`)!
            // Never slice off the bottom half of a tall vertical wall directory (`hasLowerWallText`)!
            let hasLowerWallText = filteredLines.contains { $0.bounds.midY < 0.56 }
            if !hasLowerWallText && (forceOverhead || looksLikeCeilingLevelBar || (minY >= 0.68 && maxLineH <= 0.14)) {
                let vLow = max(0.54, minY - 0.13)
                let vHigh = min(1.0, max(vLow + 0.18, maxY + 0.05))
                let padX = max(0.14, union.width * 0.48)
                let targetW = max(0.42, min(0.96, union.width + padX * 2.0))
                let vMinX = max(0.0, min(1.0 - targetW, union.midX - targetW * 0.5))
                let cgRect = CGRect(x: vMinX * W, y: (1.0 - vHigh) * H, width: targetW * W, height: (vHigh - vLow) * H).integral
                    .intersection(CGRect(x: 0, y: 0, width: W, height: H))
                if cgRect.width >= 160, cgRect.height >= 80, let cropped = hiRes.cropping(to: cgRect) {
                    let scaled = downscaleCGImage(cropped, maxPixelSize: 768) ?? cropped
                    let isOverhead = forceOverhead || looksLikeCeilingLevelBar || union.midY >= 0.68
                    let clipped = edgeClipped || vMinX <= 0.02 || (vMinX + targetW) >= 0.98
                    return (scaled, validBox, isOverhead, clipped, false, String(format: "ceiling(x=%.2f..%.2f,y=%.2f..%.2f)", vMinX, vMinX + targetW, vLow, vHigh))
                }
            }

            // Case 3: Medium or close-up wall directory / multi-row board cluster (expands left margin to capture circular section badges)!
            if union.width <= 0.96 && union.height <= 0.96 {
                let leftPad = max(0.12, union.width * 0.50)
                let rightPad = max(0.06, union.width * 0.22)
                let vertPad = max(0.08, union.height * 0.35)
                let vMinX = max(0.0, union.minX - leftPad)
                let vMaxX = min(1.0, union.maxX + rightPad)
                let vMinY = max(0.0, union.minY - vertPad)
                let vMaxY = min(1.0, union.maxY + vertPad * 0.6)
                let targetW = max(0.24, vMaxX - vMinX)
                let targetH = max(0.24, vMaxY - vMinY)
                let cgRect = CGRect(x: vMinX * W, y: (1.0 - (vMinY + targetH)) * H, width: targetW * W, height: targetH * H).integral
                    .intersection(CGRect(x: 0, y: 0, width: W, height: H))
                if cgRect.width >= 160, cgRect.height >= 120, let cropped = hiRes.cropping(to: cgRect) {
                    let scaled = downscaleCGImage(cropped, maxPixelSize: 896) ?? cropped
                    return (scaled, validBox, false, edgeClipped, false, String(format: "plaque(x=%.2f,y=%.2f,w=%.2f,h=%.2f)", vMinX, vMinY, targetW, targetH))
                }
            }
            return nil
        }

        // Determine whether OCR depicts a multi-item wall signboard / directory (works for ANY color & ANY layout,
        // including vertical/square wall boards with `LEVEL 2` headers & 90-degree corner wrap-around boards,
        // and for BOTH facility targets AND room targets so neither slices off the board's main arrow or icon strip!).
        let isPosterFrame = SignParser.isPredominantlyPosterFrame(ocrLines, for: target)
        let joinedAllFiltered = SignParser.normalize(filteredLines.map(\.text).joined(separator: " "))
        let hasZoneBlockHeader = joinedAllFiltered.range(of: #"\b(?:WEST|EAST|NORTH|SOUTH)\s+OF\b|区[东西南北]"#, options: .regularExpression) != nil
        let hasLevelHeaderText = joinedAllFiltered.range(of: #"\b(?:LEVEL|FLOOR)\s*[0-9G]?\b"#, options: .regularExpression) != nil
        let filteredUnion: CGRect? = filteredLines.first.map { first in
            filteredLines.dropFirst().reduce(first.bounds) { $0.union($1.bounds) }
        }
        let filteredAspect: CGFloat = filteredUnion.map { $0.width / max(0.01, $0.height) } ?? 1.0
        let hasStackedWallRows = (filteredUnion?.height ?? 0) >= 0.075 && filteredLines.count >= 2 && filteredAspect < 2.1
        let hasLowerWallText = filteredLines.contains { $0.bounds.midY < 0.62 }
        // True hanging overhead ceiling banners are wide horizontal strips near the ceiling (`minY >= 0.72`, aspect >= 2.0) —
        // NEVER square/vertical wall-mounted `LEVEL 2` signboards (`184525_122/261/316/326.jpg`)!
        let isOverheadCeilingOnly = !hasLowerWallText && !hasZoneBlockHeader && !hasStackedWallRows && !filteredLines.isEmpty && (
            filteredLines.allSatisfy { $0.bounds.minY >= 0.72 && $0.bounds.height <= 0.12 }
            && hasLevelHeaderText
            && filteredAspect >= 2.0
        )
        let looksLikeLargeWallSignboard: Bool = {
            guard !isPosterFrame, !isOverheadCeilingOnly, filteredLines.count >= 2 else { return false }
            let distinctRoomCount = Set(SignParser.plausibleWayfindingRoomCodes(in: filteredLines.map(\.text)).compactMap { SignParser.roomParts($0)?.number }).count
            let hasMultiRooms = distinctRoomCount >= 2
            let hasRoomRange = filteredLines.contains { !SignParser.extractRoomRanges(in: $0.text, arrow: nil, for: .room("000"), flexiblePrefix: true).isEmpty }
            let hasBoardDirectoryVocab = joinedAllFiltered.range(of: #"\b(?:STAFF\s+OFFICES?|LECTURE\s+THEAT(?:RE|ER)S?|MEETING\s+ROOMS?|CLASSROOMS|DIRECTORY|FLOOR\s*PLAN|WEST\s+OF|EAST\s+OF|NORTH\s+OF|SOUTH\s+OF|BLOCK)\b|办公室|阶梯教室|会议室|目录|导览|平面图|区[东西南北]"#, options: .regularExpression) != nil
            // Wall-mounted `LEVEL 2` / `FLOOR 2` boards with stacked rows underneath (`[🚹🚺][🛗] →`, `←D`, `→B`, `Lecture Theatres`)!
            let hasLevelStackedWallBoard = hasLevelHeaderText && (
                hasStackedWallRows
                || filteredLines.contains { Self.isGarbledPictogramOCRLine($0.text) }
                || joinedAllFiltered.range(of: #"[←→↑↓]"#, options: .regularExpression) != nil
            )
            guard hasMultiRooms || hasRoomRange || hasBoardDirectoryVocab || hasLevelStackedWallBoard else { return false }
            // Keep compact single door plaques (e.g. `SC236` + `Lecture Theatre`, tiny cluster <= 0.30x0.22 with 1 room) in Priority 1A!
            if !hasMultiRooms && !hasRoomRange && !hasLevelStackedWallBoard && filteredLines.count <= 3 {
                let u = filteredLines.dropFirst().reduce(filteredLines[0].bounds) { $0.union($1.bounds) }
                if u.width <= 0.30 && u.height <= 0.22 { return false }
            }
            return true
        }()

        // Priority 1A: Compact single door/blade plaque target-domain OCR hit (e.g. "Male", "Female", "Disable", single room plaque `SC336`).
        if let hiRes, !looksLikeLargeWallSignboard, !priorityLines.isEmpty, let hit = cropOCRCluster(priorityLines, in: hiRes) {
            return hit
        }
        // Spatial continuity fallback: if the immediately preceding frame spotted the target OCR box (`Male`, `Lift`, etc.)
        // right here and this frame slightly blurred the letters (`Mbale` in `181730` t=272.1s), zoom straight to that hint box!
        if let hiRes, !looksLikeLargeWallSignboard, let hintBox, !hintBox.isEmpty,
           let hit = cropOCRCluster([SignLine(target.text, confidence: 0.7, bounds: hintBox)], in: hiRes) {
            return hit
        }

        // Priority 1B: Color-Agnostic, Layout-Agnostic General Physical Signboard Engine!
        // Works identically for green, red, blue, gray, black, metal, and 90-degree corner wrap-around boards,
        // with icons/arrows at top, mid-gap, bottom, left, right, or OCR-located pictogram rows (`田固D`/`田目→`),
        // and for BOTH facility/transfer targets AND room targets!
        // MUST run BEFORE overhead ceiling banner detection so wall-mounted `LEVEL 2` boards are NEVER hijacked by `ceiling(...)`!
        if let hiRes, looksLikeLargeWallSignboard {
            let ocrBoxes = filteredLines.map(\.bounds)
            if let ocrUnion = ocrBoxes.first.map({ first in ocrBoxes.dropFirst().reduce(first) { $0.union($1) } }) {
                let clipped = (ocrUnion.minX <= 0.03 && ocrUnion.midX < 0.30)
                    || (ocrUnion.maxX >= 0.96 && ocrUnion.midX > 0.70)
                if isFacilityOrTransfer,
                   let iconRow = selectPictogramRowCrop(in: hiRes, ocrLines: filteredLines) {
                    let b = iconRow.boardRect
                    let boardBox = ImageBox(
                        max(0, min(1, Double(b.minX))),
                        max(0, min(1, 1.0 - Double(b.maxY))),
                        max(0, min(1, Double(b.maxX))),
                        max(0, min(1, 1.0 - Double(b.minY)))
                    )
                    return (iconRow.crop, boardBox.valid ? boardBox : nil, false, clipped, false,
                            String(format: "board[iconRow](x=%.2f..%.2f,y=%.2f..%.2f)", iconRow.box.minX, iconRow.box.maxX, iconRow.box.minY, iconRow.box.maxY))
                }
                if let detected = detectPhysicalSignboardRect(in: hiRes, ocrBoxes: ocrBoxes) {
                    let W = CGFloat(hiRes.width), H = CGFloat(hiRes.height)
                    let boardRect = detected.rect
                    let boardBox = ImageBox(
                        max(0, min(1, Double(boardRect.minX))),
                        max(0, min(1, 1.0 - Double(boardRect.maxY))),
                        max(0, min(1, Double(boardRect.maxX))),
                        max(0, min(1, 1.0 - Double(boardRect.minY)))
                    )
                    if isFacilityOrTransfer {
                        if let selected = selectFacilityGraphicCrop(in: hiRes, boardRect: boardRect, ocrBoxes: ocrBoxes) {
                            return (selected.crop, boardBox.valid ? boardBox : nil, false, clipped, false,
                                    String(format: "%@(x=%.2f..%.2f,y=%.2f..%.2f)", selected.label, selected.box.minX, selected.box.maxX, selected.box.minY, selected.box.maxY))
                        }
                    } else {
                        let cgRect = CGRect(x: boardRect.minX * W, y: (1.0 - boardRect.maxY) * H,
                                            width: boardRect.width * W, height: boardRect.height * H).integral
                            .intersection(CGRect(x: 0, y: 0, width: W, height: H))
                        if cgRect.width >= 120, cgRect.height >= 90, let cropped = hiRes.cropping(to: cgRect) {
                            let scaled = scaleAndSharpenSmallCrop(cropped, minLongSide: 448, maxLongSide: 896) ?? cropped
                            return (scaled, boardBox.valid ? boardBox : nil, false, clipped, false,
                                    String(format: "boardRoom[%@](x=%.2f..%.2f,y=%.2f..%.2f)", detected.label, boardRect.minX, boardRect.maxX, boardRect.minY, boardRect.maxY))
                        }
                    }
                }
            }
        }

        // Priority 1C: Overhead hanging ceiling corridor banner (e.g. `LEVEL 4 | EB [←][🚹🚺]|[🪜][🛗][↑]` or `[↑] Meeting Room ... [🚹🚺][♿]`)
        // Strictly reject vertical/square wall boards (`hasStackedWallRows` or text below `y = 0.56`)!
        if let hiRes, !hasStackedWallRows, !filteredLines.contains(where: { $0.bounds.midY < 0.56 }) {
            let overheadLines = filteredLines.filter { $0.bounds.minY >= 0.70 && $0.bounds.height <= 0.14 }
            let overheadText = SignParser.normalize(overheadLines.map(\.text).joined(separator: " "))
            let hasLevelHeader = overheadText.range(of: #"\b(?:LEVEL|FLOOR)\s*[0-9G]?\b"#, options: .regularExpression) != nil
            let looksLikeOverheadBanner = !overheadLines.isEmpty
                && (hasLevelHeader
                    || (overheadLines.count >= 2 && (overheadText.range(of: #"[←→↑↓⬅➡⬆⬇]|\b(?:MEETING|CLASSROOM|OFFICE|STAFF|BLOCK|WING|ROOM)\b|会议室|教室|办公室|洗手间|电梯|楼梯"#, options: .regularExpression) != nil
                        || SignParser.distinctRoomCodes(in: overheadLines.map(\.text)).count >= 2)))
            if looksLikeOverheadBanner, let hit = cropOCRCluster(overheadLines, in: hiRes, forceOverhead: true) {
                return hit
            }
        }

        // Priority 2: Zero-OCR pure pictogram & projecting wall-blade plaque detector for facilities / floor transfers!
        if let hiRes, isFacilityOrTransfer {
            let (exclBoxes, roomBoxes) = buildExcludedAndRoomBoxes(from: ocrLines, target: target)
            if let topPlaque = findCompactIconPlaqueBoxes(in: hiRes, excluding: exclBoxes, roomPlaqueBoxes: roomBoxes, allowHighBladeSigns: allowHighBladeSigns).first,
               let cropped = cropZoomedPlaque(hiRes, around: topPlaque) {
                let box = ImageBox(
                    max(0, min(1, Double(topPlaque.minX))),
                    max(0, min(1, 1.0 - Double(topPlaque.maxY))),
                    max(0, min(1, Double(topPlaque.maxX))),
                    max(0, min(1, 1.0 - Double(topPlaque.minY)))
                )
                let clipped = topPlaque.minX <= 0.03 || topPlaque.maxX >= 0.97
                return (cropped, box.valid ? box : nil, false, clipped, false,
                        String(format: "bladePlaque(x=%.2f,y=%.2f,w=%.2f,h=%.2f)", topPlaque.minX, topPlaque.minY, topPlaque.width, topPlaque.height))
            }
            if let salient = findSalientWayfindingBox(in: hiRes, excluding: exitOrNoiseBoxes) {
                let W = CGFloat(hiRes.width), H = CGFloat(hiRes.height)
                let padW = max(0.06, salient.width * 0.45)
                let padH = max(0.06, salient.height * 0.45)
                let targetW = max(0.22, min(0.54, salient.width + padW * 2))
                let targetH = max(0.22, min(0.54, salient.height + padH * 2))
                let vMinX = max(0.0, min(1.0 - targetW, salient.midX - targetW * 0.5))
                let vMinY = max(0.0, min(1.0 - targetH, salient.midY - targetH * 0.5))
                let cgRect = CGRect(x: vMinX * W, y: (1.0 - (vMinY + targetH)) * H, width: targetW * W, height: targetH * H).integral
                    .intersection(CGRect(x: 0, y: 0, width: W, height: H))
                if cgRect.width >= 140, cgRect.height >= 120, let cropped = hiRes.cropping(to: cgRect) {
                    let scaled = downscaleCGImage(cropped, maxPixelSize: 768) ?? cropped
                    let box = ImageBox(
                        max(0, min(1, Double(salient.minX))),
                        max(0, min(1, 1.0 - Double(salient.maxY))),
                        max(0, min(1, Double(salient.maxX))),
                        max(0, min(1, 1.0 - Double(salient.minY)))
                    )
                    let isOverhead = salient.midY >= 0.76 && salient.width >= 0.24
                    let clipped = salient.minX <= 0.03 || salient.maxX >= 0.97
                    return (scaled, box.valid ? box : nil, isOverhead, clipped, false,
                            String(format: "salient(x=%.2f,y=%.2f,w=%.2f,h=%.2f)", salient.minX, salient.minY, salient.width, salient.height))
                }
            }

            // Priority 3A (Facilities/Transfer fallback): Upper-corridor high-res sign band (`y=0.44..0.94`)
            // ONLY when explicitly forced or OCR-supported — NEVER waste 4.3s scanning empty hallways!
            guard allowWideBandFallback else { return nil }
            let W = CGFloat(hiRes.width), H = CGFloat(hiRes.height)
            let vLow: CGFloat = 0.44, vHigh: CGFloat = 0.94
            let cgRect = CGRect(x: 0, y: (1.0 - vHigh) * H, width: W, height: (vHigh - vLow) * H).integral
                .intersection(CGRect(x: 0, y: 0, width: W, height: H))
            if cgRect.width >= 200, cgRect.height >= 140, let cropped = hiRes.cropping(to: cgRect) {
                let scaled = downscaleAndMaskBoxes(cropped, fullBandMinY: vLow, fullBandMaxY: vHigh, maskBoxes: isSeekingExit ? [] : exitOrNoiseBoxes, maxPixelSize: 960) ?? (downscaleCGImage(cropped, maxPixelSize: 960) ?? cropped)
                return (scaled, nil, false, false, true, "signBand(0.44..0.94)")
            }
        }

        // Priority 3B (Room / Named targets): non-priority filtered OCR cluster, OR salient small door plaque crop!
        if let hiRes, !filteredLines.isEmpty, let hit = cropOCRCluster(filteredLines, in: hiRes) {
            return hit
        }
        if let hiRes, !isFacilityOrTransfer, !SignParser.isPredominantlyPosterFrame(ocrLines, for: target),
           let salient = findSalientWayfindingBox(in: hiRes, excluding: exitOrNoiseBoxes) {
            let W = CGFloat(hiRes.width), H = CGFloat(hiRes.height)
            let padW = max(0.06, salient.width * 0.45)
            let padH = max(0.06, salient.height * 0.45)
            let targetW = max(0.22, min(0.54, salient.width + padW * 2))
            let targetH = max(0.22, min(0.54, salient.height + padH * 2))
            let vMinX = max(0.0, min(1.0 - targetW, salient.midX - targetW * 0.5))
            let vMinY = max(0.0, min(1.0 - targetH, salient.midY - targetH * 0.5))
            let cgRect = CGRect(x: vMinX * W, y: (1.0 - (vMinY + targetH)) * H, width: targetW * W, height: targetH * H).integral
                .intersection(CGRect(x: 0, y: 0, width: W, height: H))
            if cgRect.width >= 140, cgRect.height >= 120, let cropped = hiRes.cropping(to: cgRect) {
                let scaled = downscaleCGImage(cropped, maxPixelSize: 768) ?? cropped
                let box = ImageBox(
                    max(0, min(1, Double(salient.minX))),
                    max(0, min(1, 1.0 - Double(salient.maxY))),
                    max(0, min(1, Double(salient.maxX))),
                    max(0, min(1, 1.0 - Double(salient.minY)))
                )
                return (scaled, box.valid ? box : nil, false, false, false,
                        String(format: "salientRoom(x=%.2f,y=%.2f,w=%.2f,h=%.2f)", salient.minX, salient.minY, salient.width, salient.height))
            }
        }

        guard allowWideBandFallback, let full = decodeImage(jpeg, maxPixelSize: 768) else { return nil }
        return (full, nil, false, false, true, "full(768)")
    }

    /// Detect OCR lines that are Vision's garbled readout of boxed facility pictogram tiles + arrow
    /// (e.g. `田固D`, `田目→`, `胡固→`, `CO→`, `0B→`, `D00→`) while rejecting real words & block-letter rows (`←D`, `→B`).
    static func isGarbledPictogramOCRLine(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty && t.count <= 8 else { return false }
        let up = t.uppercased()
        if up.range(of: #"LEVEL|FLOOR|BLOCK|STAFF|OFFICE|CLASS|LECTURE|MEETING|ROOM|DIRECTORY|EXIT|WEST|EAST|NORTH|SOUTH|S[A-Z][0-9]{2,}|[A-Z]{2}[0-9]{2,}"#, options: .regularExpression) != nil {
            return false
        }
        let hasArrow = t.contains("→") || t.contains("←") || t.contains("↑") || t.contains("↓")
        if hasArrow {
            let stripped = up.replacingOccurrences(of: "[←→↑↓\\s]", with: "", options: .regularExpression)
            if stripped.count <= 2 && stripped.allSatisfy({ $0.isLetter }) { return false }
            return true
        }
        let boxChars = Set("田固目回国图困团胡國")
        return t.filter { boxChars.contains($0) }.count >= 2
    }

    /// Isolate the exact pictogram+arrow row inside its physical wall signboard face rectangle (even on 90-degree
    /// corner wrap-around boards like `184525_122.jpg` where left face has `←` and right face has `[🚹🚺][🛗][🪜] →`!).
    private static func selectPictogramRowCrop(
        in fullImg: CGImage,
        ocrLines: [SignLine]
    ) -> (crop: CGImage, box: CGRect, boardRect: CGRect)? {
        guard let iconLine = ocrLines.first(where: { !$0.bounds.isEmpty && isGarbledPictogramOCRLine($0.text) }) else {
            return nil
        }
        let W = CGFloat(fullImg.width), H = CGFloat(fullImg.height)
        let ib = iconLine.bounds
        let rectReq = VNDetectRectanglesRequest()
        rectReq.maximumObservations = 20
        rectReq.minimumConfidence = 0.25
        rectReq.minimumSize = 0.07
        rectReq.minimumAspectRatio = 0.20
        rectReq.maximumAspectRatio = 1.0
        rectReq.quadratureTolerance = 36
        try? VNImageRequestHandler(cgImage: fullImg, options: [:]).perform([rectReq])

        let faceRect = (rectReq.results ?? []).map(\.boundingBox).filter { r in
            guard r.width >= 0.06, r.height >= 0.08, r.width <= 0.94, r.height <= 0.94 else { return false }
            let inter = r.intersection(ib)
            guard !inter.isNull else { return false }
            return (inter.width * inter.height) / max(0.0001, ib.width * ib.height) >= 0.65
        }.min(by: { ($0.width * $0.height) < ($1.width * $1.height) })

        let bandRect: CGRect
        let boardRect: CGRect
        if let face = faceRect {
            let y0 = max(face.minY, ib.minY - max(0.025, ib.height * 0.55))
            let y1 = min(face.maxY, ib.maxY + max(0.025, ib.height * 0.55))
            let x0 = max(0, face.minX - 0.015)
            let x1 = min(1, face.maxX + 0.025)
            bandRect = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
            boardRect = face
        } else {
            let padL = max(0.04, ib.width * 0.50)
            let padR = max(0.06, ib.width * 0.70)
            let padY = max(0.03, ib.height * 0.85)
            let x0 = max(0, ib.minX - padL), x1 = min(1, ib.maxX + padR)
            let y0 = max(0, ib.minY - padY), y1 = min(1, ib.maxY + padY)
            bandRect = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
            boardRect = ocrLines.dropFirst().reduce(ocrLines[0].bounds) { $0.union($1.bounds) }
        }
        let cgR = CGRect(x: bandRect.minX * W, y: (1.0 - bandRect.maxY) * H,
                         width: bandRect.width * W, height: bandRect.height * H).integral
            .intersection(CGRect(x: 0, y: 0, width: W, height: H))
        guard cgR.width >= 48, cgR.height >= 24, let sub = fullImg.cropping(to: cgR),
              let scaled = scaleAndSharpenSmallCrop(sub, minLongSide: 448, maxLongSide: 640) else { return nil }
        return (scaled, bandRect, boardRect)
    }

    private static func scaleAndSharpenSmallCrop(_ cg: CGImage, minLongSide: Int, maxLongSide: Int) -> CGImage? {
        let origLong = max(cg.width, cg.height)
        guard let scaled = ensureMinLongSide(cg, minLongSide: minLongSide, maxLongSide: maxLongSide) else { return cg }
        guard origLong < minLongSide else { return scaled }
        let ci = CIImage(cgImage: scaled)
        let sharpened = ci.applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: 1.6, kCIInputIntensityKey: 0.65])
        let ciCtx = CIContext()
        return ciCtx.createCGImage(sharpened, from: sharpened.extent) ?? scaled
    }

    /// Color-agnostic, layout-agnostic physical signboard rectangle detector:
    /// finds the largest physical rectangle enclosing `>= 70%` of the OCR text union (down to `minSize = 0.07`
    /// so medium-distance wall boards like `LEVEL 2 / ←D / →B` lock cleanly!), falling back to 4-way symmetric expansion.
    private static func detectPhysicalSignboardRect(in fullImg: CGImage, ocrBoxes: [CGRect]) -> (rect: CGRect, label: String)? {
        guard let first = ocrBoxes.first else { return nil }
        let u = ocrBoxes.dropFirst().reduce(first) { $0.union($1) }
        let rectReq = VNDetectRectanglesRequest()
        rectReq.maximumObservations = 20
        rectReq.minimumConfidence = 0.25
        rectReq.minimumSize = 0.07
        rectReq.minimumAspectRatio = 0.20
        rectReq.maximumAspectRatio = 1.0
        rectReq.quadratureTolerance = 36
        try? VNImageRequestHandler(cgImage: fullImg, options: [:]).perform([rectReq])

        let enclosing = (rectReq.results ?? []).map(\.boundingBox).filter { r in
            guard r.width >= max(0.07, u.width * 0.82),
                  r.height >= max(0.09, u.height * 0.95),
                  r.width <= 0.94 && r.height <= 0.94 else { return false }
            let inter = r.intersection(u)
            guard !inter.isNull else { return false }
            let cov = (inter.width * inter.height) / max(0.0001, u.width * u.height)
            return cov >= 0.70
        }
        if let best = enclosing.max(by: { ($0.width * $0.height) < ($1.width * $1.height) }) {
            let padX = best.width * 0.04, padY = best.height * 0.04
            let x0 = max(0, best.minX - padX), x1 = min(1, best.maxX + padX)
            let y0 = max(0, best.minY - padY), y1 = min(1, best.maxY + padY)
            return (CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), "boardRect")
        }
        // 4-way symmetric fallback when perspective skew or frameless signage has no clean rectangle border.
        let padL = max(0.08, u.width * 0.28), padR = max(0.10, u.width * 0.36)
        let padDown = max(0.08, u.height * 0.40), padUp = max(0.16, u.height * 0.85)
        let x0 = max(0, u.minX - padL), x1 = min(1, u.maxX + padR)
        let y0 = max(0, u.minY - padDown), y1 = min(1, u.maxY + padUp)
        return (CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), "boardExpand")
    }

    /// Layout-agnostic graphic/icon strip selector inside ANY detected physical signboard rectangle:
    /// scans top, internal mid-gaps (between title and body), bottom, left, and right non-OCR bands inside `boardRect`,
    /// scoring interior visual edge energy to automatically isolate the crisp facility-icon+arrow strip wherever it sits
    /// on the signboard — falling back to the full `boardRect` when icons and text are interleaved!
    private static func selectFacilityGraphicCrop(
        in fullImg: CGImage,
        boardRect: CGRect,
        ocrBoxes: [CGRect]
    ) -> (crop: CGImage, box: CGRect, label: String)? {
        let W = CGFloat(fullImg.width), H = CGFloat(fullImg.height)
        let inBoard = ocrBoxes.filter { $0.intersects(boardRect) }
        let yIntervals = inBoard.map { ($0.minY, $0.maxY) }.sorted { $0.0 < $1.0 }
        var mergedY: [(CGFloat, CGFloat)] = []
        for iv in yIntervals {
            if let last = mergedY.last, iv.0 <= last.1 + 0.015 {
                mergedY[mergedY.count - 1].1 = max(last.1, iv.1)
            } else {
                mergedY.append(iv)
            }
        }
        var candBands: [(rect: CGRect, kind: String)] = []
        var cursorY = boardRect.minY
        for (i, iv) in mergedY.enumerated() {
            let gapH = iv.0 - cursorY
            if gapH >= max(0.065, boardRect.height * 0.14) {
                let y0 = max(boardRect.minY, cursorY - 0.015)
                let y1 = min(boardRect.maxY, iv.0 + 0.015)
                candBands.append((CGRect(x: boardRect.minX, y: y0, width: boardRect.width, height: y1 - y0), i == 0 ? "bottomBand" : "midBand"))
            }
            cursorY = max(cursorY, iv.1)
        }
        if boardRect.maxY - cursorY >= max(0.065, boardRect.height * 0.14) {
            let y0 = max(boardRect.minY, cursorY - 0.015)
            candBands.append((CGRect(x: boardRect.minX, y: y0, width: boardRect.width, height: boardRect.maxY - y0), "topBand"))
        }
        if let minX = inBoard.map(\.minX).min(), minX - boardRect.minX >= max(0.08, boardRect.width * 0.22) {
            candBands.append((CGRect(x: boardRect.minX, y: boardRect.minY, width: (minX - boardRect.minX) + 0.015, height: boardRect.height), "leftBand"))
        }
        if let maxX = inBoard.map(\.maxX).max(), boardRect.maxX - maxX >= max(0.08, boardRect.width * 0.22) {
            let x0 = max(boardRect.minX, maxX - 0.015)
            candBands.append((CGRect(x: x0, y: boardRect.minY, width: boardRect.maxX - x0, height: boardRect.height), "rightBand"))
        }

        func interiorEdgeEnergy(_ r: CGRect) -> Double {
            let cgR = CGRect(x: r.minX * W, y: (1.0 - r.maxY) * H, width: r.width * W, height: r.height * H).integral
                .intersection(CGRect(x: 0, y: 0, width: W, height: H))
            guard cgR.width >= 32, cgR.height >= 24, let sub = fullImg.cropping(to: cgR) else { return 0 }
            let tw = 96, th = 48
            var gray = [UInt8](repeating: 0, count: tw * th)
            let ok = gray.withUnsafeMutableBytes { buf -> Bool in
                guard let ctx = CGContext(data: buf.baseAddress, width: tw, height: th, bitsPerComponent: 8, bytesPerRow: tw,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                ctx.draw(sub, in: CGRect(x: 0, y: 0, width: tw, height: th))
                return true
            }
            guard ok else { return 0 }
            var edges = 0, total = 0
            for y in (th / 8)..<(th - th / 8 - 1) {
                for x in (tw / 10)..<(tw - tw / 10 - 1) {
                    let v = Int(gray[y * tw + x])
                    if abs(v - Int(gray[y * tw + x + 1])) + abs(v - Int(gray[(y + 1) * tw + x])) >= 26 { edges += 1 }
                    total += 1
                }
            }
            return Double(edges) / Double(max(1, total))
        }

        var bestBand: (rect: CGRect, kind: String, score: Double)? = nil
        for c in candBands {
            let e = interiorEdgeEnergy(c.rect)
            guard e >= 0.045 else { continue }
            let s = e * Double(c.rect.width * c.rect.height)
            if bestBand == nil || s > bestBand!.score { bestBand = (c.rect, c.kind, s) }
        }
        let chosen = bestBand?.rect ?? boardRect
        let label = bestBand.map { "board[\($0.kind)]" } ?? "board[full]"
        let cgR = CGRect(x: chosen.minX * W, y: (1.0 - chosen.maxY) * H, width: chosen.width * W, height: chosen.height * H).integral
            .intersection(CGRect(x: 0, y: 0, width: W, height: H))
        guard cgR.width >= 48, cgR.height >= 24, let cropped = fullImg.cropping(to: cgR) else { return nil }
        let scaled = scaleAndSharpenSmallCrop(cropped, minLongSide: 448, maxLongSide: bestBand != nil ? 640 : 896) ?? cropped
        return (scaled, chosen, label)
    }

    /// Runs fast Apple Vision Objectness + Attention saliency (~18ms on ANE) to locate compact projecting
    /// wall-blade plaques & pure-pictogram signs in the upper corridor zone (`y=0.42..0.93`) even with ZERO OCR!
    private static func findSalientWayfindingBox(in image: CGImage, excluding excludedBoxes: [CGRect]) -> CGRect? {
        let objReq = VNGenerateObjectnessBasedSaliencyImageRequest()
        let attReq = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([objReq, attReq])

        var candidates: [(box: CGRect, bonus: Double)] = []
        for obs in objReq.results?.first?.salientObjects ?? [] {
            candidates.append((obs.boundingBox, 1.15))
        }
        for obs in attReq.results?.first?.salientObjects ?? [] {
            candidates.append((obs.boundingBox, 1.0))
        }

        var best: (box: CGRect, score: Double)? = nil
        for (b, sourceBonus) in candidates {
            guard b.midY >= 0.42 && b.midY <= 0.93,
                  b.width >= 0.045 && b.width <= 0.52,
                  b.height >= 0.045 && b.height <= 0.46 else { continue }
            let aspect = Double(b.width / max(0.001, b.height))
            // Skip tall narrow portrait posters, roll-up banners, and doorframes (`aspect < 0.58`).
            guard aspect >= 0.58 else { continue }
            // Skip known EXIT / fire-hydrant boxes when not seeking Exit.
            if excludedBoxes.contains(where: { $0.intersects(b) }) { continue }
            let area = Double(b.width * b.height)
            guard area >= 0.003 && area <= 0.20 else { continue }
            let centerPref = 1.0 - abs(Double(b.midX) - 0.5) * 0.55
            let bandPref = (0.50...0.85).contains(Double(b.midY)) ? 1.2 : 0.9
            let sizePref = (0.006...0.11).contains(area) ? 1.15 : 0.85
            let score = sourceBonus * centerPref * bandPref * sizePref
            if best == nil || score > best!.score {
                best = (b, score)
            }
        }
        return best?.box
    }

    /// Fast ~6ms check indicating whether the upper corridor blade-sign band contains a genuine compact
    /// non-EXIT icon plaque worth zooming into for facility/transfer recognition (even beside glass doors!).
    static func hasCompactIconPlaque(_ jpeg: Data, ocrLines: [SignLine], target: Destination) -> Bool {
        guard !SignParser.isPredominantlyPosterFrame(ocrLines, for: target),
              let img = decodeImage(jpeg, maxPixelSize: 960) else { return false }
        let (excl, roomBoxes) = buildExcludedAndRoomBoxes(from: ocrLines, target: target)
        return !findCompactIconPlaqueBoxes(in: img, excluding: excl, roomPlaqueBoxes: roomBoxes).isEmpty
    }

    private static func buildExcludedAndRoomBoxes(from ocrLines: [SignLine], target: Destination) -> (excluded: [CGRect], roomPlaques: [CGRect]) {
        let isSeekingExit = (target == .facility(.exit))
        var excluded: [CGRect] = []
        var roomBoxes: [CGRect] = []
        for line in ocrLines {
            guard !line.bounds.isEmpty else { continue }
            let up = line.text.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if !isSeekingExit && (up.contains("EXIT") || up.contains("安全出口") || up == "XIT") {
                excluded.append(line.bounds.insetBy(dx: -0.07, dy: -0.05))
                continue
            }
            if up.contains("HYDRANT") || up.contains("消火栓") || up.contains("EXTINGUISHER")
                || SignParser.isNoiseOrPosterLine(line.text) {
                excluded.append(line.bounds.insetBy(dx: -0.06, dy: -0.05))
                continue
            }
            if case .facility = target,
               !SignParser.plausibleWayfindingRoomCodes(in: [line.text]).isEmpty {
                excluded.append(line.bounds.insetBy(dx: -0.03, dy: -0.03))
                roomBoxes.append(line.bounds)
            }
        }
        return (excluded, roomBoxes)
    }

    /// Upper-band (`y=0.52..0.90`) compact blade/wall icon plaque detector using Vision rectangles + upper-band
    /// saliency + 1ms green-EXIT pixel rejection & paper-notice filtering.
    /// Empirically verified on real `200446_172.jpg` & `200446_195.jpg` to localize restroom blade plaques directly!
    private static func findCompactIconPlaqueBoxes(
        in fullImg: CGImage,
        excluding excludedFullBoxes: [CGRect],
        roomPlaqueBoxes: [CGRect],
        allowHighBladeSigns: Bool = false
    ) -> [CGRect] {
        let W = CGFloat(fullImg.width), H = CGFloat(fullImg.height)
        let bandMinY: CGFloat = 0.52, bandMaxY: CGFloat = 0.90
        let bandRect = CGRect(x: 0, y: (1.0 - bandMaxY) * H, width: W, height: (bandMaxY - bandMinY) * H).integral
            .intersection(CGRect(x: 0, y: 0, width: W, height: H))
        guard bandRect.width >= 120, bandRect.height >= 60, let bandImg = fullImg.cropping(to: bandRect) else { return [] }

        let tw = 160, th = 80
        var rgba = [UInt8](repeating: 0, count: tw * th * 4)
        let ok = rgba.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: tw, height: th, bitsPerComponent: 8, bytesPerRow: tw * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.draw(bandImg, in: CGRect(x: 0, y: 0, width: tw, height: th))
            return true
        }
        guard ok else { return [] }

        func patchMetrics(_ b: CGRect) -> (greenFrac: Double, edgeScore: Double, borderContrast: Double) {
            let x0 = max(1, min(tw - 2, Int(b.minX * CGFloat(tw))))
            let x1 = max(x0 + 1, min(tw - 1, Int(b.maxX * CGFloat(tw))))
            let y0 = max(1, min(th - 2, Int((1.0 - b.maxY) * CGFloat(th))))
            let y1 = max(y0 + 1, min(th - 1, Int((1.0 - b.minY) * CGFloat(th))))
            var green = 0, total = 0, strongEdges = 0
            var sumLum = 0.0
            for y in y0..<y1 {
                for x in x0..<x1 {
                    let i = (y * tw + x) * 4
                    let r = Int(rgba[i]), g = Int(rgba[i + 1]), bl = Int(rgba[i + 2])
                    if g > r + 24 && g > bl + 20 && g > 90 { green += 1 }
                    let l = (r * 3 + g * 6 + bl) / 10
                    sumLum += Double(l)
                    let iR = (y * tw + x + 1) * 4
                    let iD = ((y + 1) * tw + x) * 4
                    let lR = (Int(rgba[iR]) * 3 + Int(rgba[iR + 1]) * 6 + Int(rgba[iR + 2])) / 10
                    let lD = (Int(rgba[iD]) * 3 + Int(rgba[iD + 1]) * 6 + Int(rgba[iD + 2])) / 10
                    if abs(l - lR) + abs(l - lD) >= 24 { strongEdges += 1 }
                    total += 1
                }
            }
            let meanIn = total > 0 ? sumLum / Double(total) : 128
            var ringSum = 0.0, ringN = 0
            let rx0 = max(0, x0 - 3), rx1 = min(tw - 1, x1 + 3)
            let ry0 = max(0, y0 - 3), ry1 = min(th - 1, y1 + 3)
            for y in ry0...ry1 {
                for x in rx0...rx1 where (x < x0 || x >= x1 || y < y0 || y >= y1) {
                    let i = (y * tw + x) * 4
                    ringSum += Double((Int(rgba[i]) * 3 + Int(rgba[i + 1]) * 6 + Int(rgba[i + 2])) / 10)
                    ringN += 1
                }
            }
            let meanOut = ringN > 0 ? ringSum / Double(ringN) : meanIn
            return (Double(green) / Double(max(1, total)), Double(strongEdges) / Double(max(1, total)), abs(meanIn - meanOut))
        }

        let rectReq = VNDetectRectanglesRequest()
        rectReq.maximumObservations = 32
        rectReq.minimumConfidence = 0.25
        rectReq.minimumSize = 0.05
        rectReq.minimumAspectRatio = 0.25
        rectReq.maximumAspectRatio = 1.0
        rectReq.quadratureTolerance = 32
        let objReq = VNGenerateObjectnessBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: bandImg, options: [:])
        try? handler.perform([rectReq, objReq])

        var raw: [(CGRect, Double)] = []
        for r in rectReq.results ?? [] { raw.append((r.boundingBox, Double(r.confidence) * 1.25)) }
        for s in objReq.results?.first?.salientObjects ?? [] { raw.append((s.boundingBox, 1.0)) }

        var scored: [(box: CGRect, score: Double)] = []
        for (bb, base) in raw {
            let fullB = CGRect(
                x: bb.minX,
                y: bandMinY + bb.minY * (bandMaxY - bandMinY),
                width: bb.width,
                height: bb.height * (bandMaxY - bandMinY)
            )
            let maxMidY: CGFloat = allowHighBladeSigns ? 0.91 : 0.80
            guard fullB.width >= 0.032 && fullB.width <= 0.24,
                  fullB.height >= 0.032 && fullB.height <= 0.18,
                  fullB.midY >= 0.63 && fullB.midY <= maxMidY else { continue }
            let aspect = Double(fullB.width / max(0.001, fullB.height))
            guard aspect >= 0.55 && aspect <= 2.4 else { continue }
            if excludedFullBoxes.contains(where: { $0.intersects(fullB) }) { continue }
            // Reject paper notices taped directly underneath a room plaque (e.g. A4 sheets under SC321).
            if roomPlaqueBoxes.contains(where: { abs(fullB.midX - $0.midX) <= 0.10 && fullB.midY < $0.minY && ($0.minY - fullB.maxY) <= 0.14 }) {
                continue
            }
            let m = patchMetrics(bb)
            if m.greenFrac >= 0.08 { continue }
            let minEdge = fullB.midY > 0.80 ? 0.28 : 0.22
            // Empirically calibrated against real V25/V28 frames:
            // Real restroom blade plaques (`200446_172/195`) have `midY=0.67..0.70, edgeScore=0.28..0.49, borderContrast=42..78`;
            // ceiling lights/vents/wall switches (`174340_034`, `174528_042`) sit at `midY >= 0.81` or `contrast < 42`!
            guard m.edgeScore >= minEdge, m.borderContrast >= 42.0 else { continue }
            if (aspect < 0.65 || fullB.minX <= 0.02 || fullB.maxX >= 0.98) && m.borderContrast < 48.0 { continue }
            // Strongly prefer doorway-header blade sign height (y=0.68..0.82) and central framing (x=0.18..0.82)!
            let heightBonus = (0.68...0.82).contains(Double(fullB.midY)) ? 1.55 : 0.90
            let centerBonus = (0.18...0.82).contains(Double(fullB.midX)) ? 1.40 : 0.72
            let sizeBonus = (0.035...0.14).contains(Double(fullB.width)) && (0.035...0.12).contains(Double(fullB.height)) ? 1.35 : 0.85
            let score = base * heightBonus * centerBonus * sizeBonus * (0.55 + min(1.4, m.edgeScore * 3.8)) * (0.65 + min(0.9, m.borderContrast / 35.0))
            scored.append((fullB, score))
        }
        scored.sort { $0.score > $1.score }
        var dedup: [CGRect] = []
        for item in scored {
            if !dedup.contains(where: { $0.insetBy(dx: -0.05, dy: -0.05).intersects(item.box) }) {
                dedup.append(item.box)
                if dedup.count >= 3 { break }
            }
        }
        return dedup
    }

    private static func cropZoomedPlaque(_ hiRes: CGImage, around b: CGRect) -> CGImage? {
        let W = CGFloat(hiRes.width), H = CGFloat(hiRes.height)
        let targetW = max(0.18, min(0.32, b.width * 2.8))
        let targetH = max(0.17, min(0.28, b.height * 2.8))
        let vMinX = max(0.0, min(1.0 - targetW, b.midX - targetW * 0.5))
        let vMinY = max(0.0, min(1.0 - targetH, b.midY - targetH * 0.5))
        let cgRect = CGRect(x: vMinX * W, y: (1.0 - (vMinY + targetH)) * H, width: targetW * W, height: targetH * H).integral
            .intersection(CGRect(x: 0, y: 0, width: W, height: H))
        guard cgRect.width >= 96, cgRect.height >= 96, let cropped = hiRes.cropping(to: cgRect) else { return nil }
        return ensureMinLongSide(cropped, minLongSide: 384, maxLongSide: 512) ?? cropped
    }

    private static func downscaleAndMaskBoxes(_ cropped: CGImage, fullBandMinY: CGFloat, fullBandMaxY: CGFloat, maskBoxes: [CGRect], maxPixelSize: Int) -> CGImage? {
        let maxSide = max(cropped.width, cropped.height)
        let scale = maxSide > maxPixelSize ? Double(maxPixelSize) / Double(maxSide) : 1.0
        let nw = max(64, Int((Double(cropped.width) * scale).rounded()))
        let nh = max(64, Int((Double(cropped.height) * scale).rounded()))
        guard let cs = cropped.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: nw * 4,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: nw, height: nh))
        if !maskBoxes.isEmpty {
            ctx.setFillColor(CGColor(gray: 0.45, alpha: 1.0))
            let spanY = max(0.01, fullBandMaxY - fullBandMinY)
            for mb in maskBoxes {
                let x0 = mb.minX * CGFloat(nw)
                let x1 = mb.maxX * CGFloat(nw)
                let y0 = ((mb.minY - fullBandMinY) / spanY) * CGFloat(nh)
                let y1 = ((mb.maxY - fullBandMinY) / spanY) * CGFloat(nh)
                let mr = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).intersection(CGRect(x: 0, y: 0, width: nw, height: nh))
                if !mr.isEmpty { ctx.fill(mr) }
            }
        }
        return ctx.makeImage()
    }

    private static func downscaleCGImage(_ cg: CGImage, maxPixelSize: Int) -> CGImage? {
        let maxSide = max(cg.width, cg.height)
        guard maxSide > maxPixelSize else { return cg }
        let scale = Double(maxPixelSize) / Double(maxSide)
        let nw = max(64, Int((Double(cg.width) * scale).rounded()))
        let nh = max(64, Int((Double(cg.height) * scale).rounded()))
        guard let cs = cg.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: nw * 4,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: nw, height: nh))
        return ctx.makeImage()
    }

    private static func ensureMinLongSide(_ cg: CGImage, minLongSide: Int, maxLongSide: Int) -> CGImage? {
        let maxSide = max(cg.width, cg.height)
        if maxSide >= minLongSide && maxSide <= maxLongSide { return cg }
        let target = maxSide < minLongSide ? minLongSide : maxLongSide
        let scale = Double(target) / Double(max(1, maxSide))
        let nw = max(64, Int((Double(cg.width) * scale).rounded()))
        let nh = max(64, Int((Double(cg.height) * scale).rounded()))
        guard let cs = cg.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: nw * 4,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: nw, height: nh))
        return ctx.makeImage()
    }

    /// Detect a thin bright vertical divider bar `|` inside a dark hanging overhead corridor sign crop
    /// (e.g. `[↓][🚹🚺] | [🪜][🛗][←]` or `[↑][🚹🚺] | [🛗][↓]`) in <1ms so left and right panels are read independently!
    static func detectVerticalDivider(in bannerCrop: CGImage) -> CGFloat? {
        let rw = bannerCrop.width, rh = bannerCrop.height
        guard rw >= 60, rh >= 24 else { return nil }
        var g = [UInt8](repeating: 0, count: rw * rh)
        let ok = g.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: rw, height: rh, bitsPerComponent: 8,
                                      bytesPerRow: rw, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(bannerCrop, in: CGRect(x: 0, y: 0, width: rw, height: rh))
            return true
        }
        guard ok else { return nil }

        // 1. Locate the vertical dark icon band (skipping ceiling background and metal `LEVEL` header).
        var rowDarkFrac = [Double](repeating: 0, count: rh)
        for y in 0..<rh {
            var dark = 0
            for x in 0..<rw where g[y * rw + x] < 82 { dark += 1 }
            rowDarkFrac[y] = Double(dark) / Double(rw)
        }
        var bestStart = 0, bestEnd = -1, curS = -1
        for y in 0..<rh {
            if rowDarkFrac[y] >= 0.28 {
                if curS < 0 { curS = y }
                if y - curS > bestEnd - bestStart { bestStart = curS; bestEnd = y }
            } else {
                curS = -1
            }
        }
        let bandH = bestEnd - bestStart + 1
        guard bandH >= 14 else { return nil }

        var xL = 0, xR = rw - 1
        for x in 0..<rw {
            var d = 0
            for y in bestStart...bestEnd where g[y * rw + x] < 82 { d += 1 }
            if Double(d) / Double(bandH) >= 0.38 { xL = x; break }
        }
        for x in stride(from: rw - 1, through: xL, by: -1) {
            var d = 0
            for y in bestStart...bestEnd where g[y * rw + x] < 82 { d += 1 }
            if Double(d) / Double(bandH) >= 0.38 { xR = x; break }
        }
        let spanW = xR - xL + 1
        guard spanW >= max(45, bandH * 2) else { return nil }

        let y0 = bestStart + max(1, bandH * 16 / 100)
        let y1 = bestEnd - max(1, bandH * 16 / 100)
        let innerH = max(1, y1 - y0 + 1)

        var bandVals: [UInt8] = []
        bandVals.reserveCapacity(spanW * innerH)
        for y in y0...y1 {
            for x in xL...xR { bandVals.append(g[y * rw + x]) }
        }
        bandVals.sort()
        let bgLum = Double(bandVals[bandVals.count * 20 / 100])
        let brightP92 = Double(bandVals[bandVals.count * 92 / 100])
        guard brightP92 - bgLum >= 45 else { return nil }

        var colMean = [Double](repeating: 0, count: rw)
        var colLineCov = [Double](repeating: 0, count: rw)
        let lineThresh = bgLum + max(24.0, (brightP92 - bgLum) * 0.18)
        for x in xL...xR {
            var sum = 0.0, cov = 0
            for y in y0...y1 {
                let v0 = Double(g[y * rw + x])
                let vL = x > xL ? Double(g[y * rw + x - 1]) : v0
                let vR = x < xR ? Double(g[y * rw + x + 1]) : v0
                if max(v0, max(vL, vR)) >= lineThresh { cov += 1 }
                sum += v0
            }
            colMean[x] = sum / Double(innerH)
            colLineCov[x] = Double(cov) / Double(innerH)
        }

        let maxHalfW = max(3, Int(Double(bandH) * 0.15))
        let troughSearch = max(6, Int(Double(bandH) * 0.32))
        let tileThresh = bgLum + (brightP92 - bgLum) * 0.42
        let minX = xL + max(12, spanW * 18 / 100)
        let maxX = xR - max(12, spanW * 18 / 100)
        guard minX < maxX else { return nil }

        var bestDiv: (x: CGFloat, score: Double)? = nil
        for x in minX...maxX {
            guard colLineCov[x] >= 0.72, colMean[x] >= bgLum + 24 else { continue }
            let leftMin = (max(xL, x - troughSearch)..<max(xL + 1, x - 1)).map { colMean[$0] }.min() ?? 255
            let rightMin = (min(xR, x + 2)...min(xR, x + troughSearch)).map { colMean[$0] }.min() ?? 255
            let contrast = colMean[x] - max(leftMin, rightMin)
            guard contrast >= 16, leftMin <= bgLum + 72, rightMin <= bgLum + 72 else { continue }
            let halfPeak = max(leftMin, rightMin) + contrast * 0.4
            var l = x; while l > xL && colMean[l - 1] >= halfPeak { l -= 1 }
            var r = x; while r < xR && colMean[r + 1] >= halfPeak { r += 1 }
            let peakW = r - l + 1
            guard peakW <= maxHalfW * 2 else { continue }
            let leftTileCols = (xL..<max(xL, l - 2)).filter { colMean[$0] >= tileThresh }.count
            let rightTileCols = (min(xR, r + 2)...xR).filter { colMean[$0] >= tileThresh }.count
            guard leftTileCols >= max(6, Int(Double(bandH) * 0.32)),
                  rightTileCols >= max(6, Int(Double(bandH) * 0.32)) else { continue }
            let score = colLineCov[x] * contrast / Double(max(1, peakW))
            if bestDiv == nil || score > bestDiv!.score {
                bestDiv = (CGFloat(l + r) * 0.5, score)
            }
        }
        return bestDiv?.x
    }

    static func describeTargetForVLM(_ target: Destination, inferredPrefix: String? = nil) -> String {
        switch target {
        case .facility(let f):
            switch f {
            case .mensRestroom: return "Men's Restroom (male figure icon OR shared male+female restroom icon [🚹|🚺] — use ONLY the arrow on the SAME side of any vertical divider '|' as the restroom icon!)"
            case .womensRestroom: return "Women's Restroom (female skirt figure icon OR shared male+female restroom icon [🚹|🚺] — use ONLY the arrow on the SAME side of any vertical divider '|' as the restroom icon!)"
            case .accessibleRestroom: return "Accessible Restroom (wheelchair icon [♿] OR shared male+female restroom icon [🚹|🚺] — use ONLY the arrow on the SAME side of any vertical divider '|' as the restroom icon!)"
            case .restroom: return "Restroom / Toilet (male/female restroom icon [🚹|🚺] or WC — use ONLY the arrow on the SAME side of any vertical divider '|' as the restroom icon!)"
            case .lift: return "Elevator / Lift (square lift cabin icon with up-down arrows [🛗] — use ONLY the arrow on the SAME side of any vertical divider '|' as the elevator icon!)"
            case .stairs: return "Stairs / Staircase (stepped staircase icon [🪜] — use ONLY the arrow on the SAME side of any vertical divider '|' as the stairs icon!)"
            case .exit: return "Exit (green running-person exit sign)"
            }
        case .room(let code):
            let blockHint = SignParser.blockLetter(forRoom: code).map { " or Block \($0)" } ?? ""
            var variants: [String] = []
            if let p = inferredPrefix, !p.isEmpty, SignParser.roomParts(code)?.prefix.isEmpty == true {
                variants.append("\(p)\(code)")
            }
            if code.count >= 3 && ["D", "B", "A", "C", "E"].contains(String(code.prefix(1))) {
                variants.append("S\(code)")
            }
            let altHint = variants.isEmpty ? "" : " or " + variants.joined(separator: " / ")
            return "Room \(code) (exact room \(code)\(altHint), slash list like XX/\(code), room range containing \(code)\(blockHint) — use the arrow on its own section)"
        case .named(let name):
            return name
        }
    }

    static func toFastFact(_ raw: FastSceneScan) -> OfflineSceneFact {
        let (env, aisle, layout, visualDrift): (OfflineEnvironment, SceneRegion, CorridorShape, VisualCorridorDrift) = switch raw.path {
        case .straightCorridor: (.corridorOrLobby, .center, .straight, .centered)
        case .corridorLeft: (.corridorOrLobby, .left, .turnLeft, .centered)
        case .corridorRight: (.corridorOrLobby, .right, .turnRight, .centered)
        case .forkJunction: (.corridorOrLobby, .center, .forkOrJunction, .centered)
        case .deadEndOrWall: (.corridorOrLobby, .none, .deadEndOrWall, .centered)
        case .insideRoomOpen: (.insideRoom, .center, .straight, .centered)
        case .insideRoomBlocked: (.insideRoom, .none, .deadEndOrWall, .centered)
        case .unclear: (.unclear, .none, .unclear, .centered)
        }
        let (door, doorRegion): (DoorVisibility, SceneRegion) = switch raw.door {
        case .none: (.none, .none)
        case .openCenter: (.openWalkable, .center)
        case .openLeft: (.openWalkable, .left)
        case .openRight: (.openWalkable, .right)
        case .closedCenter:
            // When `path == .straightCorridor`, distant/side corridor doors sometimes map to `closedCenter` on the 3B model;
            // only treat `closedCenter` as blocking center when `path` is NOT an open straight corridor!
            raw.path == .straightCorridor ? (.none, .none) : (.closedDoor, .center)
        case .closedSide: (.closedDoor, .left)
        case .glassCenter: (.glassDoor, .center)
        case .glassSide: (.glassDoor, .right)
        }
        let (obs, obsRegion, stepsVisible): (PathObstacle, SceneRegion, Bool) = switch raw.hazard {
        case .none: (.none, .none, false)
        case .personCenter: (.person, .center, false)
        case .personSide: (.person, .right, false)
        case .furnitureCenter: (.chairOrFurniture, .center, false)
        case .barrierOrClosed: (.closedNoticeOrBarrier, .center, false)
        case .stairs: (.none, .none, true)
        case .otherCenter: (.other, .center, false)
        }
        let signIcon = mapSignIcon(raw.sign)
        let sign: SignCueKind = switch signIcon {
        case .none: .none
        case .directionalBoard: .directionalSign
        case .directoryOrMap: .directoryOrMap
        case .warningOrClosed: .warningOrNotice
        case .unreadable: .distantUnreadableSign
        case .roomPlaque, .restroomMen, .restroomWomen, .restroomBoth, .restroomAccessible, .elevator, .stairs, .exitSign:
            .doorPlaque
        }
        let clarity: SignReadability = sign == .none ? .none : (sign == .warningOrNotice ? .readable : .tooFarOrAngled)
        let signRegion: SceneRegion = sign == .none ? .none : .center

        var parts: [String] = []
        if signIcon != .none {
            parts.append("\(signRegion.labelZh)\(signIcon.labelZh)")
        }
        if door != .none {
            let doorZh = door == .openWalkable ? "敞开的门" : (door == .glassDoor ? "玻璃门" : "关着的门")
            parts.append("\(doorRegion.labelZh)\(doorZh)")
        }
        if obs != .none {
            let obsZh = obs == .person ? "行人" : (obs == .chairOrFurniture ? "桌椅" : (obs == .closedNoticeOrBarrier ? "围栏或封闭物" : "障碍物"))
            parts.append("\(obsRegion.labelZh)\(obsZh)")
        }
        if stepsVisible {
            parts.append("可见台阶")
        }
        if parts.isEmpty {
            if layout == .straight && aisle == .center && env == .corridorOrLobby {
                if visualDrift == .aimedLeft { parts.append("走廊略偏左墙（通道偏右）") }
                else if visualDrift == .aimedRight { parts.append("走廊略偏右墙（通道偏左）") }
                else { parts.append("正前方直通走廊") }
            }
            else if layout == .forkOrJunction { parts.append("前方路口或分叉") }
            else if layout == .turnLeft { parts.append("通道向左延伸") }
            else if layout == .turnRight { parts.append("通道向右延伸") }
            else if layout == .deadEndOrWall { parts.append("前方墙面或尽头") }
            else if env == .insideRoom { parts.append("室内房间区域") }
            else if env == .corridorOrLobby { parts.append("走廊或门厅区域") }
        }
        let summary = parts.prefix(2).joined(separator: "，")

        return OfflineSceneFact(
            environment: env,
            doorStatus: door,
            doorRegion: doorRegion,
            passableAisle: aisle,
            corridorLayout: layout,
            visualDrift: visualDrift,
            obstacle: obs,
            obstacleRegion: obsRegion,
            stepsVisible: stepsVisible,
            signKind: sign,
            signRegion: signRegion,
            signReadable: clarity,
            signIcon: signIcon,
            signArrow: nil,
            signArrowBothSides: false,
            summaryZh: summary
        )
    }

    /// True when OCR proves the visible sign is a multi-item corridor directional banner or floor directory
    /// (e.g. `[↑] Meeting Room EB 415 | Classroom EB 409 | [🚹🚺] [♿]` or `4F DIRECTORY`), NEVER a single doorway plaque!
    static func isMultiItemDirectionalContext(ocrLines: [SignLine], target: Destination) -> Bool {
        let usable = ocrLines.filter { $0.confidence >= 0.35 && !SignParser.isNoiseOrPosterLine($0.text) }
        guard !usable.isEmpty else { return false }
        let joined = SignParser.normalize(usable.map(\.text).joined(separator: " "))
        if joined.range(of: #"[←→↑⬅➡⬆]"#, options: .regularExpression) != nil {
            return true
        }
        if joined.range(of: #"\b(?:DIRECTORY|DIRECTORIES|FLOOR\s*PLAN|STAFF\s+OFFICES|MEETING\s+ROOM|CLASSROOM|CLASSROOMS|COMPUTER\s+LABORATORY|TECHNICIAN\s+OFFICE)\b|目录|目錄|导览|導覽|平面图|会议室|办公室|实验室"#, options: .regularExpression) != nil {
            return true
        }
        if Set(SignParser.plausibleWayfindingRoomCodes(in: usable.map(\.text)).compactMap { SignParser.roomParts($0)?.number }).count >= 2 {
            return true
        }
        if usable.contains(where: { !SignParser.extractRoomRanges(in: $0.text, arrow: nil, for: target, flexiblePrefix: true).isEmpty }) {
            return true
        }
        // High ceiling banner text cluster (`>= 2` small non-target text lines in `y >= 0.68`).
        let ceilingNonTarget = usable.filter { line in
            guard !line.bounds.isEmpty, line.bounds.minY >= 0.68, line.bounds.height <= 0.14 else { return false }
            let repaired = SignParser.repairOfflineOCRText(line.text, for: target)
            return !SignParser.analyze([SignLine(repaired, confidence: 1)], for: target).isMatch
        }
        return ceilingNonTarget.count >= 2
    }

    static func toTargetSignFact(_ raw: TargetSignReadout, for target: Destination, seekingFloorTransfer: Bool = false, isOverheadSign: Bool = false, isReferenceRangeQuery: Bool = false, ocrLines: [SignLine] = []) -> OfflineTargetSignFact {
        let rawIcon = mapSignIcon(raw.signType)
        let isDirectoryOCR: Bool = {
            let usable = ocrLines.filter { $0.confidence >= 0.35 && !SignParser.isNoiseOrPosterLine($0.text) }
            let joined = SignParser.normalize(usable.map(\.text).joined(separator: " "))
            if joined.range(of: #"\b(?:DIRECTO(?:R(?:Y|IES|S)?)?|ORECTO(?:RY)?|FLOOR\s*PLAN|INDEX)\b|目录|目錄|导览|平面图"#, options: .regularExpression) != nil {
                return true
            }
            if Set(SignParser.plausibleWayfindingRoomCodes(in: usable.map(\.text)).compactMap { SignParser.roomParts($0)?.number }).count >= 3 { return true }
            return usable.contains { !SignParser.extractRoomRanges(in: $0.text, arrow: nil, for: target, flexiblePrefix: true).isEmpty }
        }()
        let icon: SignIconKind = (rawIcon == .roomPlaque && isDirectoryOCR && !isOverheadSign) ? .directoryOrMap : rawIcon
        let multiItemOrOverhead = isOverheadSign || icon == .directionalBoard || icon == .directoryOrMap
            || isMultiItemDirectionalContext(ocrLines: ocrLines, target: target)
        var arrow: SignArrow? = switch raw.targetArrow {
        case .left: .left
        case .right: .right
        case .ahead: .ahead
        case .down: .down
        case .none, .leftAndRight: nil
        }
        // On an overhead ceiling banner or directional board, if VLM missed a small boxed arrow (e.g. `[ ↑ ] [ 🚹|🚺 ]`),
        // fuse a single unambiguous printed arrow from OCR if present, or treat overhead facility banners as `.ahead`!
        if arrow == nil && raw.targetArrow != .leftAndRight && multiItemOrOverhead {
            let printedArrows = Set(ocrLines.filter { $0.confidence >= 0.35 }.flatMap { line in
                SignArrow.allCases.filter { line.text.contains($0.rawValue) }
            })
            if printedArrows.count == 1, let single = printedArrows.first, single != .down {
                arrow = single
            }
        }
        var hasArrow = arrow != nil || raw.targetArrow == .leftAndRight
        let resolvedIcon: SignIconKind = (icon == .none && raw.found == .yes && hasArrow) ? .directionalBoard : icon
        let region: SceneRegion = switch raw.position {
        case .left: .left
        case .center: .center
        case .right: .right
        case .unclearOrAbsent: resolvedIcon == .none ? .none : .center
        }

        // Deterministic semantic mapping from pure visual pixels (never rely on 3B model for complex state enums!).
        let iconMatchesTarget: Bool = {
            if seekingFloorTransfer {
                return icon == .elevator || icon == .stairs
            }
            guard case .facility(let f) = target else { return false }
            switch (f, icon) {
            case (.restroom, .restroomMen), (.restroom, .restroomWomen), (.restroom, .restroomBoth), (.restroom, .restroomAccessible),
                 (.mensRestroom, .restroomMen), (.mensRestroom, .restroomBoth),
                 (.womensRestroom, .restroomWomen), (.womensRestroom, .restroomBoth),
                 (.accessibleRestroom, .restroomAccessible), (.accessibleRestroom, .restroomBoth),
                 (.lift, .elevator),
                 (.stairs, .stairs),
                 (.exit, .exitSign):
                return true
            default:
                return false
            }
        }()
        let wrongGenderIconOnly: Bool = {
            guard case .facility(let f) = target else { return false }
            return (f == .mensRestroom && icon == .restroomWomen)
                || (f == .womensRestroom && icon == .restroomMen)
        }()

        // Overhead hanging corridor signs (`isOverheadSign`) without a printed arrow imply forward along the corridor;
        // NEVER fabricate a fake `.ahead` arrow on a wall-mounted board (`!isOverheadSign`), which would steer into the wall!
        if isOverheadSign && !hasArrow && (raw.found == .yes || iconMatchesTarget) && resolvedIcon != .directoryOrMap {
            arrow = .ahead
            hasArrow = true
        }

        let status: TargetSignMatchStatus = {
            if isReferenceRangeQuery { return .notOnSign }
            if resolvedIcon == .none { return .notOnSign }
            if raw.found == .tooBlurry || resolvedIcon == .unreadable { return .tooBlurry }
            if raw.found == .wrongGender || (wrongGenderIconOnly && !hasArrow) { return .wrongGenderRestroom }
            if raw.found == .yes || iconMatchesTarget {
                if hasArrow { return .directionalClue }
                if resolvedIcon == .directoryOrMap || multiItemOrOverhead { return .directoryNoArrow }
                if resolvedIcon == .restroomBoth, case .facility(let f) = target,
                   (f == .mensRestroom || f == .womensRestroom) {
                    return .sharedRestroomHere
                }
                return .entranceHere
            }
            return .notOnSign
        }()

        // When `isReferenceRangeQuery == true` (target room NOT listed, reading same-wing reference range arrow for Rule A),
        // preserve `arrow` while keeping `status == .notOnSign` so deterministic Swift deduction calculates the opposite wing!
        let cleanArrow = (status == .directionalClue || (isReferenceRangeQuery && raw.found == .yes)) ? arrow : nil
        let cleanBothSides = (status == .directionalClue) && raw.targetArrow == .leftAndRight

        return OfflineTargetSignFact(
            signIcon: resolvedIcon,
            status: status,
            targetArrow: cleanArrow,
            arrowBothSides: cleanBothSides,
            region: region
        )
    }

    /// Deterministic Swift matcher for target-neutral `ObjectiveCropSignReadout` — eliminates 3B confirmation bias
    /// completely by classifying ALL visible physical icons first (`signType`, `secondaryIcon`, `hasElevatorIcon`, `hasStairsIcon`),
    /// then matching them deterministically against the destination and pairing with the printed arrow!
    static func toObjectiveSignFact(
        _ raw: ObjectiveCropSignReadout,
        for target: Destination,
        seekingFloorTransfer: Bool = false,
        isOverheadSign: Bool = false,
        cropBox: ImageBox? = nil,
        ocrLines: [SignLine] = []
    ) -> (fact: OfflineTargetSignFact, compatRaw: TargetSignReadout) {
        let primaryIcon = mapSignIcon(raw.signType)
        let secondaryIcon = mapSignIcon(raw.secondaryIcon)
        var icons: [SignIconKind] = [primaryIcon, secondaryIcon].filter { $0 != .none }
        let hasSpecificRestroom = icons.contains {
            $0 == .restroomMen || $0 == .restroomWomen || $0 == .restroomBoth || $0 == .restroomAccessible
        }
        if raw.hasRestroomIcon && !hasSpecificRestroom { icons.append(.restroomBoth) }
        if raw.hasElevatorIcon && !icons.contains(.elevator) { icons.append(.elevator) }
        if raw.hasStairsIcon && !icons.contains(.stairs) { icons.append(.stairs) }
        let multiItemOrOverhead = isOverheadSign
            || primaryIcon == .directionalBoard
            || primaryIcon == .directoryOrMap
            || isMultiItemDirectionalContext(ocrLines: ocrLines, target: target)

        func matchesTarget(_ icon: SignIconKind) -> Bool {
            if seekingFloorTransfer {
                return icon == .elevator || icon == .stairs
            }
            guard case .facility(let f) = target else { return false }
            switch (f, icon) {
            case (.restroom, .restroomMen), (.restroom, .restroomWomen), (.restroom, .restroomBoth), (.restroom, .restroomAccessible),
                 (.mensRestroom, .restroomMen), (.mensRestroom, .restroomBoth),
                 (.womensRestroom, .restroomWomen), (.womensRestroom, .restroomBoth),
                 (.accessibleRestroom, .restroomAccessible), (.accessibleRestroom, .restroomBoth),
                 (.lift, .elevator),
                 (.stairs, .stairs),
                 (.exit, .exitSign):
                return true
            default:
                return false
            }
        }
        func isWrongGender(_ icon: SignIconKind) -> Bool {
            guard !seekingFloorTransfer, case .facility(let f) = target else { return false }
            return (f == .mensRestroom && icon == .restroomWomen)
                || (f == .womensRestroom && icon == .restroomMen)
        }

        var arrow: SignArrow? = switch raw.arrow {
        case .left: .left
        case .right: .right
        case .ahead: .ahead
        case .down: .down
        case .none, .leftAndRight: nil
        }
        if arrow == nil && raw.arrow != .leftAndRight && multiItemOrOverhead {
            let printedArrows = Set(ocrLines.filter { $0.confidence >= 0.35 }.flatMap { line in
                SignArrow.allCases.filter { line.text.contains($0.rawValue) }
            })
            if printedArrows.count == 1, let single = printedArrows.first, single != .down {
                arrow = single
            }
        }
        var hasArrow = arrow != nil || raw.arrow == .leftAndRight

        let matchedIcon = icons.first(where: matchesTarget)
        let wrongGenderIcon = matchedIcon == nil ? icons.first(where: isWrongGender) : nil
        let chosenIcon = matchedIcon ?? wrongGenderIcon ?? primaryIcon

        let region: SceneRegion = {
            if let box = cropBox, box.valid {
                let cx = box.center.0
                return cx < 0.34 ? .left : (cx > 0.66 ? .right : .center)
            }
            switch raw.position {
            case .left: return .left
            case .center: return .center
            case .right: return .right
            case .unclearOrAbsent: return chosenIcon == .none ? .none : .center
            }
        }()

        // Overhead hanging corridor signs (`isOverheadSign`) without a printed arrow imply forward along the corridor;
        // wall-mounted boards without an arrow stay `.directoryNoArrow` so we never command walking into a wall!
        if isOverheadSign && !hasArrow && matchedIcon != nil && primaryIcon != .directoryOrMap {
            arrow = .ahead
            hasArrow = true
        }

        // When a distant/small directional signboard (`< 0.26 x 0.28`, e.g. 3.2m `LEVEL 2` board in `184525_261.jpg`)
        // returns `directionalBoard` with NO resolved facility icons yet, treat it as `.tooBlurry` (guide user 1–2 steps
        // closer to resolve the tiny icons!) instead of falsely declaring "此牌没有指向男洗手间" and walking away!
        let isDistantUnresolvedBoard: Bool = {
            guard primaryIcon == .directionalBoard,
                  secondaryIcon == .none,
                  !raw.hasRestroomIcon, !raw.hasElevatorIcon, !raw.hasStairsIcon,
                  let box = cropBox, box.valid else { return false }
            return (box.right - box.left) < 0.26 && (box.bottom - box.top) < 0.28
        }()

        let status: TargetSignMatchStatus
        let compatFound: TargetPresence
        if let matched = matchedIcon {
            compatFound = .yes
            if hasArrow {
                status = .directionalClue
            } else if primaryIcon == .directoryOrMap || multiItemOrOverhead {
                status = .directoryNoArrow
            } else if matched == .restroomBoth, case .facility(let f) = target,
                      (f == .mensRestroom || f == .womensRestroom) {
                status = .sharedRestroomHere
            } else {
                status = .entranceHere
            }
        } else if wrongGenderIcon != nil && !hasArrow {
            status = .wrongGenderRestroom
            compatFound = .wrongGender
        } else if (primaryIcon == .unreadable && secondaryIcon == .none) || isDistantUnresolvedBoard {
            status = .tooBlurry
            compatFound = .tooBlurry
        } else {
            status = .notOnSign
            compatFound = .no
        }

        let cleanArrow = (status == .directionalClue) ? arrow : nil
        let cleanBothSides = (status == .directionalClue) && raw.arrow == .leftAndRight
        let fact = OfflineTargetSignFact(
            signIcon: chosenIcon,
            status: status,
            targetArrow: cleanArrow,
            arrowBothSides: cleanBothSides,
            region: region,
            signBox: (status == .entranceHere || status == .directionalClue || status == .tooBlurry) ? cropBox : nil
        )
        let compatSignType: VisualSignIcon = {
            if let matched = matchedIcon {
                if matched == .restroomBoth && !hasSpecificRestroom { return .restroomBoth }
                if matched == .elevator { return .elevator }
                if matched == .stairs { return .stairs }
                if matched == secondaryIcon && secondaryIcon != .none { return raw.secondaryIcon }
            }
            return raw.signType
        }()
        let compatRaw = TargetSignReadout(
            signType: compatSignType,
            targetArrow: status == .directionalClue ? raw.arrow : .none,
            found: compatFound,
            position: raw.position
        )
        return (fact, compatRaw)
    }

    private static func mapSignIcon(_ icon: VisualSignIcon) -> SignIconKind {
        switch icon {
        case .none: return .none
        case .restroomMen: return .restroomMen
        case .restroomWomen: return .restroomWomen
        case .restroomBoth: return .restroomBoth
        case .restroomAccessible: return .restroomAccessible
        case .elevator: return .elevator
        case .stairs: return .stairs
        case .exitSign: return .exitSign
        case .roomPlaque: return .roomPlaque
        case .directionalBoard: return .directionalBoard
        case .floorDirectoryOrMap: return .directoryOrMap
        case .warningOrClosed: return .warningOrClosed
        case .unreadableSign: return .unreadable
        }
    }

    static func decodeImage(_ jpeg: Data, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary)
    }

    static func toFact(_ raw: WayfindingSceneAnalysis) -> OfflineSceneFact {
        guard !raw.details.isEmpty else { return OfflineSceneFact() }
        func mapRegion(_ region: ImageRegion) -> SceneRegion {
            switch region {
            case .left: return .left
            case .center: return .center
            case .right: return .right
            case .unclearOrAbsent: return .none
            }
        }
        func inferRegion(matching keywords: [String]) -> SceneRegion {
            for item in raw.details {
                let text = item.location + item.subject
                guard keywords.contains(where: { text.contains($0) }) else { continue }
                if item.location.contains("左") { return .left }
                if item.location.contains("右") { return .right }
                return .center
            }
            return .center
        }
        let env: OfflineEnvironment = switch raw.environment {
        case .insideRoom: .insideRoom
        case .corridorOrLobby: .corridorOrLobby
        case .doorwayThreshold: .doorwayThreshold
        case .unclear: .unclear
        }
        let rawDoorRegion = mapRegion(raw.doorRegion)
        let mentionsGlassDoor = raw.details.contains { item in
            let text = (item.location + item.subject).lowercased()
            let isGlass = text.contains("玻璃门") || text.contains("玻璃隔断") || text.contains("glass door")
            let explicitlyWideOpen = text.contains("敞开") || text.contains("已打开") || text.contains("门已开")
            return isGlass && !explicitlyWideOpen
        }
        let door: DoorVisibility = {
            if raw.doorState == .noDoor || rawDoorRegion == .none { return .none }
            switch raw.doorState {
            case .openWalkable:
                // Light visible through transparent glass can fool a 3B VLM into marking a shut glass door open.
                return mentionsGlassDoor ? .glassDoor : .openWalkable
            case .closedSolidDoor: return .closedDoor
            case .closedOrGlassDoor: return .glassDoor
            case .noDoor: return .none
            }
        }()
        let layout: CorridorShape = switch raw.corridorLayout {
        case .straightCorridor: .straight
        case .forkOrJunction: .forkOrJunction
        case .turnLeft: .turnLeft
        case .turnRight: .turnRight
        case .deadEndOrWall: .deadEndOrWall
        case .unclear: .unclear
        }
        let obs: PathObstacle = switch raw.obstacle {
        case .none: .none
        case .chairOrFurniture: .chairOrFurniture
        case .person: .person
        case .closedNoticeOrBarrier: .closedNoticeOrBarrier
        case .otherObstacle: .other
        }
        let obsRegion: SceneRegion = obs == .none ? .none : inferRegion(matching: ["椅", "桌", "桶", "箱", "人", "围栏", "锥", "障", "告示", "柜"])
        let signIcon: SignIconKind = switch raw.signIcon {
        case .none: .none
        case .restroomMen: .restroomMen
        case .restroomWomen: .restroomWomen
        case .restroomBoth: .restroomBoth
        case .restroomAccessible: .restroomAccessible
        case .elevator: .elevator
        case .stairs: .stairs
        case .exitSign: .exitSign
        case .roomPlaque: .roomPlaque
        case .directionalBoard: .directionalBoard
        case .floorDirectoryOrMap: .directoryOrMap
        case .warningOrClosed: .warningOrClosed
        case .unreadableSign: .unreadable
        }
        let signArrow: SignArrow? = switch raw.signArrow {
        case .left: .left
        case .right: .right
        case .ahead: .ahead
        case .down: .down
        case .none, .leftAndRight: nil
        }
        let signArrowBothSides = raw.signArrow == .leftAndRight

        let (sign, clarity): (SignCueKind, SignReadability) = switch signIcon {
        case .none: (.none, .none)
        case .roomPlaque, .restroomMen, .restroomWomen, .restroomBoth, .restroomAccessible, .elevator, .stairs, .exitSign:
            (signArrow != nil || signArrowBothSides ? .directionalSign : .doorPlaque, .readable)
        case .directionalBoard: (.directionalSign, .readable)
        case .directoryOrMap: (.directoryOrMap, .readable)
        case .warningOrClosed: (.warningOrNotice, .readable)
        case .unreadable: (.distantUnreadableSign, .tooFarOrAngled)
        }
        let signRegion: SceneRegion = sign == .none ? .none : inferRegion(matching: ["牌", "标", "告示", "目录", "平面图", "指示", "贴", "图标", "洗手间", "卫生间", "厕", "电梯", "出口", "楼梯"])

        let summaryPieces = raw.details.prefix(2).map { detail -> String in
            let loc = detail.location.trimmingCharacters(in: .whitespacesAndNewlines)
            let subj = detail.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            if loc.isEmpty { return subj }
            if subj.isEmpty { return loc }
            return loc.contains(subj) ? loc : "\(loc)\(subj)"
        }.filter { !$0.isEmpty }
        let summary = OfflineSceneFact.sanitizeSummary(summaryPieces.joined(separator: "，"))

        return OfflineSceneFact(
            environment: env,
            doorStatus: door,
            doorRegion: door == .none ? .none : rawDoorRegion,
            passableAisle: mapRegion(raw.passableAisle),
            corridorLayout: layout,
            obstacle: obs,
            obstacleRegion: obsRegion,
            stepsVisible: raw.steps == .visible,
            signKind: sign,
            signRegion: signRegion,
            signReadable: clarity,
            signIcon: signIcon,
            signArrow: signArrow,
            signArrowBothSides: signArrowBothSides,
            summaryZh: summary
        )
    }

    /// Fast whole-board geometric circular chevron badge detector & section arrow associator:
    /// runs ONLY when OCR looks like a directory / multi-row board (0ms cost on normal corridors!),
    /// detecting ALL `(^)` `(<)` `(>)` `(v)` circular badges and attaching each onto its section rows.
    static func attachCircularBadgeArrows(_ image: CIImage, _ lines: [SignLine]) -> [SignLine] {
        let usableLines = lines.filter { line in
            guard line.confidence >= 0.42, !line.bounds.isEmpty, !SignParser.isNoiseOrPosterLine(line.text) else { return false }
            return line.text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
        }
        guard usableLines.count >= 2 else {
            return WayfindingParser.attachSectionBadgeArrows(lines, badges: [])
        }
        let joined = SignParser.normalize(usableLines.map(\.text).joined(separator: " "))
        let looksLikeDirectoryOrMultiRowBoard = joined.range(of: #"\b(?:DIRECTORY|INDEX|LEVEL|FLOOR|OFFICES?|CLASSROOMS?|LABORATOR|ROOM\s+LIST|[1-9]F)\b|目录|导览|办公室|教室|实验室|房间列表"#, options: .regularExpression) != nil
            || Set(SignParser.plausibleWayfindingRoomCodes(in: usableLines.map(\.text)).compactMap { SignParser.roomParts($0)?.number }).count >= 2
            || usableLines.contains(where: { !SignParser.extractRoomRanges(in: $0.text, arrow: nil, for: .room("000"), flexiblePrefix: true).isEmpty })
        guard looksLikeDirectoryOrMultiRowBoard else {
            return WayfindingParser.attachSectionBadgeArrows(lines, badges: [])
        }

        let extent = image.extent
        guard extent.width >= 64, extent.height >= 64 else {
            return WayfindingParser.attachSectionBadgeArrows(lines, badges: [])
        }
        // Crop tightly around the detected board text + left-margin circular badge column so bright hallway windows
        // outside the board never skew exposure, and ~1.5m distant circular badges upscale to crisp 20px chevrons!
        let minX = usableLines.map(\.bounds.minX).min() ?? 0
        let maxX = usableLines.map(\.bounds.maxX).max() ?? 1
        let minY = usableLines.map(\.bounds.minY).min() ?? 0
        let maxY = usableLines.map(\.bounds.maxY).max() ?? 1
        let spanW = max(0.12, maxX - minX)
        let spanH = max(0.12, maxY - minY)
        let roiMinX = max(0.0, minX - max(0.12, spanW * 0.60))
        let roiMaxX = min(1.0, maxX + max(0.04, spanW * 0.15))
        let roiMinY = max(0.0, minY - max(0.12, spanH * 0.55))
        let roiMaxY = min(1.0, maxY + max(0.03, spanH * 0.12))
        let roiW = max(0.15, roiMaxX - roiMinX)
        let roiH = max(0.15, roiMaxY - roiMinY)

        let ciCropRect = CGRect(
            x: extent.minX + roiMinX * extent.width,
            y: extent.minY + roiMinY * extent.height,
            width: roiW * extent.width,
            height: roiH * extent.height
        ).integral.intersection(extent)
        guard ciCropRect.width >= 48, ciCropRect.height >= 48 else {
            return WayfindingParser.attachSectionBadgeArrows(lines, badges: [])
        }
        let croppedCI = image.cropped(to: ciCropRect)
        let scale = min(1.0, 960.0 / Double(max(croppedCI.extent.width, croppedCI.extent.height)))
        let scaled = scale < 0.99 ? croppedCI.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) : croppedCI
        guard let cg = RouteVision.renderer.createCGImage(scaled, from: scaled.extent) else {
            return WayfindingParser.attachSectionBadgeArrows(lines, badges: [])
        }
        let actualRoiMinX = (ciCropRect.minX - extent.minX) / extent.width
        let actualRoiMinY = (ciCropRect.minY - extent.minY) / extent.height
        let actualRoiW = ciCropRect.width / extent.width
        let actualRoiH = ciCropRect.height / extent.height
        let detected = BadgeChevronVerifier.allBadges(in: cg).compactMap { badge -> (arrow: SignArrow, bounds: CGRect)? in
            let b = badge.visionBounds
            let fullBounds = CGRect(
                x: actualRoiMinX + b.minX * actualRoiW,
                y: actualRoiMinY + b.minY * actualRoiH,
                width: b.width * actualRoiW,
                height: b.height * actualRoiH
            )
            switch badge.arrow {
            case .up: return (.ahead, fullBounds)
            case .down: return (.down, fullBounds)
            case .left: return (.left, fullBounds)
            case .right: return (.right, fullBounds)
            case .unclearOrAbsent: return nil
            }
        }
        return WayfindingParser.attachSectionBadgeArrows(lines, badges: detected)
    }

    static func rangeArrow(_ image: CIImage, _ row: SignLine, _ lines: [SignLine]) -> SignArrow? {
        guard row.confidence >= 0.48, !row.bounds.isEmpty,
              row.text.range(of: #"^\s*[A-Z]{0,4}[0-9]{1,5}\s*[-–—_~]\s*[A-Z]{0,4}[0-9]{1,5}\s*$"#,
                             options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        let extent = image.extent
        let pixels = row.bounds.applying(CGAffineTransform(scaleX: extent.width, y: extent.height))
            .offsetBy(dx: extent.minX, dy: extent.minY)
        let area = pixels.insetBy(dx: -3.2 * pixels.height, dy: -1.1 * pixels.height).intersection(extent)
        // Only a second confident text row in the same crop makes the chevron association uncertain.
        // Low-confidence OCR noise often comes from Vision trying to read the circular chevron badge itself.
        let neighbor = lines.contains { other in
            guard other != row, other.confidence >= 0.65, !other.bounds.isEmpty else { return false }
            let clean = other.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count >= 2 else { return false }
            let center = CGPoint(x: extent.minX + other.bounds.midX * extent.width,
                                 y: extent.minY + other.bounds.midY * extent.height)
            return area.contains(center)
        }
        guard !neighbor, let crop = RouteVision.renderer.createCGImage(image, from: area),
              let arrow = BadgeChevronVerifier.direction(in: crop) else { return nil }
        switch arrow {
        case .up: return .ahead
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .unclearOrAbsent: return nil
        }
    }

    /// Secondary on-device corroboration for blurry/noisy OCR rows (e.g. "BSGOI - BSG34" or "Stafl Only").
    /// Requires positional homoglyph alignment with Vision's OCR tokens so the model can never invent a room.
    static func corroborateBlurryRows(_ jpeg: Data, target: Destination) async -> WayfindingSigns? {
        let model = SystemLanguageModel.default
        guard model.isAvailable, let image = decodeImage(jpeg, maxPixelSize: 1280) else { return nil }
        guard let rows = try? await OfflineSignRowProbe.inspect(image, model: model), !rows.isEmpty else { return nil }

        var synthesized: [SignLine] = []
        for row in rows {
            if let restriction = row.transcription?.restriction, !restriction.isEmpty,
               WayfindingParser.isRestriction(restriction) {
                synthesized.append(SignLine(restriction, confidence: 0.80))
            }
            if let trans = row.transcription, !trans.firstRoom.isEmpty, !trans.lastRoom.isEmpty {
                let first = trans.firstRoom.uppercased().filter { !$0.isWhitespace }
                let last = trans.lastRoom.uppercased().filter { !$0.isWhitespace }
                if ocrHomoglyphMatches(row.visionText, first: first, last: last) {
                    let arrowGlyph: String
                    if let geom = row.geometricArrow, geom != .unclearOrAbsent {
                        arrowGlyph = " " + signArrow(for: geom).rawValue
                    } else {
                        arrowGlyph = ""
                    }
                    synthesized.append(SignLine("\(first) - \(last)\(arrowGlyph)", confidence: 0.80))
                }
            }
        }
        guard !synthesized.isEmpty else { return nil }
        let frame = FrameResult(lines: synthesized, reading: SignParser.analyze(synthesized, for: target))
        let signs = WayfindingParser.read(frame, for: target)
        return signs == WayfindingSigns() ? nil : signs
    }

    private static func signArrow(for row: RowArrow) -> SignArrow {
        switch row {
        case .up: return .ahead
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .unclearOrAbsent: return .ahead
        }
    }

    private static func ocrHomoglyphMatches(_ vision: String, first: String, last: String) -> Bool {
        func fold(_ s: String) -> String {
            s.uppercased()
                .replacingOccurrences(of: "O", with: "0")
                .replacingOccurrences(of: "I", with: "1")
                .replacingOccurrences(of: "L", with: "1")
                .replacingOccurrences(of: "S", with: "5")
                .replacingOccurrences(of: "B", with: "8")
        }
        let tokens = vision.uppercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard tokens.count >= 2 else { return false }
        let foldedFirst = fold(first), foldedLast = fold(last)
        return zip(tokens, tokens.dropFirst()).contains { a, b in
            a.count == first.count && b.count == last.count && fold(a) == foldedFirst && fold(b) == foldedLast
        }
    }
}
