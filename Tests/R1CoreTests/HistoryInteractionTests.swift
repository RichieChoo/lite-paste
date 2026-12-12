import XCTest
@testable import R1Core

@MainActor final class HistoryInteractionTests: XCTestCase {
    private func store() -> HistoryStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
    }
    func testResultIdentityAndIndicesSurviveUIReadsAndRefreshAfterEdits() throws {
        let history = store()
        history.capture("first"); history.capture("second")
        let all = history.results(query: "", favoritesOnly: false)
        XCTAssertTrue(all === history.results(query: "  ", favoritesOnly: false))
        XCTAssertEqual(all.ids, history.entries.map(\.id))
        for (index, id) in all.ids.enumerated() { XCTAssertEqual(all.positions[id], index) }
        let filtered = history.results(query: "first", favoritesOnly: false)
        XCTAssertTrue(filtered === history.results(query: "first", favoritesOnly: false))
        XCTAssertTrue(all === history.results(query: "", favoritesOnly: false))
        history.rename(try XCTUnwrap(all.ids.first), title: "Updated")
        let updated = history.results(query: "", favoritesOnly: false)
        XCTAssertFalse(updated === all)
        XCTAssertEqual(all.entries.first?.customTitle, nil, "An in-flight render retains an immutable snapshot")
        XCTAssertEqual(updated.entries.first?.customTitle, "Updated")
        history.delete(Set(updated.ids))
        XCTAssertTrue(history.results(query: "", favoritesOnly: false).ids.isEmpty)
    }
    func testRepeatedFiltersRefreshAfterCaptureRenameFavoriteAndDelete() throws {
        let history = store()
        let source = ClipboardSource(name: " Browser ", bundleIdentifier: "com.example.browser")
        history.capture("https://example.com/a", source: source)
        let id = try XCTUnwrap(history.entries.first?.id)
        let filter = ClipboardApplicationFilter(source: source)
        for _ in 0..<3 { XCTAssertEqual(history.filtered(query: "", favoritesOnly: false, kind: .link, application: filter).map(\.id), [id]) }
        XCTAssertTrue(history.filtered(query: "Renamed", favoritesOnly: false).isEmpty)
        history.rename(id, title: "Renamed")
        XCTAssertEqual(history.filtered(query: "Renamed", favoritesOnly: false).map(\.id), [id])
        XCTAssertTrue(history.filtered(query: "", favoritesOnly: true).isEmpty)
        history.toggleFavorite(id)
        XCTAssertEqual(history.filtered(query: "", favoritesOnly: true).map(\.id), [id])
        history.capture("https://example.com/b", source: source)
        XCTAssertEqual(history.filtered(query: "", favoritesOnly: false, kind: .link, application: filter).count, 2)
        history.delete(id)
        XCTAssertTrue(history.filtered(query: "Renamed", favoritesOnly: false).isEmpty)
        history.clear()
        XCTAssertTrue(history.filtered(query: "", favoritesOnly: false, application: filter).isEmpty)
    }
    func testSourceOptionsRefreshCountsNamesUnknownAndDeletedSources() throws {
        let history = store()
        history.capture("old", source: .init(name: "Old", bundleIdentifier: "com.example.app"))
        XCTAssertEqual(history.applicationOptions.first?.count, 1)
        history.capture("new", source: .init(name: "Localized", bundleIdentifier: "com.example.app"))
        XCTAssertEqual(history.applicationOptions.first?.title, "Localized")
        XCTAssertEqual(history.applicationOptions.first?.count, 2)
        history.capture("unknown", source: .init(name: "  ", bundleIdentifier: "invalid/id"))
        XCTAssertEqual(history.applicationOptions.last?.id, .unknown)
        XCTAssertEqual(history.filtered(query: "", favoritesOnly: false, application: .unknown).map(\.text), ["unknown"])
        history.delete(Set(history.entries.filter { $0.source != nil }.map(\.id)))
        XCTAssertEqual(history.applicationOptions.map(\.id), [.unknown])
        history.clear()
        XCTAssertTrue(history.applicationOptions.isEmpty)
    }
    func testAsyncFavoritesPreserveMixedSelectionAndReload() async throws {
        let history = store()
        history.capture("first"); history.capture("second")
        let ids = Set(history.entries.map(\.id))
        history.toggleFavorite(history.entries[0].id)
        let added = await history.toggleFavoritesAsync(ids)
        XCTAssertTrue(added)
        XCTAssertTrue(history.entries.allSatisfy(\.isFavorite))
        let removed = await history.toggleFavoritesAsync(ids)
        XCTAssertTrue(removed)
        XCTAssertTrue(history.entries.allSatisfy { !$0.isFavorite })
        XCTAssertEqual(HistoryStore(fileURL: history.fileURL).entries, history.entries)
        let permissions = try FileManager.default.attributesOfItem(atPath: history.fileURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(permissions?.intValue, 0o600)
    }
    func testRapidFavoriteTogglesDoNotLoseUpdates() async throws {
        let history = store()
        history.capture("toggle")
        let id = try XCTUnwrap(history.entries.first?.id)
        let tasks = (0..<12).map { _ in Task { await history.toggleFavoritesAsync([id]) } }
        for task in tasks { let saved = await task.value; XCTAssertTrue(saved) }
        XCTAssertFalse(try XCTUnwrap(history.entries.first).isFavorite)
        XCTAssertEqual(HistoryStore(fileURL: history.fileURL).entries, history.entries)
    }
    func testConcurrentFavoriteRequestsDoNotRestoreDeletedCardsOrLoseCaptures() async throws {
        let history = store()
        history.capture("retained"); history.capture("deleted")
        let deleted = history.entries[0].id, retained = history.entries[1].id
        let tasks = (0..<8).map { _ in Task { await history.toggleFavoritesAsync([retained, deleted]) } }
        await Task.yield()
        history.delete(deleted)
        history.capture("new capture")
        history.rename(retained, title: "Renamed while saving")
        for task in tasks { _ = await task.value }
        XCTAssertFalse(history.entries.contains { $0.id == deleted })
        XCTAssertTrue(history.entries.contains { $0.text == "new capture" })
        XCTAssertEqual(history.entries.first { $0.id == retained }?.customTitle, "Renamed while saving")
        XCTAssertEqual(HistoryStore(fileURL: history.fileURL).entries, history.entries)
    }
    func testAsyncFavoriteFailurePreservesMemoryDiskAndFilterResults() async throws {
        let history = store()
        history.capture("existing")
        let before = history.entries
        XCTAssertTrue(history.filtered(query: "", favoritesOnly: true).isEmpty)
        let directory = history.fileURL.deletingLastPathComponent()
        try FileManager.default.removeItem(at: directory)
        try Data("blocking file".utf8).write(to: directory)
        let success = await history.toggleFavoritesAsync(Set(before.map(\.id)))
        XCTAssertFalse(success)
        XCTAssertEqual(history.entries, before)
        XCTAssertTrue(history.filtered(query: "", favoritesOnly: true).isEmpty)
        XCTAssertEqual(try Data(contentsOf: directory), Data("blocking file".utf8))
        XCTAssertNotNil(history.errorMessage)
    }
    func testRetentionDoesNotDeleteACardWithAFavoriteCommitInFlight() async throws {
        let history = store()
        history.capture("protect this favorite")
        let id = try XCTUnwrap(history.entries.first?.id)
        let retention = HistoryRetentionController(history: history)
        let future = Date().addingTimeInterval(3 * 86_400)
        let favorite = Task { await history.toggleFavoritesAsync([id]) }
        for _ in 0..<1000 {
            if history.hasPendingFavoriteChanges || history.entries.first?.isFavorite == true { break }
            await Task.yield()
        }
        XCTAssertTrue(history.hasPendingFavoriteChanges || history.entries.first?.isFavorite == true)
        let applied = retention.apply(retention.preview(.oneDay, at: future))
        XCTAssertTrue(applied)
        let saved = await favorite.value
        XCTAssertTrue(saved)
        XCTAssertTrue(retention.maintain(at: future))
        XCTAssertEqual(history.entries.map(\.id), [id])
        XCTAssertEqual(history.entries.first?.isFavorite, true)
        XCTAssertEqual(HistoryStore(fileURL: history.fileURL).entries, history.entries)
    }
}
