import AppKit
import SwiftUI
import R1Core
import ImageIO

// Callbacks are injected only into a temporary copy of QuickPasteView.
@MainActor enum FilterProbeActions {
    static var query: ((String) -> Void)?
    static var focusState: (() -> Bool)?
    static var focus: ((Bool) -> Void)?
    static var stripBodies = 0
    static var faceBodies = 0
    static var type: (() -> Void)?
    static var application: (() -> Void)?
    static var favorites: (() -> Void)?
    static var favorite: (() -> Void)?
    static var reset: (() -> Void)?
    static var selectFirst: (() -> Void)?
    static var selectionState: (() -> (ids: Set<UUID>, anchor: UUID?, error: String?))?
    static var deleteTargets: ((Set<UUID>) -> Void)?
    static var click: ((Int) -> Void)?
    static var key: ((NSEvent, NSWindow) -> Bool)?
    static var snapshot: (() -> (ClipboardTypeFilter, ClipboardApplicationFilter, Bool, [UUID], UUID?))?
}

@main struct FilterInteractionProbe {
    @MainActor private final class InputBoard: ClipboardAccess {
        var accessFailure: String?
        var writeFailure: String?
        var attempts: [String] = []
        var changeCount: Int { 0 }
        var declaredTypes: [String] { [] }
        func readText() -> String? { fatalError("Search must not read the clipboard") }
        func writeText(_ text: String) -> Bool {
            guard writeFailure != nil else { fatalError("Search must not copy") }
            attempts.append(text)
            return false
        }
    }

    @MainActor private static func verifySelectionRecovery(in directory: URL) async throws {
        let history = HistoryStore(fileURL: directory.appendingPathComponent("selection.json"))
        for text in ["C", "B", "A"] { precondition(history.capture(text)) }
        let ids = history.entries.map(\.id)
        history.setFavorite([ids[0], ids[2]], isFavorite: true)
        let board = InputBoard()
        board.writeFailure = "合成文件写入失败"
        let monitor = ClipboardMonitor(history: history, pasteboard: board)
        monitor.start()
        var dismissals = 0
        func root(_ presentation: Int) -> QuickPasteView {
            QuickPasteView(history: history, monitor: monitor, isolatedDemo: false, shortcutMessage: nil,
                layout: QuickPanelLayout(screenWidth: 800, screenHeight: 900), compactTypeTabs: true,
                initialSelectionID: nil, requestRename: { _ in }, requestTitleRefresh: { _ in },
                requestClear: {}, pasteEntry: { _, _ in fatalError("A multi-selection must not paste") },
                dismiss: { dismissals += 1 }, presentationID: presentation)
        }
        let view = NSHostingView(rootView: root(1))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 245),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        defer { window.contentView = nil }
        func settle() async throws {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(120))
            view.layoutSubtreeIfNeeded()
        }
        func key(_ code: UInt16, _ text: String = "", _ flags: NSEvent.ModifierFlags = [],
                 repeating: Bool = false) async throws {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: repeating, keyCode: code)!
            precondition(FilterProbeActions.key?(event, window) == true)
            try await settle()
        }
        try await settle()
        guard let editor = window.firstResponder as? NSTextView, editor.isFieldEditor else {
            fatalError("Expected a native editor before navigation")
        }
        editor.string = "pending edit"
        try await key(36, "\r")
        try await key(18, "1", .command)
        editor.string = ""
        try await settle()
        try await key(124)
        try await key(124, "", .shift)
        let menuTargets = FilterProbeActions.selectionState!().ids
        precondition(menuTargets == [ids[1], ids[2]])
        try await key(36, "\r")
        try await key(18, "1", .command)
        try await key(2, "D", [.command, .shift])
        let filtered = FilterProbeActions.selectionState!()
        precondition(filtered.ids == [ids[2]] && filtered.anchor == ids[2])
        FilterProbeActions.deleteTargets!(menuTargets)
        precondition(history.entries.map(\.id) == ids, "A stale menu must not delete hidden or newly selected cards")
        try await key(123, "", .shift)
        precondition(FilterProbeActions.selectionState!().ids == [ids[0], ids[2]])
        FilterProbeActions.click!(0)
        try await settle()
        precondition(FilterProbeActions.selectionState!().ids == [ids[0]], "Click must exit multi-selection without pasting")
        try await key(124)
        try await key(125)
        // SwiftUI may return focus to NSWindow. The keyboard bridge routes both responders to cards.
        precondition(FilterProbeActions.focusState?() == false && (window.firstResponder is PanelCardFocusView || window.firstResponder === window))
        try await key(8, "c", .command)
        precondition(board.attempts == ["C"] && dismissals == 0)
        precondition(FilterProbeActions.selectionState!().error == board.writeFailure)
        try await key(123)
        precondition(FilterProbeActions.selectionState!().error == nil)
        try await key(125)
        try await key(8, "c", .command)
        precondition(board.attempts == ["C", "A"])
        try await key(53)
        precondition(dismissals == 1)
        view.rootView = root(2)
        try await settle()
        let reopened = FilterProbeActions.selectionState!()
        precondition(reopened.ids == [ids[0]] && reopened.error == nil)
        precondition(FilterProbeActions.snapshot!().3 == ids)
        // Reverse the range: filtering removes the active card B, not the anchor C.
        try await key(125, "", .command)
        try await key(123, "", .shift)
        try await key(2, "D", [.command, .shift])
        precondition(FilterProbeActions.selectionState!().ids == [ids[2]])
        precondition(FilterProbeActions.snapshot!().4 == ids[2], "Navigation must follow C, not unselected A")
        try await key(2, "D", [.command, .shift])
        try await key(126, "", .command)
        try await key(125)
        try await key(51, "\u{8}")
        try await key(51, "\u{8}", repeating: true)
        precondition(history.entries.map(\.id) == Array(ids.dropFirst()))
        history.setFavorite([ids[2]], isFavorite: false)
        try await settle()
        try await key(2, "D", [.command, .shift])
        let empty = FilterProbeActions.snapshot!()
        precondition(empty.2 && empty.3.isEmpty && empty.4 == nil)
        precondition(FilterProbeActions.focusState?() == true)
        try await key(2, "D", [.command, .shift])
        precondition(FilterProbeActions.snapshot!().3 == Array(ids.dropFirst()))
        precondition(FilterProbeActions.selectionState!().ids == [ids[1]])
        print("Filtered range, copy recovery, reopen and held Delete: passed")
    }

    @MainActor private static func verifyNarrowInput(in directory: URL, width: CGFloat) async throws {
        let history = HistoryStore(fileURL: directory.appendingPathComponent("input-\(Int(width)).json"))
        let source = ClipboardSource(name: String(repeating: "合成长来源", count: 12))
        let query = "Synthetic search 输入"
        precondition(history.capture(query, source: source))
        let wanted = history.entries[0].id
        precondition(history.capture("Synthetic other", source: source))
        history.setFavorite(Set(history.entries.map(\.id)), isFavorite: true)
        let board = InputBoard()
        let monitor = ClipboardMonitor(history: history, pasteboard: board)
        let previous = DirectPasteResult.focusChanged.recoveryMessage
        let root = QuickPasteView(history: history, monitor: monitor, isolatedDemo: false,
            shortcutMessage: previous, layout: QuickPanelLayout(screenWidth: Double(width), screenHeight: 900),
            compactTypeTabs: width < 1100, initialSelectionID: nil, requestRename: { _ in },
            requestTitleRefresh: { _ in }, requestClear: {}, pasteEntry: { _, _ in fatalError("Unexpected paste") },
            dismiss: {}, requestExcerptDraft: { _ in })
        board.accessFailure = "Synthetic access denied"
        monitor.start()
        precondition(root.panelError == board.accessFailure, "Current capture failure must outrank a previous paste")
        board.accessFailure = nil
        monitor.start()
        precondition(root.panelError == previous)

        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 245),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        defer { window.contentView = nil }
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        FilterProbeActions.type?()
        FilterProbeActions.application?()
        FilterProbeActions.favorites?()
        try await Task.sleep(for: .milliseconds(250))
        guard let editor = window.firstResponder as? NSTextView, editor.isFieldEditor else {
            fatalError("Combined filters lost the search editor")
        }
        for part in ["S", "ynthetic search ", "输入", "x", ""] {
            if part.isEmpty { editor.deleteBackward(nil) }
            else { editor.insertText(part, replacementRange: editor.selectedRange()) }
            try await Task.sleep(for: .milliseconds(80))
            view.layoutSubtreeIfNeeded()
            let state = FilterProbeActions.snapshot!()
            precondition(window.firstResponder === editor && state.0 == .text &&
                         state.1 == ClipboardApplicationFilter(source: source) && state.2)
            let expected = history.filtered(query: editor.string, favoritesOnly: true,
                kind: .text, application: state.1).map(\.id)
            precondition(state.3 == expected && state.4 == expected.first)
            if part == "x" {
                precondition(editor.string == query + "x" && state.3.isEmpty)
                let right = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 124)!
                precondition(FilterProbeActions.key?(right, window) == false, "No cards: keep native editing")
                precondition(window.firstResponder === editor)
            }
            let inputWidth = editor.enclosingScrollView?.contentSize.width ?? editor.bounds.width
            precondition(inputWidth >= 40, "Native editing area collapsed at \(width) pt")
        }
        precondition(editor.string == query && FilterProbeActions.snapshot?().3 == [wanted])
        print("Offscreen input, combined filters, empty result recovery and error priority: \(width) pt")
    }

    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("r1-filter-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        if CommandLine.arguments.contains("--narrow-input") {
            for width: CGFloat in [800, 1024, 1100] {
                try await verifyNarrowInput(in: directory, width: width)
            }
            try await verifySelectionRecovery(in: directory)
            return
        }
        let imageCount = CommandLine.arguments.contains("--large-images") ? 16 : 0
        var entries: [ClipboardEntry] = []
        var random: UInt64 = 37
        for index in 0..<2000 {
            var entry = try JSONDecoder().decode(ClipboardEntry.self, from: JSONSerialization.data(withJSONObject: [
                "id": UUID().uuidString, "text": "Synthetic card \(index) " + String(repeating: "Local fixture. ", count: 100),
                "kind": index % 3 == 1 ? "link" : "text", "createdAt": 1.0, "capturedAt": 1.0, "isFavorite": index % 5 == 3,
                "source": ["name": "Fixture \(index % 24)", "bundleIdentifier": "com.sleepworks.fixture\(index % 24)"]]))
            if entry.kind == .link { entry.text = "https://example.com/\(index)" }
            if index < imageCount {
                var pixels = [UInt8](repeating: 255, count: 512 * 512 * 4)
                for offset in stride(from: 0, to: pixels.count, by: 4) {
                    random ^= random << 13; random ^= random >> 7; random ^= random << 17
                    pixels[offset] = UInt8(truncatingIfNeeded: random)
                    pixels[offset + 1] = UInt8(truncatingIfNeeded: random >> 8)
                    pixels[offset + 2] = UInt8(truncatingIfNeeded: random >> 16)
                }
                let bytes = NSMutableData()
                let destination = CGImageDestinationCreateWithData(bytes, "public.png" as CFString, 1, nil)!
                pixels.withUnsafeMutableBytes { storage in
                    let context = CGContext(data: storage.baseAddress, width: 512, height: 512, bitsPerComponent: 8,
                        bytesPerRow: 512 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
                }
                precondition(CGImageDestinationFinalize(destination))
                entry.kind = .image; entry.text = "Fixture image \(index)"
                entry.mediaContent = .image(data: bytes as Data, type: "public.png", name: entry.text)
            } else if index % 7 == 0 {
                entry.kind = .file
                entry.mediaContent = .files([URL(fileURLWithPath: "/tmp/synthetic-file-\(index).txt")])
                entry.text = entry.mediaContent!.displayName
            }
            entries.append(entry)
        }
        let file = directory.appendingPathComponent("history.json")
        try JSONEncoder().encode(entries).write(to: file)
        let history = HistoryStore(fileURL: file)
        precondition(history.entries.count == entries.count)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board))
        func root(presentationID: Int = 0, initialSelectionID: UUID? = nil) -> QuickPasteView {
            QuickPasteView(history: history, monitor: monitor, isolatedDemo: true, shortcutMessage: nil,
            layout: QuickPanelLayout(screenWidth: 1440, screenHeight: 900), compactTypeTabs: false,
            initialSelectionID: initialSelectionID, requestRename: { _ in }, requestTitleRefresh: { _ in }, requestClear: {},
            pasteEntry: { _, _ in fatalError("Must not paste") }, dismiss: {}, presentationID: presentationID)
        }
        let view = NSHostingView(rootView: root())
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 245), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view // Never shown or sent system input.
        defer { window.contentView = nil }
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        precondition(FilterProbeActions.type != nil)
        precondition(FilterProbeActions.focusState?() == true, "Opening must focus search")
        precondition((window.firstResponder as? NSTextView)?.isFieldEditor == true, "Opening must focus the native search editor")
        precondition(FilterProbeActions.snapshot?().4 == history.entries.first?.id, "Opening must also select the first card")
        var samples: [String: [Double]] = [:]
        func verifyResults() {
            let (type, application, favorites, ids, selection) = FilterProbeActions.snapshot!()
            let expected = history.filtered(query: "", favoritesOnly: favorites, kind: type.kind, application: application).map(\.id)
            precondition(ids == expected, "Filter results must match the current criteria")
            precondition(selection == nil ? ids.isEmpty : ids.contains(selection!), "Selection must remain in the displayed results")
        }
        func measure(_ name: String, _ action: () -> Void) async throws {
            let start = CACurrentMediaTime()
            action()
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
            view.layoutSubtreeIfNeeded()
            samples[name, default: []].append((CACurrentMediaTime() - start) * 1000)
            verifyResults()
            try await Task.sleep(for: .milliseconds(40))
        }
        try await Task.sleep(for: .milliseconds(300)) // Allow visible resource tasks to settle.
        if let option = CommandLine.arguments.firstIndex(of: "--sample-focus"), CommandLine.arguments.count > option + 1 {
            let sample = Process()
            sample.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
            sample.arguments = [String(ProcessInfo.processInfo.processIdentifier), "2", "1", "-file", CommandLine.arguments[option + 1]]
            sample.standardOutput = FileHandle.nullDevice; sample.standardError = FileHandle.nullDevice
            try sample.run()
            try await Task.sleep(for: .milliseconds(200))
        }
        let stripBefore = FilterProbeActions.stripBodies
        let facesBefore = FilterProbeActions.faceBodies
        for index in 0..<12 {
            try await measure("searchFocus") { FilterProbeActions.focus?(index % 2 == 0) }
        }
        let focusStripBodies = FilterProbeActions.stripBodies - stripBefore
        let focusFaceBodies = FilterProbeActions.faceBodies - facesBefore
        FileHandle.standardOutput.write(Data("searchFocusCardStripBodies=\(focusStripBodies) cardFaceBodies=\(focusFaceBodies)\n".utf8))
        precondition(focusStripBodies == 0 && focusFaceBodies == 0, "Search focus must not reevaluate card content")
        let keyboardHandlers = CommandLine.arguments.contains("--keyboard-handlers")
        func consumedKey(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = [], repeatKey: Bool = false) -> Bool {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: repeatKey, keyCode: code)!
            return FilterProbeActions.key?(event, window) == true
        }
        func key(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = []) {
            precondition(consumedKey(code, text, flags), "Actual local keyboard handler must consume the event")
        }
        FilterProbeActions.focus?(true)
        try await Task.sleep(for: .milliseconds(40))
        key(124, "")
        try await Task.sleep(for: .milliseconds(30))
        precondition(FilterProbeActions.snapshot?().4 == history.entries[1].id)
        precondition(FilterProbeActions.focusState?() == true, "Empty-search navigation keeps typing ready")
        key(48, "\t")
        try await Task.sleep(for: .milliseconds(30))
        precondition(FilterProbeActions.focusState?() == true, "Type switching keeps search focused")
        FilterProbeActions.query?("Synthetic card 11")
        try await Task.sleep(for: .milliseconds(40))
        let queryState = FilterProbeActions.snapshot!()
        let queryResults = history.filtered(query: "Synthetic card 11", favoritesOnly: queryState.2,
            kind: queryState.0.kind, application: queryState.1).map(\.id)
        precondition(!queryResults.isEmpty && queryState.3 == queryResults && queryState.4 == queryResults.first,
                     "Typing after navigation filters immediately and selects the first match")
        FilterProbeActions.query?("")
        FilterProbeActions.reset?()
        try await Task.sleep(for: .milliseconds(50))
        // Exercise the actual view's keyboard closure and native editor. The
        // fixture remains offscreen; all history and clipboard bytes are synthetic.
        let originalEntryIDs = history.entries.map(\.id)
        for mode in 0..<4 {
            FilterProbeActions.reset?()
            FilterProbeActions.query?("")
            FilterProbeActions.focus?(true)
            if mode != 1 { FilterProbeActions.type?() }
            if mode != 0 { FilterProbeActions.application?() }
            if mode == 3 { FilterProbeActions.favorites?() }
            try await Task.sleep(for: .milliseconds(80))
            if mode == 2 {
                FilterProbeActions.focus?(false)
                try await Task.sleep(for: .milliseconds(80))
                let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                view.cacheDisplay(in: view.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])!
                    .write(to: URL(fileURLWithPath: "filter-combined-preview.png"))
                FilterProbeActions.focus?(true)
                try await Task.sleep(for: .milliseconds(80))
            }
            precondition(consumedKey(51, "\u{8}"), "Empty search clears single and combined filters")
            try await Task.sleep(for: .milliseconds(80))
            let cleared = FilterProbeActions.snapshot!()
            precondition(cleared.0 == .all && cleared.1 == .all && !cleared.2)
            precondition(cleared.3 == originalEntryIDs && history.entries.map(\.id) == originalEntryIDs,
                         "Clearing filters must restore results without deleting history")
            precondition(!consumedKey(51, "\u{8}", repeatKey: true), "Continued backspace cannot delete cards")
            precondition(FilterProbeActions.focusState?() == true)
        }
        FilterProbeActions.type?()
        FilterProbeActions.query?("Synthetic")
        try await Task.sleep(for: .milliseconds(80))
        let filteredBeforeEdit = FilterProbeActions.snapshot!()
        precondition(!consumedKey(51, "\u{8}"), "Text backspace stays with the native editor")
        precondition(FilterProbeActions.snapshot!().0 == filteredBeforeEdit.0)
        FilterProbeActions.query?("")
        try await Task.sleep(for: .milliseconds(80))
        for flags: NSEvent.ModifierFlags in [.command, .option, .control, .shift] {
            precondition(!consumedKey(51, "\u{8}", flags), "Modified editing must not clear filters")
        }
        precondition(!consumedKey(117, ""), "Forward-delete must not clear search filters")
        if let editor = window.firstResponder as? NSTextView {
            editor.string = "uncommitted edit"
            precondition(!consumedKey(51, "\u{8}"), "Native editor text wins over a stale empty binding")
            editor.string = ""
        } else { fatalError("Missing search editor") }
        precondition(consumedKey(51, "\u{8}"))
        try await Task.sleep(for: .milliseconds(80))
        verifyResults()
        print("Search backspace: single/combined filters, text edits, repeat, modifiers, forward-delete and stale binding passed")
        for _ in 0..<10 { try await measure("type") { if keyboardHandlers { key(48, "\t") } else { FilterProbeActions.type!() } } }
        for _ in 0..<8 { try await measure("application") { if keyboardHandlers { key(5, "g", [.command, .shift]) } else { FilterProbeActions.application!() } } }
        for _ in 0..<4 { try await measure("favoritesFilter") { if keyboardHandlers { key(2, "d", [.command, .shift]) } else { FilterProbeActions.favorites!() } } }
        FilterProbeActions.reset!()
        try await Task.sleep(for: .milliseconds(80))
        let id = history.entries[0].id
        for _ in 0..<2 {
            let before = history.entries.first { $0.id == id }!.isFavorite
            try await measure("favoriteAction") {
                if keyboardHandlers { FilterProbeActions.selectFirst!(); key(2, "d", .command) }
                else { FilterProbeActions.favorite!() }
            }
            for _ in 0..<500 {
                if history.entries.first(where: { $0.id == id })!.isFavorite != before { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            precondition(history.entries.first { $0.id == id }!.isFavorite != before)
        }
        FilterProbeActions.reset!()
        try await Task.sleep(for: .milliseconds(100))
        FilterProbeActions.selectFirst!()
        for _ in 0..<12 { try await measure("nextCard") { key(124, "") } }
        precondition(FilterProbeActions.snapshot!().4 == history.entries[12].id, "Forward navigation preserves result order")
        for _ in 0..<12 { try await measure("previousCard") { key(123, "") } }
        precondition(FilterProbeActions.snapshot!().4 == history.entries[0].id, "Backward navigation returns to the first card")
        // Exercise a real concurrent mutation while a media-heavy favorite
        // snapshot is being encoded/written on the background worker.
        let favorite = Task { await history.toggleFavoritesAsync([id]) }
        try await Task.sleep(for: .milliseconds(5))
        precondition(history.rename(id, title: "Renamed during background save"))
        let saved = await favorite.value
        precondition(saved && history.entries.first { $0.id == id }?.customTitle == "Renamed during background save")
        precondition(HistoryStore(fileURL: file).entries == history.entries, "Favorite changes must persist")
        FilterProbeActions.focus?(true)
        try await Task.sleep(for: .milliseconds(40))
        guard let editor = window.firstResponder as? NSTextView else { fatalError("Missing native editor") }
        editor.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(editor.hasMarkedText())
        for code: UInt16 in [36, 124, 48, 51] {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
            precondition(FilterProbeActions.key?(event, window) == false, "Composition keys belong to the input method")
        }
        editor.unmarkText()
        view.rootView = root(presentationID: 1)
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(80))
        precondition(FilterProbeActions.focusState?() == true && (window.firstResponder as? NSTextView)?.isFieldEditor == true)
        precondition(FilterProbeActions.snapshot?().3 == history.entries.map(\.id) && FilterProbeActions.snapshot?().4 == history.entries.first?.id,
                     "Reopening clears search, restores all results and selects the first card")
        let restoredID = history.entries[11].id
        FilterProbeActions.query?("Synthetic")
        try await Task.sleep(for: .milliseconds(40))
        view.rootView = root(presentationID: 2, initialSelectionID: restoredID)
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(80))
        precondition(FilterProbeActions.focusState?() == true && FilterProbeActions.snapshot?().4 == restoredID,
                     "Explicit rename/file return selection is preserved alongside search focus")
        print("Initial native search focus + first selection, empty-query navigation, type-to-search and IME key ownership: passed")
        func log(_ text: String) { FileHandle.standardOutput.write(Data((text + "\n").utf8)) }
        log("historyBytes=\((try Data(contentsOf: file)).count) images=\(imageCount) keyboardHandlers=\(keyboardHandlers)")
        for key in samples.keys.sorted() {
            let values = samples[key]!
            log("\(key)MS=\(values) average=\(values.reduce(0,+) / Double(values.count)) max=\(values.max()!)")
        }
        if CommandLine.arguments.contains("--verify") {
            for (key, values) in samples { precondition(values.max()! < 150, "\(key) must not block filtering/layout for 150 ms") }
        }
        log("Type/application/favorites results, selection and favorite persistence: passed")
    }
}
