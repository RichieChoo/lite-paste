import AppKit
import SwiftUI
import R1Core

struct AppSettingsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var permission: PastePermissionStatus
    @ObservedObject var login: LaunchAtLoginController
    @ObservedObject var retention: HistoryRetentionController
    let history: HistoryStore?
    let isolatedDemo: Bool
    let openPermissionPage: () -> Void
    let revealApplication: () -> Void
    let openLoginItems: () -> Void
    let onClose: () -> Void
    let guidance: PastePermissionGuidance

    init(permission: PastePermissionStatus, login: LaunchAtLoginController, retention: HistoryRetentionController, history: HistoryStore? = nil,
         isolatedDemo: Bool, openPermissionPage: @escaping () -> Void, revealApplication: @escaping () -> Void,
         openLoginItems: @escaping () -> Void, onClose: @escaping () -> Void,
         guidance: PastePermissionGuidance = PastePermissionGuidance()) {
        self.permission = permission; self.login = login; self.retention = retention
        self.history = history
        self.isolatedDemo = isolatedDemo; self.openPermissionPage = openPermissionPage
        self.revealApplication = revealApplication; self.openLoginItems = openLoginItems; self.onClose = onClose
        self.guidance = guidance
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSImage(named: NSImage.applicationIconName) ?? NSImage())
                    .resizable().interpolation(.high).frame(width: 36, height: 36)
                Text("设置与权限").font(.title2.bold())
                Spacer()
                if isolatedDemo { Text("演示").font(.caption).foregroundStyle(.secondary) }
            }
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18) {
                    GroupBox("设置") {
                        VStack(alignment: .leading, spacing: 14) {
                            loginSection
                            Divider()
                            HistoryRetentionSection(retention: retention)
                            if let history {
                                Divider()
                                HistoryTransferSection(history: history)
                            }
                        }.padding(10)
                    }
                    GroupBox("权限") { permissionSection.padding(10) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.scrollIndicators(.never)
            HStack {
                Spacer()
                Button("完成", action: onClose).keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("settings.done")
            }
        }.padding(24).frame(minWidth: 460)
            .onExitCommand(perform: onClose)
    }
    private var permissionSection: some View {
        AutoPastePermissionSection(permission: permission, isolated: isolatedDemo,
            openPermissionPage: openPermissionPage,
            revealApplication: revealApplication, guidance: guidance)
    }
    private var loginSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(get: { login.state.isRequested }, set: { value in Task { await login.setEnabled(value) } })) {
                HStack {
                    Label("开机启动", systemImage: "power").font(.system(size: 14, weight: .medium))
                    Spacer()
                }
            }.toggleStyle(.switch).disabled(login.isBusy || !login.state.canChange)
                .accessibilityIdentifier("settings.launchAtLogin")
            if login.state == .requiresInstallation {
                Text("请先移入“应用程序”。").font(.caption).foregroundStyle(.secondary)
            }
            if login.state == .unavailable {
                Text("开机启动暂不可用。").font(.caption).foregroundStyle(.secondary)
            }
            if login.state == .requiresApproval {
                HStack {
                    Text("等待系统确认").font(.caption).foregroundStyle(.secondary)
                    Button("去确认", action: openLoginItems).disabled(isolatedDemo)
                        .accessibilityIdentifier("settings.openLoginItems")
                }
            }
            if let error = login.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
        }
    }
}

/// One native slider; changes commit on release, never on intermediate ticks.
struct HistoryRetentionSection: View {
    @ObservedObject var retention: HistoryRetentionController
    @State private var position: Double
    @State private var isDragging = false
    @State private var pendingChange: HistoryRetentionChange?

    init(retention: HistoryRetentionController) {
        self.retention = retention
        _position = State(initialValue: Double(HistoryRetentionPolicy.allCases.firstIndex(of: retention.policy)!))
    }
    private var selectedPolicy: HistoryRetentionPolicy {
        HistoryRetentionPolicy.allCases[max(0, min(HistoryRetentionPolicy.allCases.count - 1, Int(position.rounded())))]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("历史保留").font(.system(size: 14, weight: .medium))
                Spacer()
                Text(selectedPolicy.title).font(.system(size: 12)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings.retentionValue")
            }
            Slider(value: $position, in: 0...Double(HistoryRetentionPolicy.allCases.count - 1), step: 1,
                onEditingChanged: { editing in
                    isDragging = editing
                    if !editing { proposeChange() }
                }) { Text("历史保留时长") }
                .labelsHidden().disabled(!retention.canChange)
                .accessibilityIdentifier("settings.retentionSlider")
                .accessibilityValue(selectedPolicy.title)
                .help("按最近复制或取用时间保留历史，收藏卡片除外。")
            Text("收藏卡片不参与自动清理").font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("settings.retentionHint")
            if let error = retention.errorMessage {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
        .onChange(of: position) { _, _ in if !isDragging { proposeChange() } }
        .onChange(of: retention.policy) { _, _ in resetPosition() }
        .alert(item: $pendingChange) { change in
            Alert(title: Text("应用保留时长？"),
                message: Text("将保留\(change.policy.title)内的历史，立即删除 \(change.expiredCount) 张过期卡片，无法撤销。按最近复制或取用时间计算，收藏卡片不受影响。"),
                primaryButton: .destructive(Text("应用并清理")) {
                    retention.apply(change)
                    resetPosition()
                }, secondaryButton: .cancel(Text("取消")) { resetPosition() })
        }
    }
    private func proposeChange() {
        guard pendingChange == nil, selectedPolicy != retention.policy else { return }
        let change = retention.preview(selectedPolicy)
        if change.expiredCount > 0 { pendingChange = change }
        else {
            retention.apply(change)
            resetPosition()
        }
    }
    private func resetPosition() {
        position = Double(HistoryRetentionPolicy.allCases.firstIndex(of: retention.policy)!)
    }
}

struct PastePermissionGuidance {
    let majorVersion: Int
    init(majorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion) {
        self.majorVersion = majorVersion
    }
    var permissionName: String { majorVersion >= 27 ? "设备控制和数据访问" : "辅助功能" }
    var settingsPath: String { "系统设置 → 隐私与安全性 → \(permissionName)" }
}

struct AutoPastePermissionSection: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var permission: PastePermissionStatus
    let isolated: Bool
    let openPermissionPage: () -> Void
    let revealApplication: () -> Void
    var guidance: PastePermissionGuidance
    @State private var guide: PastePermissionGuideState

    init(permission: PastePermissionStatus, isolated: Bool, openPermissionPage: @escaping () -> Void,
         revealApplication: @escaping () -> Void, guidance: PastePermissionGuidance = PastePermissionGuidance()) {
        self.permission = permission; self.isolated = isolated
        self.openPermissionPage = openPermissionPage; self.revealApplication = revealApplication
        self.guidance = guidance
        _guide = State(initialValue: PastePermissionGuideState(authorization: permission.authorization))
    }
    private var permissionTitle: String {
        switch permission.authorization {
        case .allowed: "已开启"
        case .denied: "未开启"
        case .unknown: "未确认"
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Button(action: openPermissionPage) {
                HStack {
                    Label("自动粘贴", systemImage: "keyboard").font(.system(size: 14, weight: .medium))
                    Spacer()
                    Text(permissionTitle)
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Toggle("自动粘贴", isOn: .constant(permission.isAuthorized))
                        .labelsHidden().toggleStyle(.switch).allowsHitTesting(false).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(isolated)
                .help("在系统设置中管理自动粘贴权限")
                .accessibilityLabel("自动粘贴")
                .accessibilityValue(permissionTitle)
                .accessibilityIdentifier("settings.permissionToggle")
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    guide.toggle()
                } label: {
                    HStack {
                        Text("如何开启")
                        Spacer()
                        Text(guide.isExpanded ? "收起教程" : "展开教程").foregroundStyle(.secondary)
                        Image(systemName: guide.isExpanded ? "chevron.up" : "chevron.down")
                    }.contentShape(Rectangle()).padding(.vertical, 5)
                }.buttonStyle(.plain)
                    .accessibilityValue(guide.isExpanded ? "已展开" : "已收起")
                    .accessibilityIdentifier("settings.walkthrough.toggle")
                if guide.isExpanded {
                    PermissionWalkthrough(reduceMotion: reduceMotion, revealEnabled: !isolated,
                                          revealApplication: revealApplication, guidance: guidance).padding(.top, 10)
                        .accessibilityIdentifier("settings.walkthrough")
                }
            }.font(.callout)
        }
        .onAppear { guide = PastePermissionGuideState(authorization: permission.authorization) }
        .onChange(of: permission.authorization) { _, value in guide.refresh(authorization: value) }
    }
}

/// Animated explanation only; this never changes a system permission.
struct PermissionWalkthrough: View {
    let reduceMotion: Bool
    let revealEnabled: Bool
    let revealApplication: () -> Void
    let guidance: PastePermissionGuidance
    @State private var cursorAtSwitch = false
    @State private var cursorPressed = false
    @State private var cursorVisible = false
    @State private var switchEnabled = false
    init(reduceMotion: Bool, revealEnabled: Bool = true, revealApplication: @escaping () -> Void = {},
         guidance: PastePermissionGuidance = PastePermissionGuidance()) {
        self.reduceMotion = reduceMotion; self.revealEnabled = revealEnabled
        self.revealApplication = revealApplication; self.guidance = guidance
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(guidance.permissionName).font(.system(size: 12, weight: .medium))
                Spacer()
                Text(reduceMotion ? "步骤示意" : "示意动画").font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            Divider()
            HStack(spacing: 10) {
                Image(nsImage: NSImage(named: NSImage.applicationIconName) ?? NSImage())
                    .resizable().interpolation(.high).frame(width: 30, height: 30)
                Text(AppBrand.displayName).font(.system(size: 14, weight: .semibold))
                Spacer()
                Toggle("允许 \(AppBrand.displayName)", isOn: .constant(reduceMotion || switchEnabled))
                    .labelsHidden().toggleStyle(.switch).fixedSize()
                    .anchorPreference(key: PermissionSwitchBounds.self, value: .bounds) { $0 }
            }.padding(.vertical, 6)
                .overlayPreferenceValue(PermissionSwitchBounds.self) { anchor in
                    if !reduceMotion, let anchor {
                        GeometryReader { geometry in
                            let toggleBounds = geometry[anchor]
                            let target = CGPoint(x: toggleBounds.midX, y: toggleBounds.midY)
                            Circle().strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1.5)
                                .frame(width: 24, height: 24)
                                .scaleEffect(cursorPressed ? 1 : 0.6)
                                .opacity(cursorPressed ? 1 : 0)
                                .position(target)
                            Image(systemName: "cursorarrow").font(.system(size: 23))
                                .foregroundStyle(.black).shadow(color: .white, radius: 1)
                                .scaleEffect(cursorPressed ? 0.86 : 1, anchor: .topLeading)
                                .offset(x: cursorAtSwitch ? target.x : 84,
                                        y: cursorAtSwitch ? target.y : geometry.size.height / 2 + 10)
                                .opacity(cursorVisible ? 1 : 0)
                        }
                    }
                }
            }.allowsHitTesting(false).accessibilityElement(children: .ignore)
                .accessibilityLabel("授权示意：找到 \(AppBrand.displayName)，打开右侧开关，返回应用。动画不会改变系统权限。")
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("找到 \(AppBrand.displayName)，打开右侧开关").font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize()
                Spacer(minLength: 4)
                HStack(spacing: 6) {
                    Text("找不到？").font(.system(size: 11)).foregroundStyle(.secondary)
                    Button("显示应用", action: revealApplication).controlSize(.small).disabled(!revealEnabled)
                        .help("在系统列表点击“＋”，添加 \(AppBrand.displayName)。")
                        .accessibilityIdentifier("settings.revealApplication")
                }.fixedSize()
            }
        }.padding(14).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .task(id: reduceMotion) {
                resetAnimation()
                guard !reduceMotion else { return }
                do {
                    while !Task.isCancelled {
                        withAnimation(.easeOut(duration: 0.15)) { cursorVisible = true }
                        try await Task.sleep(for: .seconds(0.8))
                        withAnimation(.easeInOut(duration: 0.7)) { cursorAtSwitch = true }
                        // Finish travelling, then hover before the visible mouse press.
                        try await Task.sleep(for: .seconds(0.95))
                        withAnimation(.easeOut(duration: 0.12)) { cursorPressed = true }
                        try await Task.sleep(for: .seconds(0.2))
                        withAnimation(.easeInOut(duration: 0.2)) { switchEnabled = true }
                        try await Task.sleep(for: .seconds(0.25))
                        withAnimation(.easeOut(duration: 0.12)) { cursorPressed = false }
                        try await Task.sleep(for: .seconds(1.4))
                        withAnimation(.easeOut(duration: 0.15)) { cursorVisible = false }
                        try await Task.sleep(for: .seconds(0.2))
                        // Reset out of sight; never animate a reverse click or cursor jump.
                        resetAnimation()
                        try await Task.sleep(for: .seconds(0.3))
                    }
                } catch {
                    // Closing/collapsing the guide cancels this sequence.
                }
            }
    }

    private func resetAnimation() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            cursorVisible = false; cursorAtSwitch = false
            cursorPressed = false; switchEnabled = false
        }
    }
}

private struct PermissionSwitchBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}
