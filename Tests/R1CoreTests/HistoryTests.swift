import XCTest
@testable import R1Core

@MainActor
final class HistoryTests: XCTestCase {
    func testDelayedUseDoesNotOvertakeNewerCaptureOrResurrectDeletedEntry() throws {
        let fileURL = try store().fileURL
        let origin = Date(timeIntervalSince1970: 1_700_000_000)
        // Fixed event times keep this ordering test independent of clock resolution.
        let fixture = [("new", 3.0), ("1", 1.0), ("2", 0.0)].map { text, offset in
            ClipboardEntry(id: UUID(), text: text, kind: .text,
                createdAt: origin.addingTimeInterval(offset),
                capturedAt: origin.addingTimeInterval(offset), isFavorite: false)
        }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(fixture).write(to: fileURL)
        let history = HistoryStore(fileURL: fileURL)
        let second = try XCTUnwrap(history.entries.last)
        let usedAt = origin.addingTimeInterval(2)
        XCTAssertTrue(history.markUsed(second.id, at: usedAt))
        XCTAssertEqual(history.entries.map(\.text), ["new", "2", "1"])
        XCTAssertEqual(history.entries[1].capturedAt, usedAt)
        history.delete([second.id])
        XCTAssertFalse(history.markUsed(second.id, at: usedAt))
        XCTAssertEqual(history.entries.map(\.text), ["new", "1"])
    }
    func testDeferredUpdatesUseActionTimeEvenWhenCallbacksFinishOutOfOrder() throws {
        let history = try store()
        history.capture("2"); let second = try XCTUnwrap(history.entries.first)
        history.capture("1"); let first = try XCTUnwrap(history.entries.first)
        let firstUse = Date().addingTimeInterval(10)
        let secondUse = firstUse.addingTimeInterval(1)
        XCTAssertTrue(history.markUsed(first.id, at: secondUse))
        XCTAssertTrue(history.markUsed(second.id, at: firstUse))
        XCTAssertEqual(history.entries.map(\.text), ["1", "2"])
        XCTAssertTrue(history.markUsed(first.id, at: firstUse))
        XCTAssertEqual(history.entries[0].capturedAt, secondUse, "An older delayed callback must not roll back recency")
    }
    private func store(maxBytes: Int = 65_536) throws -> HistoryStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return HistoryStore(fileURL: directory.appendingPathComponent("history.json"), maxBytes: maxBytes)
    }

    func testCapturePersistsExactTextAcrossRelaunch() throws {
        let store = try store()
        XCTAssertTrue(store.capture("  a useful idea\n"))
        let restored = HistoryStore(fileURL: store.fileURL)
        XCTAssertEqual(restored.entries.map(\.text), ["  a useful idea\n"])
    }

    func testDuplicateMovesToFrontAndPreservesFavoriteAndIdentity() throws {
        let store = try store()
        store.capture("one")
        let first = try XCTUnwrap(store.entries.first)
        store.toggleFavorite(first.id)
        store.capture("two")
        store.capture("one")
        XCTAssertEqual(store.entries.map(\.text), ["one", "two"])
        XCTAssertEqual(store.entries.first?.id, first.id)
        XCTAssertEqual(store.entries.first?.isFavorite, true)
    }

    func testCaptureAndReloadKeepMoreThanTwoHundredCards() throws {
        let store = try store()
        store.capture("keep")
        store.toggleFavorite(try XCTUnwrap(store.entries.first?.id))
        for index in 0..<240 { XCTAssertTrue(store.capture("card \(index)")) }
        XCTAssertEqual(store.entries.count, 241)
        let restored = HistoryStore(fileURL: store.fileURL)
        XCTAssertEqual(restored.entries, store.entries)
        XCTAssertEqual(restored.entries.last?.text, "keep")
        XCTAssertEqual(restored.entries.last?.isFavorite, true)
    }

    func testLoadingLargeExistingHistoryDoesNotTrimOnNextCapture() throws {
        let store = try store()
        let entries = (0..<400).map { index in
            ClipboardEntry(id: UUID(), text: "saved \(index)", kind: .text,
                createdAt: Date(), capturedAt: Date(), isFavorite: index.isMultiple(of: 2))
        }
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: store.fileURL)
        let restored = HistoryStore(fileURL: store.fileURL)
        XCTAssertEqual(restored.entries, entries)
        XCTAssertTrue(restored.capture("new"))
        XCTAssertEqual(restored.entries.count, 401)
        XCTAssertEqual(Array(restored.entries.dropFirst()), entries)
        XCTAssertEqual(HistoryStore(fileURL: store.fileURL).entries, restored.entries)
    }

    func testRejectsEmptyAndOversizedUTF8WithoutSavingPartialText() throws {
        let store = try store(maxBytes: 5)
        XCTAssertFalse(store.capture(" \n"))
        XCTAssertFalse(store.capture("你好"))
        XCTAssertTrue(store.entries.isEmpty)
    }

    func testClassifiesOnlyWholeHTTPURLs() throws {
        let store = try store()
        store.capture("https://example.com/path")
        XCTAssertEqual(store.entries.first?.kind, .link)
        store.capture("read https://example.com")
        XCTAssertEqual(store.entries.first?.kind, .text)
        store.capture("file:///private/file")
        XCTAssertEqual(store.entries.first?.kind, .text)
    }

    func testSearchAndFavoriteFilter() throws {
        let store = try store()
        store.capture("Swift 开发笔记")
        store.toggleFavorite(try XCTUnwrap(store.entries.first?.id))
        store.capture("another note")
        XCTAssertEqual(store.filtered(query: "SWIFT", favoritesOnly: false).count, 1)
        XCTAssertEqual(store.filtered(query: "", favoritesOnly: true).map(\.text), ["Swift 开发笔记"])
    }

    func testDeleteAndClearPersist() throws {
        let store = try store()
        store.capture("one")
        store.capture("two")
        store.delete(try XCTUnwrap(store.entries.first?.id))
        XCTAssertEqual(HistoryStore(fileURL: store.fileURL).entries.map(\.text), ["one"])
        store.clear()
        XCTAssertTrue(HistoryStore(fileURL: store.fileURL).entries.isEmpty)
    }

    func testSaveFailureKeepsExistingMemoryAndShowsError() throws {
        let store = try store()
        store.capture("existing")
        let directory = store.fileURL.deletingLastPathComponent()
        try FileManager.default.removeItem(at: directory)
        try Data("blocking file".utf8).write(to: directory)
        XCTAssertFalse(store.capture("cannot save"))
        XCTAssertEqual(store.entries.map(\.text), ["existing"])
        XCTAssertNotNil(store.errorMessage)
    }

    func testCorruptHistoryIsNotOverwrittenByCapture() throws {
        let store = try store()
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = Data("broken json".utf8)
        try original.write(to: store.fileURL)
        let broken = HistoryStore(fileURL: store.fileURL)
        XCTAssertNotNil(broken.errorMessage)
        XCTAssertFalse(broken.capture("new"))
        XCTAssertEqual(try Data(contentsOf: store.fileURL), original)
    }
}
