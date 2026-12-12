import SwiftUI

/// Unified Apple HIG continuous-curvature (G2 squircle) corner system with strict concentric nesting:
/// `innerRadius = outerRadius - padding`.
private enum AppleCorner {
    /// Unified large-R continuous corner radius shared by ALL primary buttons, search bar, cards, and docks.
    static let primary: CGFloat = 24
    /// Concentric inner radius for 6pt-inset 44pt-tall control inside the 24pt search bar (`24 - 6 = 18`).
    static let searchAccessory: CGFloat = 18
    /// Concentric inner radius for 12pt-padded children inside 24pt navigation cards (`24 - 12 = 12`).
    static let nested: CGFloat = 12

    static var primaryShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: primary, style: .continuous)
    }
    static var searchAccessoryShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: searchAccessory, style: .continuous)
    }
    static var nestedShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: nested, style: .continuous)
    }
}

private struct ApplePrimaryButtonStyle: ButtonStyle {
    var fill: Color = Palette.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 56)
            .background(fill, in: AppleCorner.primaryShape)
            .contentShape(AppleCorner.primaryShape)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct OfflineNavigationView: View {
    @ObservedObject var session: OfflineNavigationSession
    @FocusState private var editing: Bool
    @State private var showHelp = false
    @State private var showDiagnostics = false

    private static let quickFacilities: [(name: String, symbol: String)] = [
        ("男洗手间", "figure.stand"),
        ("女洗手间", "figure.stand.dress"),
        ("无障碍洗手间", "figure.roll"),
        ("电梯", "arrow.up.arrow.down"),
        ("楼梯", "stairs"),
        ("门口", "door.left.hand.open"),
        ("出口", "figure.walk.departure")
    ]

    private var navigating: Binding<Bool> {
        Binding(
            get: { session.active },
            set: { if !$0, session.active { session.end() } }
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    destinationSection
                    if !session.history.isEmpty {
                        destinationListSection(
                            title: "最近导航",
                            items: Array(session.history.prefix(2)).map { ($0, "clock") }
                        )
                    }
                    destinationListSection(
                        title: "常见入口与设施",
                        items: Self.quickFacilities
                    )
                    voiceToggleCard
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 36)
                .frame(maxWidth: 580)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.page)
            .navigationTitle("你想去哪里？")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if session.walkLogURL != nil || session.walkVideoURL != nil {
                        Button {
                            showDiagnostics = true
                        } label: {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(width: 40, height: 40)
                        }
                        .accessibilityLabel("导出测试日志与镜头录像")
                        .accessibilityIdentifier("offlineOpenLogs")
                    }
                    Button {
                        showHelp = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 40, height: 40)
                    }
                    .accessibilityLabel("使用说明")
                    .accessibilityIdentifier("offlineHelp")
                }
            }
        }
        .fullScreenCover(isPresented: navigating) {
            AppleFullScreenNavigationView(
                session: session,
                showDiagnostics: $showDiagnostics,
                showHelp: $showHelp
            )
        }
        .sheet(isPresented: $showDiagnostics) {
            diagnosticsSheet
        }
        .sheet(isPresented: $showHelp) {
            helpSheet
        }
        .background {
            HapticAnchor(feedback: session.feedback)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .tint(Palette.accent)
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            session.camera.updateOrientation(UIDevice.current.orientation)
        }
    }

    // MARK: - Home Sections (Apple HIG Unified 24pt Continuous Curvature)

    private var destinationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Integrated Apple-style Search & Voice Bar (`R = 24pt`, concentric `74×44pt` voice button `24 - 6 = 18pt`)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 18)
                    .accessibilityHidden(true)

                TextField("输入房间号或设施", text: $session.entry)
                    .font(.body)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($editing)
                    .onSubmit(beginNavigation)
                    .disabled(session.listening)
                    .frame(minHeight: 44)
                    .accessibilityLabel("目标房间号或设施")
                    .accessibilityHint("输入房间号或设施，或向右轻扫点语音按钮直接说出目的地")
                    .accessibilityAction(named: "说出目标房间号") {
                        editing = false
                        session.dictate()
                    }
                    .accessibilityIdentifier("offlineTargetInput")

                if !session.entry.isEmpty && !session.listening {
                    Button {
                        session.entry = ""
                        session.demoPresetMode = .none
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.tertiary)
                            .frame(width: 38, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除输入")
                }

                Button {
                    editing = false
                    session.dictate()
                } label: {
                    HStack(spacing: 5) {
                        switch session.dictationPhase {
                        case .idle:
                            Image(systemName: "mic.fill")
                                .font(.system(size: 15, weight: .semibold))
                            Text("语音")
                                .font(.subheadline.weight(.semibold))
                        case .preparing:
                            Image(systemName: "mic")
                                .font(.system(size: 15, weight: .semibold))
                            Text("准备")
                                .font(.subheadline.weight(.semibold))
                        case .listening:
                            Image(systemName: "waveform")
                                .font(.system(size: 15, weight: .semibold))
                                .symbolEffect(.variableColor.iterative, isActive: true)
                            Text("说完")
                                .font(.subheadline.weight(.semibold))
                        case .finishing:
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(0.75)
                            Text("识别")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .foregroundStyle(session.listening ? Color.white : Palette.accent)
                    .padding(.horizontal, 13)
                    .frame(minWidth: 74, minHeight: 44)
                    .background(
                        session.listening ? Palette.accent : Palette.accent.opacity(0.12),
                        in: AppleCorner.searchAccessoryShape
                    )
                    .contentShape(AppleCorner.searchAccessoryShape)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 6)
                .padding(.trailing, 6)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(session.listening ? "说完并开始导航" : "说出目标房间号")
                .accessibilityHint("轻点两下直接用语音说出房间号或设施，例如男洗手间、SD102")
                .accessibilityIdentifier("offlineSpeakDestination")
            }
            .frame(minHeight: 56)
            .background(Palette.paper, in: AppleCorner.primaryShape)
            .overlay {
                AppleCorner.primaryShape
                    .strokeBorder(
                        session.listening ? Palette.accent.opacity(0.55) : Color.primary.opacity(0.05),
                        lineWidth: session.listening ? 1.5 : 0.6
                    )
                    .allowsHitTesting(false)
            }
            .accessibilityElement(children: .contain)

            if session.listening {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Palette.accent)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text(session.entry.isEmpty ? "正在聆听，请直接说出房号或设施…" : "已识别：\(session.entry)")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("取消") {
                        session.cancelDictation()
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                }
                .padding(.horizontal, 14)
                .transition(.opacity)
            }

            if !session.validation.isEmpty {
                Text(session.validation)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 14)
                    .accessibilityIdentifier("offlineValidation")
            }

            Button {
                if session.listening {
                    editing = false
                    session.dictate()
                } else {
                    beginNavigation()
                }
            } label: {
                if session.listening {
                    Label("说完 · 开始导航", systemImage: "waveform")
                } else {
                    Label("开始导航", systemImage: "location.fill")
                }
            }
            .buttonStyle(ApplePrimaryButtonStyle())
            .accessibilityIdentifier("offlineStartButton")
        }
        .animation(.easeInOut(duration: 0.2), value: session.listening)
    }

    private func destinationListSection(title: String, items: [(name: String, symbol: String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 14)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    if idx != 0 {
                        Divider().padding(.leading, 54)
                    }
                    Button {
                        session.entry = item.name
                        session.demoPresetMode = .none
                        editing = false
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 16, weight: .medium))
                                .frame(width: 24)
                                .foregroundStyle(Palette.accent)
                                .accessibilityHidden(true)
                            Text(verbatim: item.name)
                                .font(.body)
                                .foregroundStyle(.primary)
                            Spacer()
                            if session.entry == item.name {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 19))
                                    .foregroundStyle(Palette.accent)
                                    .accessibilityHidden(true)
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 13)
                        .frame(minHeight: 54)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Palette.paper, in: AppleCorner.primaryShape)
            .clipShape(AppleCorner.primaryShape)
        }
    }

    private var voiceToggleCard: some View {
        Toggle(isOn: $session.sound) {
            HStack(spacing: 14) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 24)
                    .foregroundStyle(Palette.accent)
                    .accessibilityHidden(true)
                Text("普通话语音播报")
                    .font(.body)
            }
        }
        .tint(Palette.accent)
        .padding(.horizontal, 18)
        .frame(minHeight: 56)
        .background(Palette.paper, in: AppleCorner.primaryShape)
        .accessibilityIdentifier("offlineVoiceToggle")
    }

    private func beginNavigation() {
        editing = false
        session.begin()
    }

    // MARK: - Sheets

    private var diagnosticsSheet: some View {
        NavigationStack {
            List {
                Section("最近一次导航记录") {
                    if let logURL = session.walkLogURL {
                        ShareLink(item: logURL) {
                            Label("分享分析推理与语音日志（JSON）", systemImage: "doc.text.fill")
                        }
                    }
                    if let videoURL = session.walkVideoURL {
                        ShareLink(item: videoURL) {
                            Label("分享完整摄像头画面（MP4）", systemImage: "video.fill")
                        }
                    }
                    if session.walkLogURL == nil && session.walkVideoURL == nil {
                        Text("完成或暂停一次导航后即可在此导出完整镜头录像与推理日志。")
                            .foregroundStyle(.secondary)
                    }
                }
                Section("实时端侧状态") {
                    LabeledContent("模型状态", value: session.modelStatus)
                    LabeledContent("网络隔离", value: session.networkStatus)
                    if session.frameAnalysisHz > 0 {
                        LabeledContent("实时标牌解析", value: String(format: "%.1f 帧/秒", session.frameAnalysisHz))
                    }
                    if let sec = session.lastVisionSeconds {
                        LabeledContent("端侧多模态耗时", value: String(format: "%.2f 秒", sec))
                    }
                }
            }
            .navigationTitle("测试日志与诊断")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showDiagnostics = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var helpSheet: some View {
        NavigationStack {
            List {
                Section("全屏离线导航体验") {
                    Text("1. 输入房间号（如 SD102、BSG33）或轻点输入框右侧麦克风说出目的地，点击蓝色「开始导航」直接进入全屏 AR 实景引导。")
                    Text("2. 始终把手机平举在胸前朝向行进方向。程序高频扫描走廊上方的凸出门牌、吊牌、目录与大字楼栋标志，实时推算 3D 世界坐标路线。")
                    Text("3. 发现目标门牌后不会停在走廊远处，而是自动引导您转向正对门口、走到门框前、播报门是敞开还是关闭，并一路引导您迈步进门。")
                    Text("4. 行走时请始终配合白杖探路，遇到行人、台阶或障碍会第一时间紧急提示停步。")
                }
            }
            .navigationTitle("使用说明")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showHelp = false }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Apple Maps AR Walking-Inspired Full-Screen Navigation View

private struct AppleFullScreenNavigationView: View {
    @ObservedObject var session: OfflineNavigationSession
    @Binding var showDiagnostics: Bool
    @Binding var showHelp: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            cameraBackdrop
                .ignoresSafeArea()

            // Minimal top & bottom legibility scrims (keep the full-screen camera view crisp & unobstructed)
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [.black.opacity(0.42), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 150)
                Spacer()
                LinearGradient(
                    colors: [.clear, .black.opacity(0.48)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 165)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // Floating Apple Maps-style Top Maneuver Banner + Bottom Control Dock
            VStack(spacing: 12) {
                topManeuverCard
                evidenceChipsRow
                Spacer(minLength: 16)
                bottomActionStack
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 14)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
        .background {
            HapticAnchor(feedback: session.feedback)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .sheet(isPresented: $showDiagnostics) {
            fullScreenLogsSheet
        }
    }

    @ViewBuilder
    private var cameraBackdrop: some View {
        if session.paused {
            VStack(spacing: 14) {
                Image(systemName: "pause.circle.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(.white.opacity(0.75))
                Text("导航已暂停")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                Text("目的地仍是「\(session.targetText)」，点击下方继续即可恢复实景引导")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
            }
        } else {
            switch session.capture {
            case .ready:
                ZStack {
                    CameraPreview(camera: session.camera)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                    TeslaFSDV15Overlay(telemetry: session.autopilot)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                }
            case .starting:
                VStack(spacing: 14) {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.25)
                    Text("正在启动实景导航相机…")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.8))
                }
            case .denied:
                VStack(spacing: 16) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.white.opacity(0.7))
                    Text("需要相机权限才能识别路牌与门口")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Button("前往系统设置开启") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(28)
            case .unavailable, .failed, .interrupted, .restricted:
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.orange)
                    Text(session.capture.description)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Button("重新连接相机") {
                        session.retryCamera()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(28)
            }
        }
    }

    // MARK: - Top Apple Maps Maneuver Card (`R = 24pt`, concentric 12pt inner children with 12pt padding)

    private var maneuverSymbol: String {
        if session.doorApproachStage == .enteredDoorway || session.isArrived {
            return "checkmark"
        }
        if session.doorApproachStage == .atDoorThreshold {
            return "door.left.hand.open"
        }
        if let dir = session.pendingTurnDirection {
            switch dir {
            case .left: return "arrow.turn.up.left"
            case .right: return "arrow.turn.up.right"
            case .around: return "arrow.uturn.left"
            }
        }
        if session.doorApproachStage == .walkingToDoor {
            return "door.left.hand.open"
        }
        if session.isSweeping {
            return "arrow.clockwise"
        }
        switch session.guidanceKind {
        case .emergencyStop: return "hand.raised.fill"
        case .verifyArrival: return "checkmark"
        case .restriction: return "exclamationmark.octagon.fill"
        case .advanceStep: return "arrow.up"
        case .turn: return "arrow.turn.up.right"
        case .honestStop: return "pause.fill"
        case .routeClue: return "signpost.right.fill"
        case .inspect, .status: return "location.north.line.fill"
        }
    }

    private var maneuverBadgeColor: Color {
        if session.doorApproachStage == .atDoorThreshold
            || session.doorApproachStage == .enteredDoorway
            || session.isArrived
            || session.guidanceKind == .verifyArrival {
            return Color(red: 0.16, green: 0.78, blue: 0.42)
        }
        switch session.guidanceKind {
        case .emergencyStop, .restriction:
            return Color(red: 0.96, green: 0.26, blue: 0.24)
        case .honestStop:
            return .orange
        default:
            return Color(red: 0.04, green: 0.52, blue: 1.0)
        }
    }

    private var topManeuverCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    AppleCorner.nestedShape
                        .fill(maneuverBadgeColor)
                        .frame(width: 50, height: 50)
                        .shadow(color: maneuverBadgeColor.opacity(0.38), radius: 8, y: 3)
                    Image(systemName: maneuverSymbol)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("前往 · \(session.targetText)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.72))
                            .accessibilityIdentifier("offlineCurrentTarget")
                        if session.isRecordingScreen {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                        }
                        Spacer(minLength: 4)
                        Button {
                            session.persistWalkLog()
                            showDiagnostics = true
                        } label: {
                            Image(systemName: "ellipsis.circle.fill")
                                .font(.system(size: 21))
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(.white.opacity(0.82))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("导航日志与更多选项")
                    }

                    Text(session.stageTitle)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("offlineStageTitle")

                    Text(session.guidance.isEmpty ? "请平举手机朝向正前方，正在识别环境与标牌…" : session.guidance)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.94))
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(2)
                        .accessibilityIdentifier("offlineGuidanceText")
                }
            }

            if !session.turnProgressText.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: maneuverSymbol)
                        .font(.caption.weight(.bold))
                    Text(session.turnProgressText)
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(maneuverBadgeColor.opacity(0.32), in: AppleCorner.nestedShape)
                .accessibilityIdentifier("offlineTurnProgress")
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: AppleCorner.primaryShape)
        .overlay {
            AppleCorner.primaryShape
                .strokeBorder(.white.opacity(0.16), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
    }

    @ViewBuilder
    private var evidenceChipsRow: some View {
        let chips: [(icon: String, text: String, tint: Color)] = {
            var list: [(String, String, Color)] = []
            if !session.crossFloorSummary.isEmpty {
                list.append(("arrow.up.arrow.down.circle.fill", session.crossFloorSummary, .orange))
            }
            if !session.trailSummary.isEmpty {
                list.append(("number.circle.fill", session.trailSummary, .mint))
            } else if !session.rangeSummary.isEmpty {
                list.append(("signpost.right.fill", session.rangeSummary, .mint))
            }
            if !session.floorSummary.isEmpty {
                list.append(("building.2.fill", session.floorSummary, .white.opacity(0.9)))
            }
            return Array(list.prefix(3))
        }()

        if !chips.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                        HStack(spacing: 6) {
                            Image(systemName: chip.icon)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(chip.tint)
                            Text(chip.text)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: AppleCorner.nestedShape)
                        .overlay {
                            AppleCorner.nestedShape.strokeBorder(.white.opacity(0.14), lineWidth: 0.6)
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Bottom Floating Action Stack & Apple Control Dock (Unified `R = 24pt`)

    private var bottomActionStack: some View {
        VStack(spacing: 10) {
            if session.isArrived {
                Button {
                    session.end()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                        Text("已完成导航 · 返回首页")
                    }
                }
                .buttonStyle(ApplePrimaryButtonStyle(fill: Color(red: 0.16, green: 0.78, blue: 0.42)))
                .accessibilityIdentifier("offlineFinish")
            } else {
                if let action = session.canConfirmAction, session.canGuide {
                    let confirmTitle: String = {
                        if action == .atTransfer {
                            return "已到达目标楼层 · 继续找「\(session.targetText)」"
                        }
                        if session.doorApproachStage == .enteredDoorway {
                            return "已迈入「\(session.targetText)」· 完成导航"
                        }
                        if action.confirmsDestination || (action == .crossed && session.journey?.searchTarget.isClassroomDoor == true) {
                            return "已进「\(session.targetText)」门口 · 完成导航"
                        }
                        return action.rawValue
                    }()
                    Button {
                        session.confirmAction(action)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3.weight(.semibold))
                            Text(confirmTitle)
                        }
                        .padding(.horizontal, 18)
                    }
                    .buttonStyle(ApplePrimaryButtonStyle(fill: Color(red: 0.16, green: 0.78, blue: 0.42)))
                    .shadow(color: Color.green.opacity(0.35), radius: 12, y: 4)
                    .accessibilityIdentifier("offlineConfirmAction")
                }

                if session.canGuide, let route = session.journey,
                   route.plannerScene == .unknown || route.requiresExit {
                    HStack(spacing: 10) {
                        if route.plannerScene == .unknown {
                            contextPill("我在房间内", icon: "door.French.closed", id: "offlineInsideRoom") {
                                session.markInsideRoom()
                            }
                        }
                        contextPill("我已在走廊", icon: "figure.walk", id: "offlineInCorridor") {
                            session.markEnteredCorridor()
                        }
                    }
                }

                controlDock
            }
        }
    }

    private func contextPill(_ title: String, icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 50)
            .background(.ultraThinMaterial, in: AppleCorner.primaryShape)
            .overlay {
                AppleCorner.primaryShape.strokeBorder(.white.opacity(0.16), lineWidth: 0.7)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private var controlDock: some View {
        HStack(spacing: 6) {
            dockButton(
                title: "重听",
                symbol: "speaker.wave.2.fill",
                tint: .white,
                id: "offlineRepeat",
                action: { session.repeatLast() }
            )

            dockButton(
                title: session.honestStopped ? "换位重扫" : "重扫",
                symbol: "arrow.clockwise",
                tint: session.honestStopped ? Color(red: 0.35, green: 0.78, blue: 1.0) : .white,
                id: "offlineRescan",
                disabled: !session.canGuide,
                action: { session.rescan() }
            )

            dockButton(
                title: session.paused ? "继续" : "暂停",
                symbol: session.paused ? "play.fill" : "pause.fill",
                tint: session.paused ? Color(red: 0.22, green: 0.85, blue: 0.48) : .white,
                id: "offlinePause",
                action: { session.pauseOrResume() }
            )

            dockButton(
                title: "结束",
                symbol: "xmark",
                tint: Color(red: 1.0, green: 0.38, blue: 0.34),
                id: "offlineStopAll",
                action: { session.end() }
            )
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: AppleCorner.primaryShape)
        .overlay {
            AppleCorner.primaryShape
                .strokeBorder(.white.opacity(0.16), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.32), radius: 16, y: 6)
    }

    private func dockButton(
        title: String,
        symbol: String,
        tint: Color,
        id: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                Text(title)
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(disabled ? .white.opacity(0.35) : tint)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }

    private var fullScreenLogsSheet: some View {
        NavigationStack {
            List {
                Section("导出当前/最近测试数据") {
                    if let logURL = session.walkLogURL {
                        ShareLink(item: logURL) {
                            Label("分享分析推理与播报日志（JSON）", systemImage: "doc.text.fill")
                        }
                    }
                    if let videoURL = session.walkVideoURL {
                        ShareLink(item: videoURL) {
                            Label("分享完整摄像头画面（MP4）", systemImage: "video.fill")
                        }
                    }
                    if session.walkLogURL == nil {
                        Text("日志正在实时写入，暂停或结束导航后可同时导出完整 MP4 视频。")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("导航日志导出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { showDiagnostics = false }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Pure Single-Band Tesla FSD V15 Floor-Laid Guidance Ribbon

private struct TeslaFSDV15Overlay: View {
    let telemetry: AutopilotTelemetry

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 45.0)) { timeline in
            FSDV15Canvas(telemetry: telemetry, tick: timeline.date)
        }
        .allowsHitTesting(false)
    }
}

private struct FSDV15Canvas: View {
    let telemetry: AutopilotTelemetry
    let tick: Date

    var body: some View {
        let _ = tick
        Canvas { context, size in
            let _ = tick.timeIntervalSinceReferenceDate
            guard let pose = telemetry.pose,
                  pose.tracking != "unavailable",
                  let plan = telemetry.plan,
                  size.width > 10,
                  size.height > 10 else { return }
            drawFSDV15Overlay(in: context, size: size, pose: pose, plan: plan)
        }
    }

    private struct FSDPalette {
        let fill: Color
        let glow: Color
    }

    private func palette(for kind: OfflineRouteCoordinator.ReasonedRoutePlan.Kind) -> FSDPalette {
        switch kind {
        case .targetDoorLocked:
            return FSDPalette(
                fill: Color(red: 0.12, green: 0.84, blue: 0.48),
                glow: Color(red: 0.10, green: 0.80, blue: 0.44)
            )
        case .blockedStop:
            return FSDPalette(
                fill: Color(red: 0.98, green: 0.28, blue: 0.24),
                glow: Color(red: 0.96, green: 0.22, blue: 0.20)
            )
        case .signDirectedTurn, .corridorExploration, .scanningAround:
            return FSDPalette(
                fill: Color(red: 0.08, green: 0.54, blue: 1.00),
                glow: Color(red: 0.06, green: 0.48, blue: 1.00)
            )
        }
    }

    private func drawFSDV15Overlay(
        in context: GraphicsContext,
        size: CGSize,
        pose: FramePose,
        plan: OfflineRouteCoordinator.ReasonedRoutePlan
    ) {
        // Never draw distracting sweep rings or fake paths while scanning around.
        guard plan.kind != .scanningAround, plan.worldPath.count >= 2 else { return }

        let portrait = (pose.exif == 6 || pose.exif == 8)
        let uprightW = Double(portrait ? pose.height : pose.width)
        let uprightH = Double(portrait ? pose.width : pose.height)
        guard uprightW > 1, uprightH > 1 else { return }

        // Exact aspect-fill mapping matching `AVCaptureVideoPreviewLayer(.resizeAspectFill)`
        let scale = max(Double(size.width) / uprightW, Double(size.height) / uprightH)
        let dispW = uprightW * scale
        let dispH = uprightH * scale
        let offsetX = (Double(size.width) - dispW) * 0.5
        let offsetY = (Double(size.height) - dispH) * 0.5
        let floorY = telemetry.smoothedFloorY ?? plan.floorY
        let nearZ = 0.50

        func camDepth(_ pt: V3) -> Double {
            pose.forward.dot(pt - pose.position)
        }

        func projectRaw(_ pt: V3) -> CGPoint? {
            guard let (u, v) = pose.project(pt) else { return nil }
            let rawX = offsetX + u * dispW
            let rawY = offsetY + v * dispH
            guard rawX.isFinite, rawY.isFinite else { return nil }
            let limX = Double(size.width) * 24.0
            let limY = Double(size.height) * 24.0
            let x = max(-limX, min(limX, rawX))
            let y = max(-limY, min(limY, rawY))
            return CGPoint(x: x, y: y)
        }

        // Sutherland–Hodgman 3D near-plane clip for a closed 3D polygon against `depth >= nearZ`.
        func clipPolygonNear(_ poly: [V3]) -> [V3] {
            guard poly.count >= 3 else { return [] }
            var out: [V3] = []
            out.reserveCapacity(poly.count + 2)
            var prev = poly[poly.count - 1]
            var prevD = camDepth(prev) - nearZ
            for curr in poly {
                let currD = camDepth(curr) - nearZ
                let prevIn = prevD >= 0
                let currIn = currD >= 0
                if prevIn && currIn {
                    out.append(curr)
                } else if prevIn && !currIn {
                    let t = prevD / (prevD - currD)
                    out.append(prev + (curr - prev) * t)
                } else if !prevIn && currIn {
                    let t = prevD / (prevD - currD)
                    out.append(prev + (curr - prev) * t)
                    out.append(curr)
                }
                prev = curr
                prevD = currD
            }
            return out
        }

        func clipSegmentNear(_ a: V3, _ b: V3) -> (V3, V3)? {
            let da = camDepth(a) - nearZ
            let db = camDepth(b) - nearZ
            if da < 0 && db < 0 { return nil }
            if da >= 0 && db >= 0 { return (a, b) }
            let t = da / (da - db)
            let mid = a + (b - a) * t
            return da >= 0 ? (a, mid) : (mid, b)
        }

        let pal = palette(for: plan.kind)

        // Re-ground path vertices onto `smoothedFloorY` and compute smooth tangents & arc-length.
        let pts = plan.worldPath.map { V3($0.x, floorY, $0.z) }
        var cumDist: [Double] = [0]
        cumDist.reserveCapacity(pts.count)
        for i in 1..<pts.count {
            cumDist.append(cumDist[i - 1] + pts[i - 1].groundDistance(pts[i]))
        }
        let totalLen = max(0.01, cumDist.last ?? 0.01)

        var rights: [V3] = []
        rights.reserveCapacity(pts.count)
        let fallbackRad = pose.heading * .pi / 180.0
        let fallbackFwd = V3(sin(fallbackRad), 0, -cos(fallbackRad))
        for i in pts.indices {
            let prev = pts[max(0, i - 1)]
            let next = pts[min(pts.count - 1, i + 1)]
            var tVec = V3(next.x - prev.x, 0, next.z - prev.z)
            tVec = tVec.length < 1e-4 ? fallbackFwd : tVec.unit
            rights.append(V3(-tVec.z, 0, tVec.x))
        }

        var visibleCenter2D: [CGPoint] = []
        visibleCenter2D.reserveCapacity(pts.count)
        for i in 0..<(pts.count - 1) {
            if let (ca, cb) = clipSegmentNear(pts[i], pts[i + 1]),
               let pa = projectRaw(ca), let pb = projectRaw(cb) {
                if visibleCenter2D.isEmpty { visibleCenter2D.append(pa) }
                visibleCenter2D.append(pb)
            }
        }
        guard let firstC = visibleCenter2D.first, let lastC = visibleCenter2D.last else { return }
        let onScreenCenter = visibleCenter2D.filter { $0.y <= size.height * 1.06 && $0.y >= -size.height * 0.2 }
        let gradStart: CGPoint = {
            if let entry = onScreenCenter.first {
                return CGPoint(x: entry.x, y: min(size.height, entry.y))
            }
            return CGPoint(x: firstC.x, y: min(size.height, firstC.y))
        }()
        let gradEnd: CGPoint = onScreenCenter.last ?? lastC

        let isDoorApproach = (plan.kind == .targetDoorLocked)
        let isStop = (plan.kind == .blockedStop)
        // Single wide, clean Tesla FSD V15 blue floor band (~0.96m wide — zero nested inner lines, rails, curbs, or drawLayer filter textures!).
        let hasStopLine = (plan.stopLineDistanceMeters != nil)
        let baseHalfW: Double = isDoorApproach ? 0.40 : 0.48
        let farEndAlpha: Double = isStop ? 0.62 : (hasStopLine ? 0.56 : (isDoorApproach ? 0.30 : 0.0))

        var left3D: [V3] = []
        var right3D: [V3] = []
        left3D.reserveCapacity(pts.count)
        right3D.reserveCapacity(pts.count)
        for i in pts.indices {
            let s = cumDist[i] / totalLen
            let taper = isDoorApproach ? (1.0 - 0.14 * s) : (1.0 - 0.28 * s * s)
            let w = baseHalfW * taper
            left3D.append(pts[i] - rights[i] * w)
            right3D.append(pts[i] + rights[i] * w)
        }

        let clipped = clipPolygonNear(left3D + right3D.reversed())
        guard clipped.count >= 3 else { return }
        var pts2D: [CGPoint] = []
        pts2D.reserveCapacity(clipped.count)
        for v in clipped {
            guard let p = projectRaw(v) else { return }
            pts2D.append(p)
        }
        var ribbonPath = Path()
        ribbonPath.move(to: pts2D[0])
        for p in pts2D.dropFirst() { ribbonPath.addLine(to: p) }
        ribbonPath.closeSubpath()

        let ribbonGrad = GraphicsContext.Shading.linearGradient(
            Gradient(stops: [
                .init(color: pal.fill.opacity(0.66), location: 0.0),
                .init(color: pal.fill.opacity(0.48), location: 0.54),
                .init(color: pal.fill.opacity(farEndAlpha), location: 1.0)
            ]),
            startPoint: gradStart,
            endPoint: gradEnd
        )
        // Draw directly into Canvas (never wrap huge offscreen-clipped floor polygons in `drawLayer` + `.shadow`
        // whose offscreen filter texture allocation fails silently on Metal!).
        context.fill(ribbonPath, with: ribbonGrad)

        // Minimalist thin red floor stop line ahead of junctions, corners, and walls.
        if hasStopLine, let stopCenter = pts.last, let stopRight = rights.last {
            let farTaper = isDoorApproach ? 0.86 : 0.72
            let lineHalfW = baseHalfW * farTaper * 1.15
            let leftEnd = stopCenter - stopRight * lineHalfW
            let rightEnd = stopCenter + stopRight * lineHalfW
            if let (ca, cb) = clipSegmentNear(leftEnd, rightEnd),
               let pa = projectRaw(ca),
               let pb = projectRaw(cb) {
                var linePath = Path()
                linePath.move(to: pa)
                linePath.addLine(to: pb)
                context.stroke(
                    linePath,
                    with: .color(Color(red: 1.00, green: 0.23, blue: 0.19).opacity(0.92)),
                    style: StrokeStyle(lineWidth: 3.0, lineCap: .round)
                )
            }
        }

        // Single clean translucent floor disc on target doorway lock (only when no stop line is drawn).
        if isDoorApproach && !hasStopLine, let dest = pts.last {
            var disc3D: [V3] = []
            let segs = 28
            for i in 0..<segs {
                let a = Double(i) * (2.0 * .pi / Double(segs))
                disc3D.append(V3(dest.x + cos(a) * 0.36, dest.y, dest.z + sin(a) * 0.36))
            }
            let clippedDisc = clipPolygonNear(disc3D)
            if clippedDisc.count >= 3 {
                let dPts = clippedDisc.compactMap(projectRaw)
                if dPts.count == clippedDisc.count {
                    var discPath = Path()
                    discPath.move(to: dPts[0])
                    dPts.dropFirst().forEach { discPath.addLine(to: $0) }
                    discPath.closeSubpath()
                    context.fill(discPath, with: .color(pal.fill.opacity(0.46)))
                }
            }
        }
    }
}
