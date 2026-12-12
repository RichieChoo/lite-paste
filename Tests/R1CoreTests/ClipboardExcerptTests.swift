import AppKit
import XCTest
@testable import R1Core

final class ClipboardExcerptTests: XCTestCase {
    @MainActor func testReordersSelectedSourcesAndCopiesPlainDraftWithoutCapturingIt() throws {
        let history = HistoryStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("history.json"))
        defer { try? FileManager.default.removeItem(at: history.fileURL.deletingLastPathComponent()) }
        XCTAssertTrue(history.capture("Research notes\nKeep line breaks", source: ClipboardSource(name: "Notes")))
        XCTAssertTrue(history.capture("https://example.com/article", source: ClipboardSource(name: "Safari")))
        let original = history.entries
        let excerpts = original.reversed().compactMap(ClipboardExcerpt.init)
        XCTAssertEqual(excerpts.count, 2)
        let draft = ClipboardExcerpt.assemble(excerpts, includeSources: true)
        XCTAssertEqual(draft, "Research notes\nKeep line breaks\n— Notes\n\nhttps://example.com/article\n— Safari")
        XCTAssertEqual(ClipboardExcerpt.assemble(excerpts.reversed(), includeSources: false),
                       "https://example.com/article\n\nResearch notes\nKeep line breaks")

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let board = AppKitClipboard(pasteboard: pasteboard)
        let monitor = ClipboardMonitor(history: history, pasteboard: board)
        monitor.start()
        XCTAssertTrue(monitor.copyExcerptDraft(draft + "\nClosing note"))
        XCTAssertEqual(board.readText(), draft + "\nClosing note")
        XCTAssertNil(board.readRichContent())
        monitor.poll()
        XCTAssertEqual(history.entries, original)
        XCTAssertFalse(monitor.copyExcerptDraft(" \n "))
        XCTAssertFalse(monitor.copyExcerptDraft(String(repeating: "摘", count: 22_000)))
        XCTAssertEqual(board.readText(), draft + "\nClosing note")
        XCTAssertTrue(ClipboardExcerpt.canCopy(String(repeating: "a", count: ClipboardExcerpt.maximumBytes)))
        XCTAssertFalse(ClipboardExcerpt.canCopy(String(repeating: "a", count: ClipboardExcerpt.maximumBytes + 1)))
        var image = try XCTUnwrap(original.first)
        image.kind = .image
        XCTAssertNil(ClipboardExcerpt(image))
    }
}
