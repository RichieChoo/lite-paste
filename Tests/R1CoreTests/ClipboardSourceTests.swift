import AppKit
import XCTest
@testable import R1Core

@MainActor final class ClipboardSourceTests: XCTestCase {
    func testCapturedSourceSurvivesRestartAndOwnCopyPreservesIt() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let original = ClipboardSource(name: "Safari", bundleIdentifier: "com.apple.Safari")
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board), sourceProvider: { original })
        monitor.start()
        board.clearContents(); board.setString("source fixture", forType: .string)
        monitor.poll()
        let entry = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(entry.source, original)
        XCTAssertEqual(HistoryStore(fileURL: history.fileURL).entries.first?.source, original)
        XCTAssertTrue(monitor.copy(entry, preserveFormatting: false))
        monitor.poll()
        XCTAssertEqual(history.entries.first?.source, original)
    }

    func testSensitiveClipboardDoesNotInvokeSourceProvider() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var sourceCalls = 0
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board), sourceProvider: {
            sourceCalls += 1
            return ClipboardSource(name: "private source")
        })
        monitor.start()
        let item = NSPasteboardItem()
        item.setString("sensitive", forType: .string)
        item.setString("yes", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        board.clearContents(); board.writeObjects([item]); monitor.poll()
        XCTAssertEqual(sourceCalls, 0)
        XCTAssertTrue(history.entries.isEmpty)
    }
    func testRecaptureUpdatesSourceAndFileSourcesPersist() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let safari = ClipboardSource(name: "Safari", bundleIdentifier: "com.apple.Safari")
        let finder = ClipboardSource(name: "Finder", bundleIdentifier: "com.apple.finder")
        history.capture("same", source: safari)
        let id = try XCTUnwrap(history.entries.first?.id)
        history.capture("same", source: finder)
        XCTAssertEqual(history.entries.first?.id, id)
        XCTAssertEqual(history.entries.first?.source, finder)
        history.captureMedia(.files([directory.appendingPathComponent("fixture.txt")]), source: finder)
        XCTAssertEqual(HistoryStore(fileURL: history.fileURL).entries.first?.source, finder)
    }

    func testSourceMetadataIsBoundedAndLegacyRecordsHaveNoInventedSource() throws {
        XCTAssertNil(ClipboardSource(name: "  ").normalized)
        XCTAssertEqual(ClipboardSource(name: String(repeating: "x", count: 200), bundleIdentifier: "https://invalid").normalized?.name.count, 120)
        XCTAssertNil(ClipboardSource(name: "named", bundleIdentifier: "https://invalid").normalized?.bundleIdentifier)
        let old = Data("""
        {"id":"11111111-1111-1111-1111-111111111111","text":"old","kind":"text","createdAt":0,"capturedAt":0,"isFavorite":false}
        """.utf8)
        XCTAssertNil(try JSONDecoder().decode(ClipboardEntry.self, from: old).source)
    }
}
