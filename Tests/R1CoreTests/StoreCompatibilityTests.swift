import AppKit
import XCTest
@testable import R1Core

@MainActor final class StoreCompatibilityTests: XCTestCase {
    final class Files: ClipboardFileAccess {
        let urls = [URL(fileURLWithPath: "/tmp/r1-file-one"), URL(fileURLWithPath: "/tmp/r1-file-two")]
        var denied: URL?
        var ended: [URL] = []
        func bookmark(_ url: URL) -> Data? { Data([UInt8(urls.firstIndex(of: url)! + 1)]) }
        func resolve(_ data: Data) -> URL? { data.first.flatMap { $0 > 0 && $0 <= 2 ? urls[Int($0) - 1] : nil } }
        func begin(_ url: URL) -> Bool { url != denied }
        func end(_ url: URL) { ended.append(url) }
        func exists(_ url: URL) -> Bool { true }
    }
    func store() -> HistoryStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return HistoryStore(fileURL: folder.appendingPathComponent("history.json"))
    }
    func testMissingFileAuthorizationPreservesPasteboard() {
        let files = Files(), history = store(), board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let access = AppKitClipboard(pasteboard: board, sandboxedFiles: true, fileAccess: files)
        XCTAssertTrue(history.captureMedia(.files(files.urls)))
        board.setString("unchanged", forType: .string)
        XCTAssertFalse(access.writeEntry(history.entries[0], preserveFormatting: true))
        XCTAssertEqual(board.string(forType: .string), "unchanged")
        XCTAssertNotNil(access.writeFailure)
    }
    func testPartialAuthorizationFailureReleasesScopesWithoutClearingPasteboard() {
        let files = Files(), history = store(), board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        files.denied = files.urls[1]
        XCTAssertTrue(history.captureMedia(.files(files.urls), fileBookmarks: [Data([1]), Data([2])]))
        board.setString("unchanged", forType: .string)
        let access = AppKitClipboard(pasteboard: board, sandboxedFiles: true, fileAccess: files)
        XCTAssertFalse(access.writeEntry(history.entries[0], preserveFormatting: true))
        XCTAssertEqual(files.ended, [files.urls[0]])
        XCTAssertEqual(board.string(forType: .string), "unchanged")
    }
    func testAuthorizedFilesRoundTripAndScopesAreReleased() {
        let files = Files(), history = store(), board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        XCTAssertTrue(history.captureMedia(.files(files.urls), fileBookmarks: [Data([1]), Data([2])]))
        let reloaded = HistoryStore(fileURL: history.fileURL)
        XCTAssertEqual(reloaded.entries[0].fileBookmarks, [Data([1]), Data([2])])
        let access = AppKitClipboard(pasteboard: board, sandboxedFiles: true, fileAccess: files)
        XCTAssertTrue(access.writeEntry(reloaded.entries[0], preserveFormatting: true))
        XCTAssertEqual(files.ended, files.urls)
        XCTAssertEqual((board.readObjects(forClasses: [NSURL.self]) as? [URL]), files.urls)
    }
    func testImportStripsForeignBookmarksAndPreservesExistingFavorite() throws {
        let files = Files(), source = store(), destination = store()
        XCTAssertTrue(source.captureMedia(.files(files.urls), fileBookmarks: [Data([1]), Data([2])]))
        XCTAssertTrue(source.capture("same"))
        XCTAssertTrue(destination.capture("same"))
        let local = destination.entries[0]
        destination.setFavorite([local.id], isFavorite: true)
        XCTAssertTrue(destination.importHistory(try Data(contentsOf: source.fileURL)))
        XCTAssertEqual(destination.entries.count, 2)
        XCTAssertEqual(destination.entries.first(where: { $0.text == "same" })?.id, local.id)
        XCTAssertEqual(destination.entries.first(where: { $0.text == "same" })?.isFavorite, true)
        XCTAssertNil(destination.entries.first(where: { $0.kind == .file })?.fileBookmarks)
    }
    func testMalformedImportIsAtomic() throws {
        let history = store()
        XCTAssertTrue(history.capture("keep"))
        let before = try Data(contentsOf: history.fileURL)
        XCTAssertFalse(history.importHistory(Data("not json".utf8)))
        XCTAssertEqual(try Data(contentsOf: history.fileURL), before)
        XCTAssertEqual(history.entries.map(\.text), ["keep"])
    }
    func testRecaptureCannotReuseOldFileGrantWhenNewBookmarkIsUnavailable() {
        let files = Files(), history = store()
        XCTAssertTrue(history.captureMedia(.files(files.urls), fileBookmarks: [Data([1]), Data([2])]))
        XCTAssertTrue(history.captureMedia(.files(files.urls)))
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertNil(history.entries[0].fileBookmarks)
    }
    func testUnlimitedImportKeepsExistingAndAddsAllDistinctEntries() throws {
        let destination = store(), source = store()
        XCTAssertTrue(destination.capture("local one"))
        XCTAssertTrue(destination.capture("local two"))
        let ids = Set(destination.entries.map(\.id))
        XCTAssertTrue(source.capture("imported one"))
        XCTAssertTrue(source.capture("imported two"))
        XCTAssertTrue(destination.importHistory(try Data(contentsOf: source.fileURL)))
        XCTAssertTrue(Set(destination.entries.map(\.id)).isSuperset(of: ids))
        XCTAssertEqual(destination.entries.count, 4)
    }
    func testManualTitlesDoNotFetchExistingOrNewLinks() async {
        let history = store()
        XCTAssertTrue(history.capture("https://example.com"))
        let fetcher = Fetcher()
        let enricher = LinkTitleEnricher(history: history, fetcher: fetcher, automatic: false)
        XCTAssertTrue(history.capture("https://example.org"))
        for _ in 0..<5 { await Task.yield() }
        let count = await fetcher.count
        XCTAssertEqual(count, 0)
        enricher.refresh(history.entries[0].id)
        for _ in 0..<100 where history.entries[0].webTitle == nil { await Task.yield() }
        let after = await fetcher.count
        XCTAssertEqual(after, 1)
        enricher.stop()
    }
    actor Fetcher: LinkTitleFetching {
        var count = 0
        func title(for url: URL) async -> String? { count += 1; return "Example" }
    }
}
