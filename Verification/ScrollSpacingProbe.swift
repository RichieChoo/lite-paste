import AppKit
import SwiftUI
import R1Core
import ImageIO

@MainActor enum ScrollSpacingProbeActions {
    static var choose: ((Int) -> Void)?
    static var selectType: ((ClipboardTypeFilter) -> Void)?
    static var snapshot: (() -> ([UUID], UUID?))?
    static var cardViews: [UUID: NSView] = [:]
}

struct ScrollSpacingMarker: NSViewRepresentable {
    let id: UUID
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { ScrollSpacingProbeActions.cardViews[id] = view }
}

@main struct ScrollSpacingProbe {
    @MainActor static func main() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent("lite-paste-spacing-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fixture) }
        let canvas = CGContext(data: nil, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        canvas.setFillColor(NSColor.systemBlue.cgColor); canvas.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
        let count = 2791
        var entries: [ClipboardEntry] = []
        for index in 0..<count {
            let kind = index % 5 == 1 ? "link" : "text"
            var entry = try JSONDecoder().decode(ClipboardEntry.self, from: JSONSerialization.data(withJSONObject: [
                "id": UUID().uuidString, "text": kind == "link" ? "https://example.com/\(index)" : "Synthetic entry \(index)",
                "kind": kind, "createdAt": 1.0, "capturedAt": 1.0, "isFavorite": index % 4 == 0,
                "source": ["name": "Fixture \(index % 12)", "bundleIdentifier": "com.sleepworks.fixture\(index % 12)"]
            ]))
            if index % 127 == 3 {
                let imageData = NSMutableData()
                canvas.setFillColor(NSColor.black.cgColor)
                canvas.fill(CGRect(x: index % 512, y: index / 512, width: 1, height: 1))
                let image = CGImageDestinationCreateWithData(imageData, "public.png" as CFString, 1, nil)!
                CGImageDestinationAddImage(image, canvas.makeImage()!, nil)
                precondition(CGImageDestinationFinalize(image))
                entry.kind = .image
                entry.mediaContent = .image(data: imageData as Data, type: "public.png", name: "Synthetic blue image")
            } else if index % 17 == 2 {
                entry.kind = .file
                entry.mediaContent = .files([URL(fileURLWithPath: "/tmp/lite-paste-synthetic-\(index).txt")])
            }
            entries.append(entry)
        }
        let file = fixture.appendingPathComponent("history.json")
        try JSONEncoder().encode(entries).write(to: file)
        let history = HistoryStore(fileURL: file)
        precondition(history.entries.count == count)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board))
        let controller = QuickPanelController(history: history, monitor: monitor, isolatedDemo: true)
        controller.show()
        guard let window = app.windows.first(where: { $0.identifier?.rawValue == "r1.quickPanel" }), let view = window.contentView else {
            fatalError("Native quick panel not available")
        }
        defer { window.orderOut(nil) }
        func settle(_ milliseconds: Int = 120) async throws {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(milliseconds))
            view.layoutSubtreeIfNeeded()
        }
        func horizontal(_ parent: NSView) -> NSScrollView? {
            if let scroll = parent as? NSScrollView, (scroll.documentView?.bounds.width ?? 0) > scroll.contentView.bounds.width + 1 { return scroll }
            return parent.subviews.lazy.compactMap { horizontal($0) }.first
        }
        func log(_ text: String) {
            FileHandle.standardError.write(Data((text + "\n").utf8))
        }
        func checkFirst(_ label: String) {
            let (ids, selected) = ScrollSpacingProbeActions.snapshot!()
            let first = ids.first!
            let marker = ScrollSpacingProbeActions.cardViews[first]!
            let left = marker.convert(marker.bounds, to: view).minX
            let scroll = horizontal(view)!
            let offset = scroll.contentView.bounds.minX + scroll.contentInsets.left
            log("\(label): count=\(ids.count) firstSelected=\(selected == first) left=\(left) offset=\(offset)")
            precondition(selected == first, "First result must be selected")
            precondition(abs(left - 20) < 1 && abs(offset) < 1, "First card must retain 20pt of actual visible margin at the scroll start")
        }
        func checkDistant(_ id: UUID, _ label: String) {
            let selected = ScrollSpacingProbeActions.snapshot!().1
            let bounds = ScrollSpacingProbeActions.cardViews[id]?.convert(ScrollSpacingProbeActions.cardViews[id]!.bounds, to: view)
            let visible = bounds.map { $0.minX >= 0 && $0.maxX <= view.bounds.width } ?? false
            let offset = horizontal(view).map { $0.contentView.bounds.minX + $0.contentInsets.left } ?? 0
            log("\(label): selected=\(selected == id) fullyVisible=\(visible) offset=\(offset)")
            precondition(selected == id && visible && offset > 100, "The selected distant card must actually be visible")
        }
        try await settle(700)
        checkFirst("Initial")
        for index in 0..<4 {
            let row = 200 + index
            let target = ScrollSpacingProbeActions.snapshot!().0[row]
            ScrollSpacingProbeActions.choose!(row); try await settle(350)
            checkDistant(target, "Distant \(index)")
            controller.toggle()
            try await settle(index == 3 ? 10 : 500)
            controller.show()
            try await settle(650)
            checkFirst("Reopen \(index)")
        }
        let target = ScrollSpacingProbeActions.snapshot!().0[200]
        ScrollSpacingProbeActions.choose!(200); try await settle(350)
        controller.toggle(); try await settle(500)
        controller.show(selecting: target); try await settle(650)
        checkDistant(target, "Explicit same distant selection on reopen")
        ScrollSpacingProbeActions.choose!(0); try await settle(300)
        checkFirst("Return to first")
        for iteration in 0..<5 {
            ScrollSpacingProbeActions.choose!(180 + iteration); try await settle(20)
            ScrollSpacingProbeActions.selectType!(.text); try await settle(20)
            ScrollSpacingProbeActions.selectType!(.all); try await settle(60)
            let final = ScrollSpacingProbeActions.snapshot!().0[201 + iteration]
            ScrollSpacingProbeActions.choose!(201 + iteration); try await settle(320)
            checkDistant(final, "Latest selection \(iteration)")
            let beforeFilter = ScrollSpacingProbeActions.snapshot!().0
            let fixtureKind = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.kind) })
            let farText = (180..<220).first(where: { fixtureKind[beforeFilter[$0]] == .text })!
            ScrollSpacingProbeActions.choose!(farText); try await settle(230)
            ScrollSpacingProbeActions.selectType!(.link); try await settle(270)
            checkFirst("Filtered out the selected text, first link \(iteration)")
            ScrollSpacingProbeActions.selectType!(.all); try await settle(250)
            // A still-matching selected card is kept on the current product. Use
            // the explicit first-card command to inspect the wider result's origin.
            ScrollSpacingProbeActions.choose!(0); try await settle(220)
            checkFirst("First of all results \(iteration)")
        }
        print("Native first-card spacing regression passed")
    }
}
