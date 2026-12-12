import AppKit
import QuartzCore
import R1Core

/// Replacement in a temporary controller copy only. Never posts system events.
@MainActor final class FixturePasteAccess: DirectPasteAccess {
    static var submitted: Double?
    var authorizationSnapshot: PasteAuthorizationSnapshot { .init(accessibilityTrusted: false, eventPostingAllowed: true) }
    var isAuthorized: Bool { true }
    var ownPID: Int32 { ProcessInfo.processInfo.processIdentifier }
    var frontmostPID: Int32? { -42 }
    func captureDestination() -> Int32? { -42 }
    func requestPostingAuthorization() { fatalError("No permission requests allowed") }
    func isRunning(_ pid: Int32) -> Bool { pid == -42 }
    func isDestinationFocused(_ pid: Int32) -> Bool { isRunning(pid) }
    func activate(_ pid: Int32) -> Bool { fatalError("No external activation allowed") }
    func sendPaste(_ pid: Int32) -> Bool {
        precondition(isRunning(pid))
        precondition(NSApp.windows.first { $0.identifier?.rawValue == "r1.quickPanel" }?.isVisible == false)
        Self.submitted = CACurrentMediaTime()
        return true
    }
}

@main struct DirectPastePanelProbe {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.regular)
        Task { @MainActor in
            do { try await run(); exit(0) }
            catch { print(error); exit(1) }
        }
        NSApp.run()
    }
    @MainActor static func run() async throws {
        let history = HistoryStore(fileURL: URL(fileURLWithPath: CommandLine.arguments[1]))
        precondition(history.entries.count == 2000)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board))
        let controller = QuickPanelController(history: history, monitor: monitor, isolatedDemo: false)
        let host = NSWindow(contentRect: NSRect(x: 100, y: 450, width: 400, height: 100),
            styleMask: [.titled], backing: .buffered, defer: false)
        host.title = "r1 · 隔离粘贴耗时验证"
        host.isReleasedWhenClosed = false
        host.contentView = NSTextField(labelWithString: "仅测试面板与命名剪贴板，不向其他应用粘贴")
        host.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        defer { host.orderOut(nil) }
        var samples: [Double] = []
        for _ in 0..<6 {
            controller.show()
            try await Task.sleep(for: .milliseconds(550))
            let selected = history.entries[100]
            FixturePasteAccess.submitted = nil
            let start = CACurrentMediaTime()
            controller.paste(selected, style: .plain)
            for _ in 0..<500 {
                if FixturePasteAccess.submitted != nil { break }
                try await Task.sleep(for: .milliseconds(2))
            }
            precondition(FixturePasteAccess.submitted != nil)
            samples.append((FixturePasteAccess.submitted! - start) * 1000)
            precondition(board.string(forType: .string) == selected.text)
            for _ in 0..<1000 {
                if history.entries.first?.id == selected.id { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            precondition(history.entries.first?.id == selected.id)
        }
        precondition(samples.max()! < 150, "Panel close must not gate Paste on animation/history writes")
        print("actualPanelCloseToSubmittedMS=\(samples); simulated destination; no global events")
    }
}
