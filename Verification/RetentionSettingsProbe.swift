import AppKit
import SwiftUI
import R1Core

/// Native slider and confirmation checks in this process's disposable window.
/// No System Settings, system clipboard, global shortcut or external input.
@main struct RetentionSettingsProbe {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let iconURL = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("r1-xcode/Build/Products/Debug/Lite Paste.app/Contents/Resources/AppIcon.icns")
        if let icon = NSImage(contentsOf: iconURL) {
            NSImage(named: NSImage.applicationIconName)?.setName(nil)
            icon.setName(NSImage.applicationIconName)
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("r1-retention-ui-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date().timeIntervalSinceReferenceDate
        let entries: [[String: Any]] = [("old", false, 8.0), ("favorite", true, 100.0), ("recent", false, 0.0)].map { text, favorite, days in
            ["id": UUID().uuidString, "text": text, "kind": "text", "createdAt": now - days * 86400,
             "capturedAt": now - days * 86400, "isFavorite": favorite]
        }
        let historyURL = directory.appendingPathComponent("history.json")
        try JSONSerialization.data(withJSONObject: entries).write(to: historyURL)
        let history = HistoryStore(fileURL: historyURL)
        let retention = HistoryRetentionController(history: history)
        let root = AppSettingsView(permission: PastePermissionStatus(check: { false }),
            login: LaunchAtLoginController(service: DemoLoginItemService()), retention: retention,
            isolatedDemo: true, openPermissionPage: { fatalError("Must not open permissions") },
            revealApplication: {}, openLoginItems: { fatalError("Must not open login items") }, onClose: {})
            .environment(\.colorScheme, .light).environment(\.appearsActive, true)
            .background(Color(nsColor: .windowBackgroundColor))
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 480, height: 640),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "r1 · 隔离设置验证"
        window.isReleasedWhenClosed = false
        window.contentView = view
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        view.layoutSubtreeIfNeeded()
        defer { window.orderOut(nil); window.contentView = nil }
        func wait(_ label: String, _ condition: @escaping @MainActor () -> Bool) async throws {
            for _ in 0..<150 {
                view.layoutSubtreeIfNeeded()
                if condition() { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            fatalError("Native settings condition timed out: \(label)")
        }
        func drag(from: Double, to index: Double) {
            // Coordinates verified against this fixture's own 480x640 render.
            // Post only to its AppKit event queue; never to the system.
            func point(_ index: Double) -> NSPoint {
                let local = NSPoint(x: 48 + 384 * index / 7, y: view.isFlipped ? 196 : view.bounds.height - 196)
                return view.convert(local, to: nil)
            }
            func event(_ type: NSEvent.EventType, _ index: Double) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: point(index), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
            }
            NSApp.postEvent(event(.leftMouseDragged, index), atStart: false)
            NSApp.postEvent(event(.leftMouseUp, index), atStart: false)
            NSApp.sendEvent(event(.leftMouseDown, from))
            while let next = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: Date(), inMode: .default, dequeue: true) {
                NSApp.sendEvent(next)
            }
        }
        func button(_ title: String, in parent: NSView) -> NSButton? {
            if let item = parent as? NSButton, item.title == title { return item }
            return parent.subviews.lazy.compactMap { button(title, in: $0) }.first
        }
        drag(from: 7, to: 1)
        try await wait("confirmation sheet") { window.attachedSheet != nil }
        precondition(history.entries.count == 3 && retention.policy == .unlimited)
        (button("取消", in: window.attachedSheet!.contentView!) ?? button("Cancel", in: window.attachedSheet!.contentView!))!.performClick(nil)
        try await wait("cancel reset") { window.attachedSheet == nil && retention.policy == .unlimited }
        precondition(history.entries.count == 3 && retention.policy == .unlimited)
        drag(from: 7, to: 1)
        try await wait("confirmation sheet") { window.attachedSheet != nil }
        button("应用并清理", in: window.attachedSheet!.contentView!)!.performClick(nil)
        try await wait("confirm apply") { window.attachedSheet == nil && retention.policy == .sevenDays }
        precondition(history.entries.map(\.text) == ["favorite", "recent"])
        precondition(HistoryRetentionController(history: history).policy == .sevenDays)
        drag(from: 1, to: 7)
        try await wait("unlimited") { retention.policy == .unlimited }
        precondition(history.entries.count == 2 && window.attachedSheet == nil)
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        view.layoutSubtreeIfNeeded()
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("settings-retention.png"))
        print("Native slider, cleanup confirmation/cancel, favorite protection, persistence and unlimited: passed")
    }
}
