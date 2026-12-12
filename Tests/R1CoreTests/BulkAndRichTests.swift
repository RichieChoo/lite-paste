import AppKit
import XCTest
@testable import R1Core

@MainActor
final class BulkAndRichTests: XCTestCase {
    func testFavoriteShortcutTogglesSingleAndMixedSelectionAcrossReload() throws {
        let history = store()
        history.capture("first")
        let first = try XCTUnwrap(history.entries.first?.id)
        history.toggleFavorites([first])
        XCTAssertTrue(history.entries[0].isFavorite)
        history.toggleFavorites([first])
        XCTAssertFalse(history.entries[0].isFavorite)
        history.capture("second")
        let second = try XCTUnwrap(history.entries.first?.id)
        history.toggleFavorites([first])
        history.toggleFavorites([first, second])
        XCTAssertTrue(history.entries.allSatisfy(\.isFavorite))
        history.toggleFavorites([first, second])
        XCTAssertTrue(history.entries.allSatisfy { !$0.isFavorite })
        XCTAssertEqual(HistoryStore(fileURL: history.fileURL).entries, history.entries)
        let before = history.entries
        history.toggleFavorites([])
        history.toggleFavorites([UUID()])
        XCTAssertEqual(history.entries, before)
    }
    private func store() -> HistoryStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
    }
    func testCommandToggleAndShiftRangeUseVisibleCards() {
        let ids = (0..<5).map { _ in UUID() }
        XCTAssertEqual(QuickAccessSelection.select(in: ids, current: [ids[0]], clicked: ids[2], anchor: ids[0], mode: .toggle), [ids[0], ids[2]])
        XCTAssertEqual(QuickAccessSelection.select(in: ids, current: [ids[0], ids[2]], clicked: ids[2], anchor: ids[0], mode: .toggle), [ids[0]])
        XCTAssertEqual(QuickAccessSelection.select(in: ids, current: [ids[0]], clicked: ids[3], anchor: ids[1], mode: .range), Set(ids[1...3]))
    }
    func testBatchFavoriteAndDeletePersistOnlySelectedCards() throws {
        let history = store()
        for text in ["one", "two", "three"] { history.capture(text) }
        let selected = Set(history.entries.prefix(2).map(\.id))
        history.setFavorite(selected, isFavorite: true)
        XCTAssertEqual(Set(history.entries.filter(\.isFavorite).map(\.id)), selected)
        history.delete(selected)
        XCTAssertEqual(history.entries.map(\.text), ["one"])
        XCTAssertEqual(HistoryStore(fileURL: history.fileURL).entries.map(\.text), ["one"])
    }
    func testBatchWriteFailureKeepsEveryCardUnchanged() throws {
        let history = store()
        history.capture("one"); history.capture("two")
        let before = history.entries
        try FileManager.default.removeItem(at: history.fileURL.deletingLastPathComponent())
        try Data("occupied".utf8).write(to: history.fileURL.deletingLastPathComponent())
        let ids = Set(before.map(\.id))
        history.setFavorite(ids, isFavorite: true)
        XCTAssertEqual(history.entries, before)
        history.delete(ids)
        XCTAssertEqual(history.entries, before)
    }
    func testRichCaptureSurvivesRestartAndPlainCopyOmitsFormatting() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let rtf = Data("{\\rtf1\\ansi{\\fonttbl{\\f0 Helvetica;}}\\f0\\fs36 \\b Rich\\b0 text}".utf8)
        let html = Data("<span style='font-family:Helvetica;font-size:18pt'><b>Rich</b> text</span>".utf8)
        let item = NSPasteboardItem()
        item.setString("Rich text", forType: .string)
        item.setData(rtf, forType: .rtf); item.setData(html, forType: .html)
        let history = store()
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board))
        monitor.start()
        board.clearContents(); board.writeObjects([item]); monitor.poll()
        let entry = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(entry.richContent?.rtf, rtf)
        XCTAssertEqual(entry.richContent?.html, html)
        XCTAssertEqual(HistoryStore(fileURL: history.fileURL).entries.first?.richContent, entry.richContent)
        XCTAssertTrue(monitor.copy(entry, preserveFormatting: true))
        XCTAssertEqual(board.data(forType: .rtf), rtf)
        XCTAssertEqual(board.data(forType: .html), html)
        XCTAssertTrue(monitor.copy(entry, preserveFormatting: false))
        XCTAssertNil(board.data(forType: .rtf))
        XCTAssertNil(board.data(forType: .html))
        XCTAssertEqual(board.string(forType: .string), "Rich text")
    }
    func testOversizedRichDataIsDroppedWithoutTruncatingPlainText() {
        let history = store()
        history.capture("retained plain text", richContent: ClipboardRichContent(rtf: Data(repeating: 1, count: 65_537)))
        XCTAssertEqual(history.entries.first?.text, "retained plain text")
        XCTAssertNil(history.entries.first?.richContent)
    }
    func testNewPlainCopyReplacesOldFormattingButKeepsFavorite() throws {
        let history = store()
        history.capture("same", richContent: ClipboardRichContent(html: Data("<b>same</b>".utf8)))
        let id = try XCTUnwrap(history.entries.first?.id)
        history.toggleFavorite(id)
        history.capture("same")
        XCTAssertNil(history.entries.first?.richContent)
        XCTAssertTrue(history.entries.first?.isFavorite == true)
        XCTAssertEqual(history.entries.first?.id, id)
    }
    func testOldHistoryWithoutRichFieldsStillLoads() {
        let history = store(); history.capture("legacy")
        let reopened = HistoryStore(fileURL: history.fileURL)
        XCTAssertEqual(reopened.entries.first?.text, "legacy")
        XCTAssertNil(reopened.entries.first?.richContent)
    }

    func testTakingSecondCardWaitsForPanelCloseAndPreservesFormatting() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let history = store()
        let rich = ClipboardRichContent(html: Data("<b style='font-size:18pt'>2</b>".utf8))
        history.capture("3")
        history.capture("2", richContent: rich)
        history.capture("1")
        let second = history.entries[1]
        history.setFavorite([second.id], isFavorite: true)
        let beforeCopy = Date()
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board))
        monitor.setPanelVisible(true)
        XCTAssertTrue(monitor.copy(second, preserveFormatting: false))
        XCTAssertEqual(board.string(forType: .string), "2", "Clipboard must be ready immediately")
        XCTAssertEqual(history.entries.map(\.text), ["1", "2", "3"], "Visible cards must not jump while the panel closes")
        XCTAssertEqual(history.entries[1].capturedAt, second.capturedAt)
        // A new show invalidating an outgoing hide is still visible: no flush.
        monitor.setPanelVisible(true)
        XCTAssertEqual(history.entries.map(\.text), ["1", "2", "3"])
        monitor.setPanelVisible(false)
        for _ in 0..<500 {
            if history.entries.first?.id == second.id { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        XCTAssertEqual(history.entries.map(\.text), ["2", "1", "3"])
        let used = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(used.id, second.id)
        XCTAssertEqual(used.createdAt, second.createdAt)
        XCTAssertGreaterThanOrEqual(used.capturedAt, beforeCopy)
        XCTAssertTrue(used.isFavorite)
        XCTAssertEqual(used.richContent, rich)
        XCTAssertEqual(HistoryStore(fileURL: history.fileURL).entries, history.entries)
        monitor.poll()
        XCTAssertEqual(history.entries.count, 3)
        XCTAssertEqual(history.entries.first?.richContent, rich)
    }

    func testFailedFileCopyDoesNotMoveOrRefreshCard() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let history = store()
        history.captureMedia(.files([URL(fileURLWithPath: NSTemporaryDirectory() + UUID().uuidString + ".mov")]))
        let file = try XCTUnwrap(history.entries.first)
        history.capture("newer text")
        let before = history.entries
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board))
        XCTAssertFalse(monitor.copy(file, preserveFormatting: true))
        XCTAssertEqual(history.entries, before)
    }
}
