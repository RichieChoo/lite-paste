import AppKit
import SwiftUI
import R1Core
import ImageIO

/// Runs the real show/hide path with disposable history and a named pasteboard.
/// Does not register a global shortcut, capture the clipboard or post input.
@main struct PanelPresentationProbe {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        Task { @MainActor in
            do {
                try await run()
                exit(EXIT_SUCCESS)
            } catch {
                FileHandle.standardError.write(Data("Panel probe failed: \(error)\n".utf8))
                exit(EXIT_FAILURE)
            }
        }
        // AppKit activation and keyboard-focus events require its event loop,
        // not only the Swift async-main executor's CoreFoundation loop.
        app.run()
    }
    @MainActor static func run() async throws {
        // A standalone command-line fixture has no destination app window.
        // Keep one normal window alive so closing the nonactivating panel does
        // not leave AppKit without a keyboard owner between test invocations.
        let host = NSWindow(contentRect: NSRect(x: 80, y: 400, width: 300, height: 80),
            styleMask: [.titled], backing: .buffered, defer: false)
        host.title = "r1 · 隔离面板回归"
        host.isReleasedWhenClosed = false
        host.contentView = NSTextField(labelWithString: "仅使用合成历史与命名剪贴板")
        host.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        defer { host.orderOut(nil) }
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let quit = NSMenuItem(title: "结束验证", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        appMenu.addItem(quit)
        appItem.submenu = appMenu
        menu.addItem(appItem)
        NSApp.mainMenu = menu
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("r1-presentation-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let count = Int(CommandLine.arguments.dropFirst().first ?? "2000") ?? 2000
        let images = CommandLine.arguments.contains("--images")
        let bitmap = images ? CGContext(data: nil, width: 3000, height: 2000, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) : nil
        let entries: [[String: Any]] = (0..<count).map { index in
            var entry: [String: Any] = ["id": UUID().uuidString, "text": "Synthetic card \(index)\n" + String(repeating: "Local performance fixture. ", count: 100),
             "kind": "text", "createdAt": 1.0, "capturedAt": 1.0, "isFavorite": false,
             "source": ["name": "Fixture", "bundleIdentifier": "com.sleepworks.fixture"]]
            if let bitmap {
                bitmap.setFillColor(CGColor(red: CGFloat(index + 1) / CGFloat(count + 1), green: 0.4, blue: 0.7, alpha: 1))
                bitmap.fill(CGRect(x: 0, y: 0, width: 3000, height: 2000))
                bitmap.setFillColor(CGColor(gray: 0, alpha: 1))
                bitmap.fill(CGRect(x: (index % 100) * 24, y: (index / 100) * 24, width: 16, height: 16))
                let bytes = NSMutableData()
                let destination = CGImageDestinationCreateWithData(bytes, "public.png" as CFString, 1, nil)!
                CGImageDestinationAddImage(destination, bitmap.makeImage()!, nil)
                precondition(CGImageDestinationFinalize(destination))
                entry["kind"] = "image"
                entry["mediaContent"] = ["image": ["data": (bytes as Data).base64EncodedString(), "type": "public.png", "name": "Synthetic image \(index)"]]
            }
            return entry
        }
        let file = directory.appendingPathComponent("history.json")
        try JSONSerialization.data(withJSONObject: entries).write(to: file)
        let history = HistoryStore(fileURL: file)
        precondition(history.entries.count == count)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board))
        let controller = QuickPanelController(history: history, monitor: monitor, isolatedDemo: true)
        var samples: [Double] = []
        var firstContent: NSView?
        var reused = true
        for iteration in 0..<6 {
            let start = CACurrentMediaTime()
            controller.show()
            guard let panel = NSApp.windows.first(where: { $0.identifier?.rawValue == "r1.quickPanel" }),
                  let content = panel.contentView else { fatalError("Missing panel") }
            content.layoutSubtreeIfNeeded()
            samples.append((CACurrentMediaTime() - start) * 1000)
            if iteration == 0 { firstContent = content }
            else { reused = reused && content === firstContent }
            try await Task.sleep(for: .milliseconds(550))
            controller.toggle()
            try await Task.sleep(for: .milliseconds(300))
        }
        let result = "entries=\(count) images=\(images) showAndLayoutMS=\(samples) reusedHostingView=\(reused)\n"
        FileHandle.standardOutput.write(Data(result.utf8))
        if CommandLine.arguments.contains("--verify") {
            precondition(reused, "Reopening must reuse the hosting view instead of rebuilding the entire panel")
            let warmAverage = samples.dropFirst().reduce(0, +) / Double(samples.count - 1)
            precondition(warmAverage < 100, "Warm presentation must stay below 100 ms with 2,000 synthetic cards")
        }
        // Timing probes can run without a foreground keyboard grant. Actual
        // keyboard routing uses --verify-focus, or the persistent interactive
        // fixture launched from its own app bundle for real input verification.
        if CommandLine.arguments.contains("--interactive") || CommandLine.arguments.count == 1 {
            controller.show()
            FileHandle.standardOutput.write(Data("Interactive synthetic panel ready; Command-Q ends verification.\n".utf8))
            try await Task.sleep(for: .seconds(300))
            return
        }
        guard CommandLine.arguments.contains("--verify-focus") else {
            controller.show()
            controller.toggle()
            controller.show()
            try await Task.sleep(for: .milliseconds(550))
            precondition(NSApp.windows.first { $0.identifier?.rawValue == "r1.quickPanel" }?.isVisible == true,
                         "A stale close must not hide the reopened panel")
            controller.toggle()
            try await Task.sleep(for: .milliseconds(300))
            FileHandle.standardOutput.write(Data("close/reopen race: passed; keyboard checks require --verify-focus or interactive foreground input\n".utf8))
            return
        }
        // Exercise real local responders, then reopen while the close animation
        // is still pending. This never sends a keyboard event to another app.
        controller.show()
        try await Task.sleep(for: .milliseconds(550))
        let panel = NSApp.windows.first { $0.identifier?.rawValue == "r1.quickPanel" }!
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        func wait(_ description: String, _ condition: @escaping @MainActor () -> Bool) async throws {
            for _ in 0..<150 {
                if condition() { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            fatalError("Timed out waiting for \(description); active=\(NSApp.isActive), visible=\(panel.isVisible), key=\(panel.isKeyWindow), responder=\(String(describing: panel.firstResponder))")
        }
        func send(_ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: code)!
            NSApp.sendEvent(event)
        }
        try await wait("panel search focus") { panel.isKeyWindow && (panel.firstResponder as? NSTextView)?.isFieldEditor == true }
        guard let editor = panel.firstResponder as? NSTextView, editor.isFieldEditor else {
            fatalError("Opening must focus search")
        }
        editor.insertText("Synthetic", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await Task.sleep(for: .milliseconds(100))
        send(2, "d", [.command, .shift]) // Favorites: deliberately leaves no matches.
        try await Task.sleep(for: .milliseconds(100))
        controller.toggle()
        let requested = history.entries[count - 1]
        let restoreStart = CACurrentMediaTime()
        controller.show(preservingDestination: true, selecting: requested.id)
        try await Task.sleep(for: .milliseconds(550))
        let restoreMS = (CACurrentMediaTime() - restoreStart) * 1000
        FileHandle.standardOutput.write(Data("restoreLastCardIncluding550msAnimationWaitMS=\(restoreMS)\n".utf8))
        precondition(restoreMS < 2000, "Restoring a distant selection must not block the main actor for seconds")
        precondition(panel.isVisible && panel.contentView === firstContent, "A stale close must not hide the reopened panel")
        precondition((panel.firstResponder as? NSTextView)?.isFieldEditor == true, "Reopening must restore search focus")
        func scrollView(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap { scrollView($0) }.first
        }
        if let scroll = scrollView(panel.contentView!) {
            precondition(scroll.contentView.bounds.minX > 0, "A requested card at the end must scroll into view")
        }
        func searchField(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap { searchField($0) }.first
        }
        precondition(searchField(panel.contentView!)?.stringValue == "", "Reopening must clear search")
        send(36, "\r") // Return takes the requested card while search stays focused.
        try await wait("requested card copied to named pasteboard") {
            !panel.isVisible && board.string(forType: .string) == requested.text
        }
        precondition(history.entries.count == count, "Return must not delete history")
        controller.toggle()
        try await Task.sleep(for: .milliseconds(300))
        controller.show()
        try await Task.sleep(for: .milliseconds(550))
        if let scroll = scrollView(panel.contentView!) {
            precondition(scroll.contentView.bounds.minX < 1, "A normal reopen must return to the start")
        }
        controller.toggle()
        try await Task.sleep(for: .milliseconds(300))
        FileHandle.standardOutput.write(Data("search/filter/selection/focus reset and close/reopen race: passed\n".utf8))
        controller.show()
        try await wait("panel search focus before help") { panel.isKeyWindow && (panel.firstResponder as? NSTextView)?.isFieldEditor == true }
        send(44, "?", [.command, .shift])
        try await wait("shortcut guide") {
            NSApp.windows.contains { $0.identifier?.rawValue == "r1.shortcuts" && $0.isVisible } && !panel.isVisible
        }
        let shortcuts = NSApp.windows.first { $0.identifier?.rawValue == "r1.shortcuts" }
        precondition(shortcuts?.isVisible == true && !panel.isVisible, "Command-? must open the shortcut guide and dismiss the panel")
        shortcuts?.close()
        FileHandle.standardOutput.write(Data("Command-? native panel routing: passed\n".utf8))
    }
}
