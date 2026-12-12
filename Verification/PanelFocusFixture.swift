import AppKit
import SwiftUI
import R1Core

/// Disposable, independently identified window for native UI verification.
/// Named pasteboard and synthetic history only; no global shortcut/monitor,
/// outgoing paste events, network requests, login items or permission requests.
@main struct PanelFocusFixture {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        if history.entries.isEmpty {
            history.capture("本周计划", source: ClipboardSource(name: "Notes", bundleIdentifier: "com.apple.Notes"))
            history.capture("https://example.com/swiftui", source: ClipboardSource(name: "Google Chrome", bundleIdentifier: "com.google.Chrome"))
            history.capture("https://developer.apple.com/swiftui/", source: ClipboardSource(name: "Safari", bundleIdentifier: "com.apple.Safari"))
            history.capture("SwiftUI focus fixture", source: ClipboardSource(name: "Safari", bundleIdentifier: "com.apple.Safari"))
        }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board))
        let root = QuickPasteView(history: history, monitor: monitor, isolatedDemo: true,
            shortcutMessage: nil, layout: QuickPanelLayout(screenWidth: 1440, screenHeight: 900),
            compactTypeTabs: false, initialSelectionID: nil, requestRename: { _ in },
            requestTitleRefresh: { _ in }, requestClear: {},
            pasteEntry: { entry, style in
                if CommandLine.arguments.contains("--copy-selected") {
                    // Keep this independent window visible to observe deferred
                    // ordering. Only its unique pasteboard is written.
                    let copied = monitor.copy(entry, preserveFormatting: style == .formatted)
                    print("Fixture named-board copy: \(copied); no external event sent")
                } else { print("Fixture paste action; no external event sent") }
            }, dismiss: {})
        // Optional room above the strip keeps its source popover inside the
        // fixture screenshot, without exposing any unrelated app window.
        let windowHeight: CGFloat = CommandLine.arguments.contains("--expanded-window") ? 700 : 245
        let window = NSWindow(contentRect: NSRect(x: 100, y: 160, width: 1440, height: windowHeight),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "r1 · 隔离焦点验证"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: root.frame(height: 245).frame(maxHeight: .infinity, alignment: .bottom))
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        app.run()
        withExtendedLifetime((window, monitor, history)) {}
    }
}
