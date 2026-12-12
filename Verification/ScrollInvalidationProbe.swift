import AppKit
import SwiftUI
import R1Core

// Counters are injected into temporary source copies by check-scroll-invalidation.py.
// Production sources never contain instrumentation or test callbacks.
@MainActor enum ScrollProbeStats {
    static var bodies = 0
    static var filters = 0
    static var pushOffset: ((CGFloat) -> Void)?
}

@main struct ScrollInvalidationProbe {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("r1-scroll-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let entries: [[String: Any]] = (0..<200).map { index in
            ["id": UUID().uuidString, "text": "Synthetic scroll fixture \(index)", "kind": "text",
             "createdAt": 1.0, "capturedAt": 1.0, "isFavorite": false]
        }
        try JSONSerialization.data(withJSONObject: entries).write(to: directory.appendingPathComponent("history.json"))
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board))
        let root = QuickPasteView(history: history, monitor: monitor, isolatedDemo: true,
            shortcutMessage: nil, layout: QuickPanelLayout(screenWidth: 1440, screenHeight: 900),
            compactTypeTabs: false, initialSelectionID: nil, requestRename: { _ in },
            requestTitleRefresh: { _ in }, requestClear: {}, pasteEntry: { _, _ in }, dismiss: {})
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 245),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view // Never displayed, activated or sent input events.
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        guard let push = ScrollProbeStats.pushOffset else { fatalError("Fixture did not appear") }
        ScrollProbeStats.bodies = 0; ScrollProbeStats.filters = 0
        for index in 1...120 {
            push(CGFloat(index) * 2)
            try await Task.sleep(for: .milliseconds(9))
            view.layoutSubtreeIfNeeded()
        }
        let result = ["geometryUpdates": 120, "panelBodyEvaluations": ScrollProbeStats.bodies,
                      "historyFilterEvaluations": ScrollProbeStats.filters]
        let data = try JSONSerialization.data(withJSONObject: result, options: .sortedKeys)
        print(String(decoding: data, as: UTF8.self))
        if CommandLine.arguments.contains("--expect-isolated") {
            precondition(ScrollProbeStats.bodies == 0 && ScrollProbeStats.filters == 0,
                         "Scroll-only updates must not rebuild the panel or refilter history")
        }
        window.contentView = nil
    }
}
