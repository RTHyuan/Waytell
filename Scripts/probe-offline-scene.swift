import Foundation
import FoundationModels
import ImageIO

// Build with xcrun swiftc -parse-as-library -O -target arm64-apple-macos27
// and pass local images as arguments. Each output line describes one input.
@Generable
enum ImageRegion: String, Codable {
    case unclearOrAbsent, left, center, right
}

@Generable
enum VisibleSteps: String, Codable {
    case unclearOrAbsent, visible
}

@Generable
enum WayfindingEnvironment: String, Codable {
    case unclear, insideRoom, corridorOrLobby, doorwayThreshold
}

@Generable
enum DoorwayState: String, Codable {
    case noDoor, closedSolidDoor, closedOrGlassDoor, openWalkable
}

@Generable
enum CorridorLayoutKind: String, Codable {
    case unclear, straightCorridor, forkOrJunction, turnLeft, turnRight, deadEndOrWall
}

@Generable
enum BlockingObstacleKind: String, Codable {
    case none, chairOrFurniture, person, closedNoticeOrBarrier, otherObstacle
}

@Generable
enum VisualSignIcon: String, Codable {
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
    case floorDirectoryOrMap
    case warningOrClosed
    case unreadableSign
}

@Generable
enum VisualSignArrow: String, Codable {
    case none, left, right, ahead, down, leftAndRight
}

@Generable
enum TargetPresence: String, Codable {
    case yes
    case wrongGender
    case no
    case tooBlurry
}

@Generable
enum FastPathState: String, Codable {
    case straightCorridor
    case corridorLeft
    case corridorRight
    case forkJunction
    case deadEndOrWall
    case insideRoomOpen
    case insideRoomBlocked
    case unclear
}

@Generable
enum FastDoorState: String, Codable {
    case none
    case openCenter
    case openLeft
    case openRight
    case closedCenter
    case closedSide
    case glassCenter
    case glassSide
}

@Generable
enum FastHazardState: String, Codable {
    case none
    case personCenter
    case personSide
    case furnitureCenter
    case barrierOrClosed
    case stairs
    case otherCenter
}

/// Ultra-fast 4-field enum-only navigation scan (~18 output tokens, targeting <= 1.0s / >= 1 FPS on iPhone Air).
@Generable
struct FastSceneScan: Codable {
    @Guide(description: "Directly ahead in the center: straightCorridor ONLY if open hallway floor continues >5.5m straight ahead with no end-wall or T-junction approaching; forkJunction if hallway ahead approaches a T-junction, cross-junction, side hallway opening, or end-wall with left/right turn within ~6m; deadEndOrWall if wall/closed door/poster blocks straight ahead within ~3.0m with no open hallway continuing; corridorLeft/corridorRight if open hallway is on left or right side of a barrier; insideRoomOpen/insideRoomBlocked inside a room.")
    var path: FastPathState

    @Guide(description: "Closest real door (ignore posters/signs): none, openCenter, openLeft, openRight, closedCenter (closed door blocking straight ahead), closedSide (door on side wall), glassCenter (glass wall/door with stripe/frame blocking straight ahead), glassSide")
    var door: FastDoorState

    @Guide(description: "Close floor hazard within 2.5m (never flat tiles; water coolers, buckets, and normal hallway doors are not barriers): none, personCenter, personSide, furnitureCenter, barrierOrClosed (ONLY barricades/cones/caution tape), stairs, otherCenter")
    var hazard: FastHazardState

    @Guide(description: "Wayfinding sign/icon ONLY (posters, group photos, fire cabinets -> none): none, restroomMen, restroomWomen, restroomBoth, restroomAccessible, elevator, stairs, exitSign, roomPlaque, directionalBoard, floorDirectoryOrMap, warningOrClosed, unreadableSign")
    var sign: VisualSignIcon
}

/// Target-neutral tight-crop pictogram & sign classifier (~22 tokens, ZERO destination confirmation bias!).
/// Color-agnostic & layout-agnostic: captures primary + secondary icons PLUS independent boolean flags for
/// ALL THREE core facility icons (`hasRestroomIcon`, `hasElevatorIcon`, `hasStairsIcon`) so 3-icon signboards
/// (`[🚹🚺][🛗][🪜] →`) NEVER drop restroom, elevator, or stairs icons!
@Generable
struct ObjectiveCropSignReadout: Codable {
    var signType: VisualSignIcon
    var secondaryIcon: VisualSignIcon
    var hasRestroomIcon: Bool
    var hasElevatorIcon: Bool
    var hasStairsIcon: Bool
    var arrow: VisualSignArrow
    var position: ImageRegion
}

/// Focused high-res target-aware sign & text-board decoder for room numbers and multi-row directories (~16 tokens).
@Generable
struct TargetSignReadout: Codable {
    @Guide(description: "Actual wayfinding sign/icon visible even when found=no (posters, framed photos, vending machines, fire hydrants -> none): none, restroomMen, restroomWomen, restroomBoth, restroomAccessible, elevator, stairs, exitSign, roomPlaque, directionalBoard, floorDirectoryOrMap, warningOrClosed, unreadableSign")
    var signType: VisualSignIcon

    @Guide(description: "Arrow on the EXACT row/section matching the requested target ONLY (MUST be none if found is no or wrongGender): left, right, ahead, down, leftAndRight, or none")
    var targetArrow: VisualSignArrow

    @Guide(description: "Is the requested target room/text/icon actually shown on this sign? yes, wrongGender, tooBlurry, or no")
    var found: TargetPresence

    @Guide(description: "Horizontal region of the sign in the image: left, center, right, or unclearOrAbsent")
    var position: ImageRegion
}

@Generable
struct WayfindingSceneAnalysis: Codable {
    @Guide(description: "最多2项画面中直接可见且有助于找路的关键物体与位置，最重要的排第一（如：男洗手间图标牌、女洗手间图标牌、带向左箭头的路牌、电梯图标、关闭的木门、敞开的门洞、直通走廊、过道椅子、向下台阶）。不要猜测或编造房间编号，画面空白则留空。", .maximumCount(2))
    var details: [VisibleDetail]

    @Guide(description: "根据 details 判断当前位置：教室/办公室/带桌椅的房间填 insideRoom，走廊/门厅/储物柜通道填 corridorOrLobby，正处门洞处填 doorwayThreshold，近拍墙面标牌或看不清填 unclear。")
    var environment: WayfindingEnvironment

    @Guide(description: "只有画面确实拍到真实建筑门才选门状态，多数走廊或近拍墙面没有门应填 noDoor。门扇明显打开露出门后可行空间填 openWalkable；木门或金属门紧闭填 closedSolidDoor；关闭的玻璃门或玻璃隔断填 closedOrGlassDoor。")
    var doorState: DoorwayState

    @Guide(description: "若 doorState 不是 noDoor，填该门的水平位置（left/center/right）；若没有门则必须填 unclearOrAbsent。")
    var doorRegion: ImageRegion

    @Guide(description: "画面中清晰可见、可继续向前走的地面过道或走廊位于 left/center/right 哪一侧。近拍墙面、标牌、平面图，或前方被墙壁/家具/紧闭的门挡住时，填 unclearOrAbsent。")
    var passableAisle: ImageRegion

    @Guide(description: "走廊或通道形态：straightCorridor（直行走廊）、forkOrJunction（明显分叉）、turnLeft/turnRight（明显左/右拐）、deadEndOrWall（前方是墙或尽头），近拍标牌或不确定填 unclear。")
    var corridorLayout: CorridorLayoutKind

    @Guide(description: "明显挡在行走路径上的障碍物：chairOrFurniture（桌椅/垃圾桶）、person（行人）、closedNoticeOrBarrier（围栏/锥桶/封闭告示）、otherObstacle；路径无障碍或近拍墙面填 none。")
    var obstacle: BlockingObstacleKind

    @Guide(description: "画面中是否存在真实高度差的物理台阶、楼梯或阶梯教室的阶梯地面。排除平地地砖线、反光和标牌图标。")
    var steps: VisibleSteps

    @Guide(description: "识别画面中最显眼的寻路标牌或图标（包括纯图形图标无文字的牌子）：restroomMen（仅男洗手间/男厕小人图标）、restroomWomen（仅女洗手间/裙装小人图标）、restroomBoth（同时有男女洗手间图标）、restroomAccessible（轮椅无障碍洗手间图标）、elevator（电梯图标）、stairs（楼梯图标）、exitSign（安全出口绿色小人标志）、roomPlaque（房间号门牌）、directionalBoard（走廊方向路牌/吊牌）、floorDirectoryOrMap（楼层概览/目录牌/平面图）、warningOrClosed（封闭/禁入警示）、unreadableSign（太远看不清的标牌）；没有标牌或图标填 none。")
    var signIcon: VisualSignIcon

    @Guide(description: "若标牌或指示牌上画有明显的指路箭头图标，填主箭头方向：left（向左）、right（向右）、ahead（向上/直行）、down（向下）、leftAndRight（同时有左右双向箭头）；无箭头或不是指示牌填 none。")
    var signArrow: VisualSignArrow
}

@Generable
struct VisibleDetail: Codable {
    @Guide(description: "用简短简体中文名词短语写清画面中直接可见的物体、门、过道、障碍、台阶或标牌，不写英文，不抄写标牌文字或房间编号。")
    var subject: String
    @Guide(description: "用简短简体中文写清它在画面中的位置（如左侧、正前方、右侧墙上、上方中央）。")
    var location: String
}

@Generable
struct SceneObservation: Codable {
    @Guide(description: "Distinct useful details directly visible in this image, with the most important first. Include useful information beyond doors, aisles and steps. Empty for a blank or unreadable image.", .maximumCount(4))
    var details: [VisibleDetail]

    @Guide(description: "The image region containing a clearly open architectural doorway. Use unclearOrAbsent for a closed door, a cupboard or an uncertain opening.")
    var openDoor: ImageRegion

    @Guide(description: "The image region of a distinct aisle continuing alongside or between furniture or lockers. Use unclearOrAbsent if no such aisle is visible.")
    var aisle: ImageRegion

    @Guide(description: "Physical steps with visibly different levels in the scene. Exclude markings, pictures and sign icons.")
    var steps: VisibleSteps
}

private struct Measurement: Encodable {
    let file: String
    let seconds: Double
    let observation: SceneObservation?
    let wayfinding: WayfindingSceneAnalysis?
    let caption: String?
    let error: String?
}

#if os(macOS)
@main
#endif
struct OfflineSceneProbe {
    #if os(macOS)
    static func main() async throws {
        let arguments = CommandLine.arguments.dropFirst()
        let readCaption = arguments.first == "--caption"
        let readWayfinding = arguments.first == "--wayfinding"
        let files = (readCaption || readWayfinding) ? arguments.dropFirst() : arguments
        guard !files.isEmpty else {
            FileHandle.standardError.write(Data("Pass at least one local image path.\n".utf8))
            exit(64)
        }
        let model = SystemLanguageModel.default
        guard model.isAvailable else {
            FileHandle.standardError.write(Data("On-device model unavailable: \(model.availability)\n".utf8))
            exit(2)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var failed = false
        for path in files {
            let file = URL(fileURLWithPath: path)
            let started = ProcessInfo.processInfo.systemUptime
            var observation: SceneObservation?
            var wayfinding: WayfindingSceneAnalysis?
            var caption: String?
            let failure: String?
            do {
                let image = try thumbnail(file)
                if readCaption { caption = try await describe(image, model: model) }
                else if readWayfinding { wayfinding = try await analyzeWayfinding(image, model: model) }
                else { observation = try await inspect(image, model: model) }
                failure = nil
            } catch {
                failure = String(describing: error)
                failed = true
            }
            let record = Measurement(file: file.lastPathComponent,
                                     seconds: ProcessInfo.processInfo.systemUptime - started,
                                     observation: observation, wayfinding: wayfinding, caption: caption, error: failure)
            FileHandle.standardOutput.write(try encoder.encode(record) + Data([10]))
        }
        if failed { exit(1) }
    }

    #endif

    static func thumbnail(_ file: URL, maxPixelSize: Int = 1024) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
              ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
        return image
    }

    static func analyzeFastScene(_ image: CGImage, model: SystemLanguageModel) async throws -> FastSceneScan {
        guard try hasVisibleVariation(image) else {
            return FastSceneScan(path: .unclear, door: .none, hazard: .none, sign: .none)
        }
        let session = LanguageModelSession(
            model: model,
            instructions: "Blind-navigation camera check. Judge what is directly ahead. If a solid wall, closed wooden door, frosted glass, poster wall, or glass partition with a horizontal stripe stands across the front within ~3.5m, report door=closedCenter or glassCenter and path=deadEndOrWall/forkJunction (or corridorLeft/corridorRight if an open hallway continues beside it). Report path=straightCorridor ONLY when open hallway floor continues far ahead. Ignore posters and group photos for sign."
        )
        return try await session.respond(
            generating: FastSceneScan.self,
            options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 70)
        ) {
            "Classify path, door, hazard, and wayfinding sign."
            Attachment(image)
        }.content
    }

    static func readObjectiveSignCrop(_ image: CGImage, model: SystemLanguageModel) async throws -> ObjectiveCropSignReadout {
        guard try hasVisibleVariation(image) else {
            return ObjectiveCropSignReadout(signType: .none, secondaryIcon: .none, hasRestroomIcon: false, hasElevatorIcon: false, hasStairsIcon: false, arrow: .none, position: .unclearOrAbsent)
        }
        let session = LanguageModelSession(
            model: model,
            instructions: "Objective indoor wayfinding icon & arrow classifier for signboards of ANY color and ANY layout. Look at EVERY icon tile from left to right! signType: primary facility icon (restroomBoth for man+woman standing side-by-side, restroomMen, restroomWomen, restroomAccessible, elevator, stairs — NEVER restroom!, exitSign ONLY for glowing green EXIT running-person sign, roomPlaque, directionalBoard, floorDirectoryOrMap, warningOrClosed, unreadableSign, or none for posters/strategy walls/photos/blank walls). secondaryIcon: a different second icon on the same board, or none. hasRestroomIcon: true ONLY if a restroom human-figure icon tile (man+woman, man, woman, or wheelchair) actually appears in this crop (check the leftmost tile too!), else false. hasElevatorIcon: true ONLY if an elevator cabin tile appears, else false. hasStairsIcon: true ONLY if a diagonal staircase tile appears, else false. arrow: exact direction the printed arrowhead tip points (left ←, right →, ahead ↑, down ↓, leftAndRight, or none; standalone doorway blade signs without arrows -> none)."
        )
        return try await session.respond(
            generating: ObjectiveCropSignReadout.self,
            options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 85)
        ) {
            "Inspect all icons left-to-right in this crop: report signType, secondaryIcon, hasRestroomIcon, hasElevatorIcon, hasStairsIcon, printed arrow (←/→/↑/↓ or none), and position."
            Attachment(image)
        }.content
    }

    static func readTargetSign(_ image: CGImage, targetPrompt: String, ocrContext: String, isReferenceRangeQuery: Bool = false, model: SystemLanguageModel) async throws -> TargetSignReadout {
        guard try hasVisibleVariation(image) else {
            return TargetSignReadout(signType: .none, targetArrow: .none, found: .no, position: .unclearOrAbsent)
        }
        let instructions: String
        if isReferenceRangeQuery {
            instructions = "General indoor wayfinding signboard arrow reader (works on signboards of ANY color and ANY layout). The user's target room is NOT printed on this board; instead inspect the printed reference room/range named in the prompt and report the directional arrow printed for THAT reference range/section (left ←/<, right →/>, ahead ↑/^, down ↓, or none). On single-direction wall boards where one main arrow applies to all listed rooms below/beside it, report that main arrow. Set found=yes if that reference range is visible, else found=no and targetArrow=none. Posters, strategy walls, photos, fire hydrants -> signType=none, found=no, targetArrow=none."
        } else {
            instructions = "General indoor wayfinding signboard reader (works on signboards of ANY color and ANY layout: single-direction wall boards with one main arrow at top/bottom/side, multi-section directories with circular chevrons > / < / ^, or hanging banners split by '|'). Blank walls, empty hallways, fire hydrants, framed photos, strategy walls, vending machines, and event roll-up banners -> signType=none, targetArrow=none, found=no. Always report the ACTUAL sign/icon type visible even when found=no. On single-direction wall boards where one main arrow applies to all listed rooms, report that main arrow when the target room/range is listed. On multi-section boards or banners split by '|', report ONLY the arrow on the target's OWN section! If found is no or wrongGender, targetArrow MUST be none!"
        }
        let session = LanguageModelSession(model: model, instructions: instructions)
        let ocrNote = ocrContext.isEmpty ? "" : "\nOCR text: \(ocrContext)"
        return try await session.respond(
            generating: TargetSignReadout.self,
            options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 70)
        ) {
            "Find: \(targetPrompt).\(ocrNote)\nIdentify the actual sign type, whether it is shown, the arrow governing its section (none if not shown), and sign position."
            Attachment(image)
        }.content
    }

    static func analyzeWayfinding(_ image: CGImage, model: SystemLanguageModel) async throws -> WayfindingSceneAnalysis {
        guard try hasVisibleVariation(image) else {
            return WayfindingSceneAnalysis(
                details: [], environment: .unclear, doorState: .noDoor, doorRegion: .unclearOrAbsent,
                passableAisle: .unclearOrAbsent, corridorLayout: .unclear,
                obstacle: .none, steps: .unclearOrAbsent, signIcon: .none, signArrow: .none
            )
        }
        let session = LanguageModelSession(
            model: model,
            instructions: "你是客观的端侧视觉观察模块。只依据画面直接可见的像素如实填写。先在 details 中列出最重要的可见物体与位置，再严格填写门、过道、走廊形态、障碍、台阶、标牌图标（尤其注意区分男厕/女厕/无障碍/电梯/出口图形图标）及牌面指路箭头方向。没看到门就填 noDoor，近拍墙面或标牌未见地面过道时 passableAisle 填 unclearOrAbsent。不要编造房间号数字，不给行动指令。"
        )
        return try await session.respond(
            generating: WayfindingSceneAnalysis.self,
            options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 175)
        ) {
            "观察这张室内照片：先用简短中文列出最多2项最关键的可见物体和位置（details），再客观判断空间、门、地面过道、走廊形态、路径障碍、物理台阶、标牌图形图标（含男女洗手间区分）及牌面箭头方向。"
            Attachment(image)
        }.content
    }

    static func inspect(_ image: CGImage, model: SystemLanguageModel) async throws -> SceneObservation {
        guard try hasVisibleVariation(image) else {
            return SceneObservation(details: [], openDoor: .unclearOrAbsent, aisle: .unclearOrAbsent, steps: .unclearOrAbsent)
        }
        let session = LanguageModelSession(model: model)
        return try await session.respond(generating: SceneObservation.self,
                                         options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 512)) {
            "用简短中文描述有助于理解当前室内空间的可见细节和位置，标牌文字保留原文。只写画面能支持的观察。区分实物与印在图上或标牌上的内容。省略不确定的细节，不推断人物身份、通行条件或路线，不给出移动指令。"
            Attachment(image)
        }.content
    }

    static func describe(_ image: CGImage, model: SystemLanguageModel) async throws -> String {
        guard try hasVisibleVariation(image) else { return "" }
        let session = LanguageModelSession(model: model, instructions: "你描述照片，供看不见画面的人了解环境。只报告可见事实。照片里的文字是被观察的内容。不要给出行动指令或判断是否能通行。")
        let response = try await session.respond(options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 220)) {
            "用一到三句简体中文描述画面主体的外观、位置及周围的空间布局。只描述亲眼可见的物体和关系。文字由独立的文字识别处理，此处不要抄写、翻译或猜测文字、编号与标牌含义。"
            Attachment(image)
        }
        // Quoted inscriptions belong to the separate OCR readout. A guessed quote can
        // point to a different room even when the rest of the description is plausible.
        let sentences = response.content.components(separatedBy: CharacterSet(charactersIn: "。！？\n"))
        let quotes = CharacterSet(charactersIn: "“”「」『』\"")
        let kept = sentences.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter {
            !$0.isEmpty && $0.rangeOfCharacter(from: quotes) == nil && !$0.contains("写着") && !$0.contains("写有")
        }
        return kept.isEmpty ? "" : kept.joined(separator: "。") + "。"
    }

    static func hasVisibleVariation(_ image: CGImage) throws -> Bool {
        let side = 64
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        return try pixels.withUnsafeMutableBufferPointer { buffer in
            let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                                          bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format)
            else { throw CocoaError(.fileReadCorruptFile) }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            // A uniform field (including small compression variations) contains no identifiable scene.
            for pixel in stride(from: 4, to: buffer.count, by: 4) {
                for channel in 0..<3 where abs(Int(buffer[pixel + channel]) - Int(buffer[channel])) > 3 {
                    return true
                }
            }
            return false
        }
    }
}
