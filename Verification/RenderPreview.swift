import AppKit
import SwiftUI
import R1Core

/// Renders fixed local fixtures offscreen, without opening a window, activating
/// an app, reading the user's clipboard or sending paste events.
@main struct RenderPreview {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        if CommandLine.arguments.contains("--titles") {
            history.captureMedia(.files([URL(fileURLWithPath: "/tmp/r1-title-preview/movie.mp4")]),
                source: ClipboardSource(name: "Finder", bundleIdentifier: "com.apple.finder"))
            if let entry = history.entries.first { history.rename(entry.id, title: "发布演示视频") }
            history.capture("原始复制的文本仍保持不变。\n重命名只改变卡片名称。")
            if let entry = history.entries.first { history.rename(entry.id, title: "项目记录") }
            history.capture("https://example.com/", source: ClipboardSource(name: "Google Chrome", bundleIdentifier: "com.google.Chrome"))
            if let entry = history.entries.first {
                history.setWebTitle("Example Domain", for: entry.id, expectedText: entry.text)
                history.rename(entry.id, title: "我的项目文档")
            }
            history.capture("https://developer.apple.com/swiftui/", source: ClipboardSource(name: "Safari", bundleIdentifier: "com.apple.Safari"))
            if let entry = history.entries.first { history.setWebTitle("SwiftUI - Apple Developer", for: entry.id, expectedText: entry.text) }
        } else if CommandLine.arguments.contains("--foreground") {
            let sources = [("Google Chrome", "com.google.Chrome"), ("Grapher", "com.apple.grapher"),
                ("IntelliJ IDEA", "com.jetbrains.intellij"), ("Journal", "com.apple.journal"), ("Maps", "com.apple.Maps")]
            for (name, identifier) in sources.reversed() {
                history.capture("\(name)\n正文保持白色，颜色只留在卡头。", source: ClipboardSource(name: name, bundleIdentifier: identifier))
            }
        } else {
        history.capture("SELECT title, created_at\nFROM ideas\nORDER BY created_at DESC;",
                        source: ClipboardSource(name: "终端", bundleIdentifier: "com.apple.Terminal"))
        history.capture("https://developer.apple.com/swiftui/",
                        source: ClipboardSource(name: "Safari", bundleIdentifier: "com.apple.Safari"))
        history.capture("本周计划\n完成 MVP · 收集反馈\n把短暂的想法变成随手可取的卡片。",
                        source: ClipboardSource(name: "备忘录", bundleIdentifier: "com.apple.Notes"))
        history.capture("一张没有来源记录的旧卡片")
        history.capture("https://developer.apple.com/documentation/swiftui",
                        source: ClipboardSource(name: "Google Chrome", bundleIdentifier: "com.google.Chrome"))
        }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let layout = QuickPanelLayout(screenWidth: 1440, screenHeight: 900)
        let root = HStack(spacing: 16) {
            ForEach(Array(history.entries.enumerated()), id: \.element.id) { index, entry in
                ClipboardCardFace(entry: entry, title: entry.kind == .file ? "文件" : (entry.kind == .link ? "链接" : (entry.text.hasPrefix("SELECT") ? "代码" : "文本")),
                    symbol: entry.kind == .file ? "doc" : (entry.kind == .link ? "link" : (entry.text.hasPrefix("SELECT") ? "chevron.left.forwardslash.chevron.right" : "text.alignleft")), code: entry.text.hasPrefix("SELECT"),
                    selected: index == 0, quickNumber: index + 1, layout: layout)
            }
            Spacer(minLength: 0)
        }.padding(20).frame(width: 1440, height: layout.panelHeight)
            .environment(\.colorScheme, .light).environment(\.appearsActive, true)
            .background(Color(red: 0.96, green: 0.95, blue: 0.91))
        let view = NSHostingView(rootView: root)
        view.frame = NSRect(x: 0, y: 0, width: 1440, height: layout.panelHeight)
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw NSError(domain: "Preview", code: 1)
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "Preview", code: 2)
        }
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    }
}
