import AppKit
import SwiftUI
import R1Core

// This renderer owns only synthetic data and hidden windows. It never reads the
// system clipboard, registers hotkeys, requests permissions or sends input.
@MainActor enum ReleaseMaterialActions { static var apply: ((String) -> Void)?; static var count: (() -> Int)? }

@main struct RenderReleaseMaterials {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        NSImage(named: NSImage.applicationIconName)?.setName(nil)
        NSImage(contentsOfFile: "r1/App/Assets.xcassets/AppIcon.appiconset/icon_128_2x.png")?.setName(NSImage.applicationIconName)
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let fixtures = output.appendingPathComponent("fixtures-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: fixtures, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fixtures) }
        let history = HistoryStore(fileURL: fixtures.appendingPathComponent("history.json"))
        let editor = ClipboardSource(name: "文本编辑", bundleIdentifier: "com.apple.TextEdit")
        let browser = ClipboardSource(name: "Google Chrome", bundleIdentifier: "com.google.Chrome")
        let finder = ClipboardSource(name: "访达", bundleIdentifier: "com.apple.finder")
        history.capture("本周计划\n整理产品反馈\n为下一次灵感，留一点空间。", source: editor)
        if let entry = history.entries.first { history.toggleFavorite(entry.id) }
        history.capture("https://example.org/project", source: browser)
        if let entry = history.entries.first { history.setWebTitle("项目文档", for: entry.id, expectedText: entry.text) }
        history.capture("https://example.com/design", source: browser)
        if let entry = history.entries.first { history.setWebTitle("设计规范", for: entry.id, expectedText: entry.text); history.toggleFavorite(entry.id) }
        history.capture("让复制粘贴保持连贯。\n记录灵感，收集链接，随时取用。", source: editor)
        if let entry = history.entries.first { history.rename(entry.id, title: "项目备忘") }
        let file = fixtures.appendingPathComponent("项目资料.txt")
        try "仅用于截图的示例文件。".write(to: file, atomically: true, encoding: .utf8)
        history.captureMedia(.files([file]), source: finder)
        let iconURL = URL(fileURLWithPath: "r1/App/Assets.xcassets/AppIcon.appiconset/icon_512_2x.png")
        history.captureMedia(.image(data: try Data(contentsOf: iconURL), type: "public.png", name: "图标方案"), source: browser)
        if let entry = history.entries.first { history.toggleFavorite(entry.id) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board))
        let layout = QuickPanelLayout(screenWidth: 1440, screenHeight: 900)
        func panel() -> QuickPasteView {
            QuickPasteView(history: history, monitor: monitor, isolatedDemo: false, shortcutMessage: nil,
                layout: layout, compactTypeTabs: false, initialSelectionID: nil, requestRename: { _ in },
                requestTitleRefresh: { _ in }, requestClear: {}, pasteEntry: { _, _ in fatalError("No paste in renderer") }, dismiss: {})
        }
        NSApp.appearance = NSAppearance(named: .aqua)
        for (fileName, mode, title, caption) in [
            ("01-overview-42.png", "all", "打开，就能开始。", "搜索自动聚焦，首张卡片选中。直接浏览，或输入关键词。"),
            ("02-filter-by-type-42.png", "text", "按类型，找到这一条。", "Tab 切换类型，方向键浏览。随时打字，继续筛选。"),
            ("03-favorites-42.png", "favorites", "常用片段，随手留住。", "收藏文字、链接与图片，用快捷键取回常用内容。")
        ] {
            let root = ReleaseMaterialPage(title: title, caption: caption, panel: AnyView(panel()))
                .environment(\.colorScheme, .light).environment(\.appearsActive, true)
            let (view, window) = makeHost(root, size: NSSize(width: 1440, height: 900))
            try await Task.sleep(for: .milliseconds(350))
            precondition(ReleaseMaterialActions.apply != nil, "Native view did not register fixture state setter")
            ReleaseMaterialActions.apply?(mode)
            try await Task.sleep(for: .milliseconds(650))
            view.layoutSubtreeIfNeeded()
            precondition(ReleaseMaterialActions.count?() == (mode == "text" ? 2 : mode == "favorites" ? 3 : 6), "Screenshot filter state mismatch")
            try capture(view, size: NSSize(width: 1440, height: 900), scale: 1, to: output.appendingPathComponent(fileName))
            window.contentView = nil
        }
        for (name, scheme, appearance) in [("light", ColorScheme.light, NSAppearance.Name.aqua),
                                            ("dark", ColorScheme.dark, NSAppearance.Name.darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            let root = HStack(spacing: 16) {
                ForEach(Array(history.entries.prefix(4).enumerated()), id: \.element.id) { index, entry in
                    ClipboardCardFace(entry: entry,
                        title: entry.kind == .image ? "图片" : entry.kind == .file ? "文件" : entry.kind == .link ? "链接" : "文本",
                        symbol: entry.kind == .image ? "photo" : entry.kind == .file ? "doc" : entry.kind == .link ? "link" : "text.alignleft",
                        code: false, selected: index == 0, quickNumber: index + 1, layout: layout)
                }
            }.padding(20).frame(width: 1008, height: 215)
                .environment(\.colorScheme, scheme).environment(\.appearsActive, true)
                .background(Color(nsColor: .windowBackgroundColor))
            let (view, window) = makeHost(root, size: NSSize(width: 1008, height: 215))
            try await Task.sleep(for: .milliseconds(700))
            view.layoutSubtreeIfNeeded()
            try capture(view, size: NSSize(width: 1008, height: 215), scale: 2, to: output.appendingPathComponent("r1-panel-\(name).png"))
            window.contentView = nil
        }
        NSApp.appearance = NSAppearance(named: .aqua)
        let permission = PastePermissionStatus(check: { false })
        let login = LaunchAtLoginController(service: DemoLoginItemService())
        let retention = HistoryRetentionController(history: history)
        let settings = AppSettingsView(permission: permission, login: login, retention: retention, history: history,
            isolatedDemo: true, openPermissionPage: {}, revealApplication: {}, openLoginItems: {}, onClose: {})
            .environment(\.colorScheme, .light).environment(\.appearsActive, true)
            .background(Color(nsColor: .windowBackgroundColor))
        let (settingsView, settingsWindow) = makeHost(settings, size: NSSize(width: 480, height: 640))
        try await Task.sleep(for: .milliseconds(350))
        try capture(settingsView, size: NSSize(width: 480, height: 640), scale: 2, to: output.appendingPathComponent("settings.png"))
        settingsWindow.contentView = nil
        let selection = HistoryExportSelection(); selection.period = .sevenDays
        let export = HistoryExportOptionsView(selection: selection, entries: history.entries)
            .padding(18).frame(width: 416, height: 126).environment(\.colorScheme, .light).background(Color(nsColor: .windowBackgroundColor))
        let (exportView, exportWindow) = makeHost(export, size: NSSize(width: 416, height: 126))
        try capture(exportView, size: NSSize(width: 416, height: 126), scale: 2, to: output.appendingPathComponent("backup-range.png"))
        exportWindow.contentView = nil
        print("Rendered 3 Store screenshots, current light/dark panel, settings and backup accessory; synthetic data only.")
    }
    @MainActor private static func makeHost<V: View>(_ root: V, size: NSSize) -> (NSHostingView<V>, NSWindow) {
        let view = NSHostingView(rootView: root)
        view.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view // Never ordered on screen or activated.
        view.layoutSubtreeIfNeeded()
        return (view, window)
    }
    @MainActor private static func capture(_ view: NSView, size: NSSize, scale: Int, to url: URL) throws {
        view.layoutSubtreeIfNeeded()
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
            pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }
}

private struct ReleaseMaterialPage: View {
    let title: String
    let caption: String
    let panel: AnyView
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if let icon = NSImage(contentsOfFile: "r1/App/Assets.xcassets/AppIcon.appiconset/icon_128_2x.png") {
                    Image(nsImage: icon).resizable().frame(width: 48, height: 48)
                }
                Text("r1").font(.system(size: 28, weight: .semibold))
                Text("剪贴板").font(.system(size: 16)).foregroundStyle(.secondary)
            }
            Text(title).font(.system(size: 48, weight: .semibold)).padding(.top, 54)
            Text(caption).font(.system(size: 20)).foregroundStyle(.secondary).padding(.top, 18)
            Spacer(minLength: 45)
            panel.frame(width: 1320, height: 245).background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 24)).shadow(color: .black.opacity(0.12), radius: 24, y: 14)
            HStack(spacing: 26) {
                Text("⌘ ⇧ V  唤起"); Text("⌘ 1–9  按序号粘贴"); Text("⇧ Return  纯文本")
            }.font(.system(size: 16)).foregroundStyle(.secondary).padding(.top, 28)
            Spacer(minLength: 45)
        }.padding(60).frame(width: 1440, height: 900)
            .background(LinearGradient(colors: [Color(red: 0.96, green: 0.98, blue: 1), Color(red: 0.89, green: 0.94, blue: 0.99)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}
