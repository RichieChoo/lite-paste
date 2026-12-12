import SwiftUI
import AppKit
import R1Core

@MainActor
final class AppModel: ObservableObject {
    let history: HistoryStore
    let monitor: ClipboardMonitor
    let isolatedDemo: Bool
    let quickPanel: QuickPanelController
    private let titleEnricher: LinkTitleEnricher?
    private var quickShortcut: GlobalQuickShortcut?
    private var reopenObserver: NSObjectProtocol?
    private var timer: Timer?
    private var retentionTimer: Timer?

    init(reopenedForPermissions: Bool = false) {
        #if R1_STORE_FIXTURE
        isolatedDemo = true
        #elseif R1_APP_STORE
        isolatedDemo = false
        #else
        isolatedDemo = ProcessInfo.processInfo.arguments.contains("--isolated-demo")
        #endif
        let fileURL: URL
        let clipboard: AppKitClipboard
        if isolatedDemo {
            let directory = ProcessInfo.processInfo.environment["R1_TEST_DIRECTORY"]
                .map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? FileManager.default.temporaryDirectory.appendingPathComponent("r1-demo-\(UUID().uuidString)")
            fileURL = directory.appendingPathComponent("history.json")
            clipboard = AppKitClipboard(pasteboard: NSPasteboard.withUniqueName())
        } else {
            fileURL = HistoryStore.defaultFileURL
            clipboard = AppKitClipboard(pasteboard: .general, sandboxedFiles: AppDistribution.isStore)
        }
        let isNewDemo = isolatedDemo && !FileManager.default.fileExists(atPath: fileURL.path)
        if isNewDemo {
            // Fixed, non-private fixtures; this path never reads or writes the user's clipboard.
            let now = Date()
            let fixtures = [
                ClipboardEntryFixture(id: "11111111-1111-1111-1111-111111111111", text: "SwiftUI 开发笔记\n把短暂的想法，变成随手可取的卡片。", kind: "text"),
                ClipboardEntryFixture(id: "22222222-2222-2222-2222-222222222222", text: "https://developer.apple.com/swiftui/", kind: "link"),
                ClipboardEntryFixture(id: "33333333-3333-3333-3333-333333333333", text: "本周计划\n完善 MVP · 做好验证 · 记录反馈", kind: "text")
            ]
            let dictionaries: [[String: Any]] = fixtures.map {
                ["id": $0.id, "text": $0.text, "kind": $0.kind,
                 "createdAt": now.timeIntervalSinceReferenceDate, "capturedAt": now.timeIntervalSinceReferenceDate,
                 "isFavorite": false]
            }
            do {
                try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONSerialization.data(withJSONObject: dictionaries).write(to: fileURL, options: .atomic)
            } catch {
                // The actual HistoryStore below reports load/save failures in the same UI as production.
            }
        }
        let legacyFileURL = isolatedDemo || AppDistribution.isStore ? nil : HistoryStore.legacyFileURL
        let loaded = HistoryStore(fileURL: fileURL, legacyFileURL: legacyFileURL)
        history = loaded
        let captureSources = !isolatedDemo
        monitor = ClipboardMonitor(history: loaded, pasteboard: clipboard, sourceProvider: {
            guard captureSources, let app = NSWorkspace.shared.frontmostApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  !["com.apple.systempreferences", "com.apple.systemsettings"].contains(app.bundleIdentifier ?? ""),
                  let name = app.localizedName else { return nil }
            return ClipboardSource(name: name, bundleIdentifier: app.bundleIdentifier)
        })
        // User requested continuous capture without start/pause controls.
        // Test mode remains isolated and does not observe the system clipboard.
        if !isolatedDemo { monitor.start() }
        titleEnricher = isolatedDemo ? nil : LinkTitleEnricher(history: loaded, automatic: !AppDistribution.isStore)
        quickPanel = QuickPanelController(history: loaded, monitor: monitor, isolatedDemo: isolatedDemo,
                                         titleEnricher: titleEnricher)
        let quickPanel = quickPanel
        quickShortcut = isolatedDemo ? nil : GlobalQuickShortcut { quickPanel.toggle() }
        quickPanel.shortcutMessage = quickShortcut?.message
        reopenObserver = DistributedNotificationCenter.default().addObserver(
            forName: AppInstanceCoordinator.reopenNotification, object: AppInstanceCoordinator.bundleID, queue: .main
        ) { [weak quickPanel] _ in
            Task { @MainActor [weak quickPanel] in quickPanel?.show() }
        }
        let monitor = monitor
        timer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak monitor] _ in
            Task { @MainActor [weak monitor] in monitor?.poll() }
        }
        retentionTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak quickPanel] _ in
            Task { @MainActor [weak quickPanel] in quickPanel?.maintainHistory() }
        }
        Task { @MainActor in
            quickPanel.maintainHistory()
            quickPanel.showOnLaunch(reopenedForPermissions: reopenedForPermissions)
        }
    }

    private struct ClipboardEntryFixture {
        let id: String
        let text: String
        let kind: String
    }
}

@main
struct R1App: App {
    private let instanceCoordinator: AppInstanceCoordinator
    @StateObject private var model: AppModel

    init() {
        #if !R1_APP_STORE
        DistributionLaunchCoordinator.redirectIfNeeded()
        #endif
        instanceCoordinator = AppInstanceCoordinator.claimOrActivateExisting()
        // MenuBarExtra content is lazy; create the model before the menu opens
        // so capture and the initial panel do not depend on clicking the icon.
        let model = AppModel(reopenedForPermissions: instanceCoordinator.reopenedForPermissions)
        _model = StateObject(wrappedValue: model)
    }

    var body: some Scene {
        MenuBarExtra(AppBrand.displayName, image: "MenuIcon") {
            MenuControls(quickPanel: model.quickPanel)
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("设置与权限…") { model.quickPanel.showSettings() }
                    .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(replacing: .newItem) {
                Button("快速取用") { model.quickPanel.toggle() }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .help) {
                Button("快捷键说明…") { model.quickPanel.showShortcuts() }
                    .keyboardShortcut("?", modifiers: .command)
                Button("隐私与存储说明…") { model.quickPanel.showPrivacy() }
                Button("设置与权限…") { model.quickPanel.showSettings() }
            }
        }
    }
}

private struct MenuControls: View {
    let quickPanel: QuickPanelController
    var body: some View {
        Button("快速取用  ⌘⇧V") { quickPanel.show() }
        Divider()
        Button("快捷键说明…") { quickPanel.showShortcuts() }
            .keyboardShortcut("?", modifiers: .command)
            .accessibilityIdentifier("menu.shortcuts")
        Button("隐私与存储说明…") { quickPanel.showPrivacy() }
            .accessibilityIdentifier("menu.privacy")
        Button("设置与权限…") { quickPanel.showSettings() }
            .keyboardShortcut(",", modifiers: .command)
            .accessibilityIdentifier("menu.pastePermission")
        Divider()
        Button("退出\(AppBrand.displayName)") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
