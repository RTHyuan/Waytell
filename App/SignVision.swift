import Foundation
import Vision
import ImageIO
import CoreVideo
import CoreImage

/// Only Apple Vision observations and deterministic sign rules participate in navigation.
final class SignVision: @unchecked Sendable {
    typealias RangeArrowReader = (CIImage, SignLine, [SignLine]) -> SignArrow?
    typealias BoardArrowAugmenter = (CIImage, [SignLine]) -> [SignLine]
    private let rangeArrow: RangeArrowReader?
    private let boardArrowAugmenter: BoardArrowAugmenter?
    private let offlineMode: Bool
    private let tileLock = NSLock()
    private var tileParity: Int = 0
    init(rangeArrow: RangeArrowReader? = nil, boardArrowAugmenter: BoardArrowAugmenter? = nil, offlineMode: Bool = false) {
        self.rangeArrow = rangeArrow
        self.boardArrowAugmenter = boardArrowAugmenter
        self.offlineMode = offlineMode
    }
    func frame(_ image: CVPixelBuffer, orientation: CGImagePropertyOrientation, target: Destination) throws -> FrameResult {
        let handler = VNImageRequestHandler(cvPixelBuffer: image, orientation: orientation)
        return try wayfinding(handler, target: target, image: CIImage(cvPixelBuffer: image).oriented(orientation))
    }

    func wayfinding(_ handler: VNImageRequestHandler, target: Destination, image: CIImage) throws -> FrameResult {
        if case .room = target, let mention = roomMention(handler, image: image, target: target) { return mention }
        let primary = try strings(handler, languages: ["zh-Hans", "en-US"])
        var text = primary
        if offlineMode {
            // Fast ANE-budgeted corridor & door-plaque OCR:
            // Running 3–4 full-accuracy bilingual ("zh-Hans") tiles on EVERY frame crushed iPhone Air to 0.6 FPS
            // and starved Apple Intelligence VLM (3.9–5.4s latency!).
            // Instead, run ONE fast alphanumeric ("en-US", usesLanguageCorrection=false) tile per frame,
            // alternating Left (`0.00..0.54`) and Right (`0.46..1.00`) in `y=0.40..0.92`, skipped entirely on
            // poster/bio walls or once full-frame already resolved a target/range!
            // Both sides still get ~2x optical plaque magnification within ~1.0s at ~1.8 FPS while keeping VLM fast (~1.6s)!
            let baseReading = SignParser.analyze(primary, for: target)
            let baseResolved = baseReading.kind == .target || baseReading.kind == .range
                || WayfindingParser.printedRoomPair(in: primary) != nil
            let posterAlready = SignParser.isPredominantlyPosterFrame(primary, for: target)
            if !baseResolved && !posterAlready {
                let parity: Int = tileLock.withLock {
                    let current = tileParity
                    tileParity = (tileParity + 1) & 1
                    return current
                }
                var passes: [[SignLine]] = [primary]
                let corridorTile = parity == 0
                    ? CGRect(x: 0.00, y: 0.40, width: 0.54, height: 0.52)
                    : CGRect(x: 0.46, y: 0.40, width: 0.54, height: 0.52)
                var tileCandidates: [SignLine] = []
                if let tileLines = try? strings(handler, languages: ["en-US"], correcting: false, region: corridorTile),
                   !tileLines.isEmpty {
                    passes.append(tileLines)
                    tileCandidates = tileLines
                }
                // Optional compact tight zoom ONLY on alternating frames when a small blurry non-poster plaque seed exists.
                if parity == 0 && !SignParser.isPredominantlyPosterFrame(primary + tileCandidates, for: target) {
                    let zoomSeeds = (tileCandidates + primary).filter {
                        $0.confidence >= 0.25 && $0.confidence < 0.78 && !$0.bounds.isEmpty
                            && $0.bounds.width <= 0.34 && $0.bounds.height <= 0.16
                            && !SignParser.isNoiseOrPosterLine($0.text)
                    }
                    if !zoomSeeds.isEmpty {
                        let anchor = zoomSeeds.max(by: { $0.confidence < $1.confidence }) ?? zoomSeeds[0]
                        let localSeeds = zoomSeeds.filter {
                            abs($0.bounds.midX - anchor.bounds.midX) <= 0.16 && abs($0.bounds.midY - anchor.bounds.midY) <= 0.12
                        }
                        let uBox = localSeeds.dropFirst().reduce(localSeeds[0].bounds) { $0.union($1.bounds) }
                        if uBox.width <= 0.38 && uBox.height <= 0.20 {
                            let tightROI = uBox.insetBy(dx: -max(0.06, uBox.width * 0.55), dy: -max(0.04, uBox.height * 0.55))
                                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                            let hasCJK = localSeeds.contains { line in
                                line.text.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
                            }
                            let zoomLangs = hasCJK ? ["zh-Hans", "en-US"] : ["en-US"]
                            if tightROI.width >= 0.06, tightROI.height >= 0.04,
                               let tightLines = try? strings(handler, languages: zoomLangs, correcting: hasCJK, region: tightROI) {
                                passes.append(tightLines)
                            }
                        }
                    }
                }
                if passes.count > 1 {
                    text = Self.consensus(passes)
                }
            }
        } else if primary.contains(where: { $0.confidence < 0.65 }) {
            var passes = [primary]
            for (scale, corrected) in [(0.73, true), (0.88, false)] {
                let resized = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                guard let bitmap = RouteVision.renderer.createCGImage(resized, from: resized.extent) else { continue }
                let alternate = VNImageRequestHandler(cgImage: bitmap)
                if let pass = try? strings(alternate, languages: ["zh-Hans", "en-US"], correcting: corrected) { passes.append(pass) }
            }
            text = Self.consensus(passes)
            // Zoom into compact sign/directory clusters only when 3-pass consensus still has not
            // resolved a target plaque, room range, or clear room code (e.g. distant directories).
            let baseReading = SignParser.analyze(text, for: target)
            let baseResolved = baseReading.kind == .target || baseReading.kind == .range || baseReading.kind == .neighbor
                || WayfindingParser.printedRoomPair(in: text) != nil
            let positioned = primary.filter { !$0.bounds.isEmpty }
            if !baseResolved, !positioned.isEmpty {
                let union = positioned.dropFirst().reduce(positioned[0].bounds) { $0.union($1.bounds) }
                if union.width < 0.82 || union.height < 0.82 {
                    let padX = max(0.05, union.width * 0.22)
                    let padY = max(0.05, union.height * 0.22)
                    let roi = union.insetBy(dx: -padX, dy: -padY).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                    if roi.width >= 0.08, roi.height >= 0.06,
                       let zoomed = try? strings(handler, languages: ["zh-Hans", "en-US"], region: roi) {
                        passes.append(zoomed)
                        text = Self.consensus(passes)
                    }
                }
            }
        }
        let rawIcons = RouteVision.arrows(image)
        let icons: [SignLine] = {
            guard offlineMode else { return rawIcons }
            // In real-world camera feeds, global binary thresholding hallucinates ↑/↓ blobs on windows,
            // ceiling lights, and door handles. Only keep compact arrow icons immediately adjacent to real OCR text!
            let realTextBoxes = text.filter { line in
                guard line.confidence >= 0.45, !line.bounds.isEmpty else { return false }
                return line.text.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) || ($0.value >= 0x4E00 && $0.value <= 0x9FFF) }
            }.map(\.bounds)
            guard !realTextBoxes.isEmpty else { return [] }
            return rawIcons.filter { icon in
                guard icon.bounds.width <= 0.14, icon.bounds.height <= 0.14 else { return false }
                let expanded = icon.bounds.insetBy(dx: -0.18, dy: -0.08)
                return realTextBoxes.contains { expanded.intersects($0) }
            }
        }()
        // A printed arrow can be merged into a word by OCR. Read the word again
        // without the graphic before trusting a weak result or associating direction.
        if !icons.isEmpty { text = corroborateLabels(text, beside: icons, using: handler) }
        var lines = text.filter { line in
            !icons.contains { icon in
                guard !line.bounds.isEmpty else { return false }
                let overlap = line.bounds.intersection(icon.bounds)
                return !overlap.isNull && overlap.width * overlap.height > 0.58 * line.bounds.width * line.bounds.height
            }
        }
        lines.append(contentsOf: icons)
        if let boardArrowAugmenter {
            lines = boardArrowAugmenter(image, lines)
        }
        if let rangeArrow {
            let original = lines
            lines = original.map { line in
                guard !SignArrow.allCases.contains(where: { line.text.contains($0.rawValue) }) else { return line }
                guard let arrow = rangeArrow(image, line, original) else { return line }
                return SignLine(line.text + " " + arrow.rawValue, confidence: line.confidence, bounds: line.bounds)
            }
        }
        var result = classify(lines, target: target)
        if !offlineMode, WayfindingParser.read(result, for: target) == WayfindingSigns() {
            result.scene = RouteVision.scene(handler, image: image)
        }
        return result
    }

    /// A room plaque may print the identifier twice. Check both rows with two different
    /// recognizers before returning a stationary mention. All route decisions, graphics,
    /// restrictions and uncertain layouts still take the full multilingual path.
    private func roomMention(_ handler: VNImageRequestHandler, image: CIImage, target: Destination) -> FrameResult? {
        guard let fast = try? strings(handler, languages: ["en-US"], level: .fast),
              let pair = WayfindingParser.printedRoomPair(in: fast),
              WayfindingParser.sameInscription(pair.number.text, target.text) else { return nil }
        let scale = min(1, 720 / max(image.extent.width, image.extent.height))
        let overview = image.transformed(by: .init(scaleX: scale, y: scale))
        guard let bitmap = RouteVision.renderer.createCGImage(overview, from: overview.extent.integral),
              let bilingual = try? strings(VNImageRequestHandler(cgImage: bitmap), languages: ["zh-Hans", "en-US"]),
              let checked = WayfindingParser.printedRoomPair(in: bilingual),
              WayfindingParser.sameInscription(checked.number.text, pair.number.text),
              checked.number.bounds.contains(CGPoint(x: pair.number.bounds.midX, y: pair.number.bounds.midY)),
              checked.caption.bounds.contains(CGPoint(x: pair.caption.bounds.midX, y: pair.caption.bounds.midY)),
              RouteVision.arrows(image).isEmpty else { return nil }
        let result = classify(Self.consensus([bilingual, fast]), target: target)
        let parsed = WayfindingParser.read(result, for: target)
        var mention = WayfindingSigns(); mention.target = .mention
        var plate = WayfindingSigns(); plate.target = .plate
        guard parsed == plate || parsed == mention else { return nil }
        return result
    }

    private func corroborateLabels(_ lines: [SignLine], beside icons: [SignLine], using handler: VNImageRequestHandler) -> [SignLine] {
        let glyphs = CharacterSet(charactersIn: "←→↑↓↖↗↙↘⬅➡⬆⬇⇦⇨⇧⇩ ")
        var result = lines
        for (i, line) in lines.enumerated() where line.confidence < 0.65 && !line.bounds.isEmpty {
            let label = SignParser.normalize(line.text).trimmingCharacters(in: glyphs)
            guard !label.isEmpty else { continue }
            for icon in icons where icon.bounds.intersects(line.bounds) {
                let padded = line.bounds.insetBy(dx: -0.012, dy: -0.02)
                let low = icon.bounds.midX < line.bounds.midX ? icon.bounds.maxX + 0.003 : padded.minX
                let high = icon.bounds.midX > line.bounds.midX ? icon.bounds.minX - 0.003 : padded.maxX
                guard high - low > 0.04 else { continue }
                let region = CGRect(x: low, y: padded.minY, width: high - low, height: padded.height)
                    .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                let languages = label.unicodeScalars.allSatisfy(\.isASCII) ? ["en-US"] : ["zh-Hans", "en-US"]
                guard !region.isEmpty, let words = try? strings(handler, languages: languages, region: region),
                      words.contains(where: { SignParser.normalize($0.text) == label }) else { continue }
                result[i] = SignLine(label, confidence: Float(SignLine.corroboratedConfidence), bounds: region)
                break
            }
        }
        return result
    }

    /// Compare a whole OCR line with the same area at a second scale, including when
    /// one pass split a floor code and name into separate observations. Keep observed
    /// spellings. A different spelling at the same position cannot count as a vote.
    private static func consensus(_ passes: [[SignLine]]) -> [SignLine] {
        func key(_ text: String) -> String { SignParser.normalize(text).filter { !$0.isWhitespace } }
        func contained(_ item: CGRect, by box: CGRect) -> Bool {
            let area = item.intersection(box)
            return !area.isNull && area.width * area.height > 0.64 * item.width * item.height
        }
        var kept: [SignLine] = []
        // Prefer detailed, corroborated whole lines; add disjoint observations that
        // a prior pass missed. High-confidence sub-lines can replace a weak whole line.
        let tagged = passes.enumerated().flatMap { index, lines in lines.map { (index, $0) } }
        let candidates = tagged.map { index, item -> SignLine in
            let spelling = key(item.text)
            let repeated = passes.enumerated().contains { other, lines in
                guard index != other, !spelling.isEmpty else { return false }
                let sameArea = lines.filter { contained($0.bounds, by: item.bounds.insetBy(dx: -0.012, dy: -0.012)) }
                    .sorted { $0.bounds.minX < $1.bounds.minX }
                return key(sameArea.map(\.text).joined()) == spelling
            }
            return SignLine(item.text, confidence: repeated ? max(Float(SignLine.corroboratedConfidence), item.confidence) : item.confidence, bounds: item.bounds)
        }.sorted { lhs, rhs in
            if (lhs.confidence >= 0.65) != (rhs.confidence >= 0.65) { return lhs.confidence >= 0.65 }
            return lhs.bounds.width * lhs.bounds.height > rhs.bounds.width * rhs.bounds.height
        }
        for candidate in candidates where !kept.contains(where: {
            if contained(candidate.bounds, by: $0.bounds) || contained($0.bounds, by: candidate.bounds) { return true }
            let sameSpelling = !key(candidate.text).isEmpty && key(candidate.text) == key($0.text)
            if sameSpelling, abs(candidate.bounds.midX - $0.bounds.midX) <= 0.045, abs(candidate.bounds.midY - $0.bounds.midY) <= 0.045 {
                return true
            }
            return false
        }) { kept.append(candidate) }
        return kept.sorted { $0.bounds.midY > $1.bounds.midY }
    }

    func classify(_ lines: [SignLine], target: Destination) -> FrameResult {
        FrameResult(lines: lines, reading: SignParser.analyze(lines, for: target))
    }
    func strings(_ handler: VNImageRequestHandler, languages: [String], correcting: Bool = false, region: CGRect? = nil, level: VNRequestTextRecognitionLevel = .accurate) throws -> [SignLine] {
        let request = VNRecognizeTextRequest()
        if let region { request.regionOfInterest = region }
        request.recognitionLevel = level
        request.usesLanguageCorrection = correcting
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let preferred = languages.filter(supported.contains)
        if !preferred.isEmpty { request.recognitionLanguages = preferred }
        try handler.perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let b = observation.boundingBox
            let fullBounds = region.map { r in
                CGRect(
                    x: r.origin.x + b.origin.x * r.width,
                    y: r.origin.y + b.origin.y * r.height,
                    width: b.width * r.width,
                    height: b.height * r.height
                )
            } ?? b
            return SignLine(candidate.string, confidence: candidate.confidence, bounds: fullBounds)
        }
    }
}
