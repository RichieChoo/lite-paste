import AppKit
import SwiftUI
import R1Core

/// Independent UI fixture using the production panel controller, synthetic
/// history and a named pasteboard. No global hotkey, monitor or outgoing paste.
@main struct PanelLifecycleFixture {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        if history.entries.isEmpty {
            history.capture("3"); history.capture("2"); history.capture("1")
        }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board))
        let controller = QuickPanelController(history: history, monitor: monitor, isolatedDemo: true)
        let window = NSWindow(contentRect: NSRect(x: 100, y: 500, width: 480, height: 210),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "r1 · 面板关闭与重开验证"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: LifecycleControls(history: history, monitor: monitor,
            controller: controller, directory: directory))
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        app.run()
        withExtendedLifetime((window, controller, monitor, history)) {}
    }
}

private struct LifecycleControls: View {
    @ObservedObject var history: HistoryStore
    let monitor: ClipboardMonitor
    let controller: QuickPanelController
    let directory: URL
    var body: some View {
        VStack(spacing: 18) {
            Text("顺序：" + history.entries.map(\.text).joined(separator: ","))
                .accessibilityIdentifier("fixture.order")
            Button("取用第二张、关闭并立即重开") {
                controller.show()
                guard history.entries.count > 1 else { return }
                _ = monitor.copy(history.entries[1], preserveFormatting: true)
                controller.toggle() // Start the real animated close.
                controller.show()   // Invalidate that close before completion.
                try? Data("reopened".utf8).write(to: directory.appendingPathComponent("phase.txt"))
            }.accessibilityIdentifier("fixture.race")
            Button("打开面板") { controller.show() }.accessibilityIdentifier("fixture.open")
            Button("关闭面板") { controller.toggle() }.accessibilityIdentifier("fixture.close")
        }.padding(24).frame(width: 480, height: 210)
    }
}
