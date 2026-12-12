import Foundation
import FoundationModels
import ImageIO
import Vision

@Generable
enum RowArrow: String, Codable {
    case up, down, left, right, unclearOrAbsent
}

@Generable
struct RowTranscription: Codable {
    @Guide(description: "First room identifier of a printed room range, copied exactly. Empty if no complete range is visible.")
    var firstRoom: String

    @Guide(description: "Last room identifier of the same printed range, copied exactly. Empty if no complete range is visible.")
    var lastRoom: String

    @Guide(description: "Literal direction of the printed arrow or chevron next to that range. Use unclearOrAbsent if ambiguous or absent.")
    var arrow: RowArrow

    @Guide(description: "An explicitly printed access restriction, copied literally. Empty if absent or unreadable.")
    var restriction: String
}

struct RowRecord: Encodable {
    let visionText: String
    let bounds: [Double]
    let geometricArrow: RowArrow?
    let transcription: RowTranscription?
    let corroboratedRange: String?
}

private struct Measurement: Encodable {
    let file: String
    let seconds: Double
    let rows: [RowRecord]?
    let error: String?
}

#if os(macOS)
@main
#endif
struct OfflineSignRowProbe {
    #if os(macOS)
    static func main() async throws {
        let args = CommandLine.arguments.dropFirst()
        let geometryOnly = args.contains("--geometry-only")
        let files = args.filter { $0 != "--geometry-only" }
        guard !files.isEmpty else {
            FileHandle.standardError.write(Data("Pass local photographs of signs as arguments.\n".utf8))
            exit(64)
        }
        let model = geometryOnly ? nil : SystemLanguageModel.default
        if let model, !model.isAvailable {
            FileHandle.standardError.write(Data("On-device model unavailable: \(model.availability)\n".utf8))
            exit(2)
        }
        var failed = false
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        for path in files {
            let file = URL(fileURLWithPath: path)
            let started = ProcessInfo.processInfo.systemUptime
            let rows: [RowRecord]?
            let failure: String?
            do {
                rows = try await inspect(thumbnail(file), model: model)
                failure = nil
            } catch {
                rows = nil
                failure = String(describing: error)
                failed = true
            }
            let record = Measurement(file: file.lastPathComponent,
                                     seconds: ProcessInfo.processInfo.systemUptime - started,
                                     rows: rows, error: failure)
            FileHandle.standardOutput.write(try encoder.encode(record) + Data([10]))
        }
        if failed { exit(1) }
    }

    #endif

    static func thumbnail(_ file: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1280
              ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
        return image
    }

    static func inspect(_ image: CGImage, model: SystemLanguageModel?) async throws -> [RowRecord] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(cgImage: image).perform([request])
        let extent = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var result: [RowRecord] = []
        for item in request.results ?? [] {
            guard let text = item.topCandidates(1).first?.string,
                  isCandidate(text) else { continue }
            let box = item.boundingBox
            // Vision uses a lower-left origin. CGImage cropping starts at the top.
            let pixels = CGRect(x: box.minX * extent.width, y: (1 - box.maxY) * extent.height,
                                width: box.width * extent.width, height: box.height * extent.height)
            let crop = pixels.insetBy(dx: -3.2 * pixels.height, dy: -0.6 * pixels.height)
                .integral.intersection(extent)
            guard let strip = image.cropping(to: crop) else { continue }
            let read: RowTranscription?
            if let model { read = try await transcribe(strip, model: model) } else { read = nil }
            // A circular badge can be taller than its text. Retain its complete rim for
            // the optical check while transcribing only the narrower text row.
            let badgeArea = pixels.insetBy(dx: -3.2 * pixels.height, dy: -1.1 * pixels.height)
                .integral.intersection(extent)
            let glyph = image.cropping(to: badgeArea).flatMap(BadgeChevronVerifier.direction)
            let range = corroboratedRange(read, text: text, glyph: glyph)
            result.append(RowRecord(visionText: text, bounds: [box.minX, box.minY, box.width, box.height],
                                    geometricArrow: glyph, transcription: read, corroboratedRange: range))
        }
        return result
    }

    // This is a transcription of a sign, never permission to turn or advance.
    private static func corroboratedRange(_ read: RowTranscription?, text: String, glyph: RowArrow?) -> String? {
        guard let read, let glyph, read.arrow == glyph else { return nil }
        let first = read.firstRoom.uppercased(), last = read.lastRoom.uppercased()
        let tokens = text.uppercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let pattern = #"^[A-Z]{0,4}[0-9]{1,5}$"#
        guard first.range(of: pattern, options: .regularExpression) != nil,
              last.range(of: pattern, options: .regularExpression) != nil,
              first.prefix(while: \.isLetter) == last.prefix(while: \.isLetter),
              let lower = Int(first.drop(while: \.isLetter)), let upper = Int(last.drop(while: \.isLetter)),
              lower < upper, zip(tokens, tokens.dropFirst()).contains(where: { $0 == first && $1 == last }) else { return nil }
        return "\(first)–\(last)"
    }

    private static func transcribe(_ strip: CGImage, model: SystemLanguageModel) async throws -> RowTranscription {
        let session = LanguageModelSession(model: model)
        return try await session.respond(
            generating: RowTranscription.self,
            options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 128)
        ) {
            """
            Read this cropped photograph of one sign row. There is no requested destination.
            Report a range only if two room identifiers are printed as its endpoints.
            Read a chevron by the direction of its tip on the page. An arrow is never an instruction to move.
            Return empty strings for missing evidence. Do not infer access rules from a room name.
            """
            Attachment(strip)
        }.content
    }

    private static func isCandidate(_ text: String) -> Bool {
        // Proposal only. A noisy OCR spelling never becomes a destination match.
        if text.range(of: #"\b(only|entry|access|restricted|staff)\b"#,
                      options: [.caseInsensitive, .regularExpression]) != nil { return true }
        return text.range(of: #"[A-Z0-9]\s*[-–—_]+\s*[A-Z0-9]"#,
                          options: [.caseInsensitive, .regularExpression]) != nil
            && text.rangeOfCharacter(from: .decimalDigits) != nil
    }
}
