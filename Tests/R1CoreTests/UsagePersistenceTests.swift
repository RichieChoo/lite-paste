import XCTest
@testable import R1Core

@MainActor final class UsagePersistenceTests: XCTestCase {
    private func fixture() -> HistoryStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
    }
    func testBatchPersistsChronologicalUsesAndPreservesContent() async throws {
        let store = fixture()
        store.capture("first"); let first = try XCTUnwrap(store.entries.first)
        store.capture("second"); let second = try XCTUnwrap(store.entries.first)
        store.capture("third")
        store.setFavorite([first.id], isFavorite: true)
        let now = Date().addingTimeInterval(10)
        let saved = await store.markUsedAsync([second.id: now, first.id: now.addingTimeInterval(1)])
        XCTAssertTrue(saved)
        XCTAssertEqual(store.entries.map(\.text), ["first", "second", "third"])
        XCTAssertTrue(store.entries[0].isFavorite)
        XCTAssertEqual(store.entries[0].createdAt, first.createdAt)
        XCTAssertEqual(HistoryStore(fileURL: store.fileURL).entries, store.entries)
    }
    func testConcurrentCaptureRenameAndDeleteAreNotOverwritten() async throws {
        let store = fixture()
        store.capture("first"); let first = try XCTUnwrap(store.entries.first)
        store.capture("second"); let second = try XCTUnwrap(store.entries.first)
        var checks = 0
        let saved = await store.markUsedAsync([first.id: Date().addingTimeInterval(10), second.id: Date()], canCommit: {
            checks += 1
            if checks == 2 {
                store.capture("new capture")
                store.rename(first.id, title: "Keep this title")
                store.delete(second.id)
            }
            return true
        })
        XCTAssertTrue(saved)
        XCTAssertEqual(Set(store.entries.map(\.text)), ["first", "new capture"])
        XCTAssertEqual(store.entries.first?.customTitle, "Keep this title")
        XCTAssertEqual(HistoryStore(fileURL: store.fileURL).entries, store.entries)
    }
    func testPanelReopenedDuringEncodingLeavesFileAndEntriesUnchanged() async throws {
        let store = fixture(); store.capture("first")
        let first = try XCTUnwrap(store.entries.first); store.capture("second")
        let before = store.entries; let data = try Data(contentsOf: store.fileURL)
        var checks = 0
        let saved = await store.markUsedAsync([first.id: Date()], canCommit: { checks += 1; return checks == 1 })
        XCTAssertFalse(saved)
        XCTAssertEqual(store.entries, before)
        XCTAssertEqual(try Data(contentsOf: store.fileURL), data)
    }
    func testDelayedUseCannotOverrideANewerCapture() async throws {
        let store = fixture(); store.capture("first")
        let first = try XCTUnwrap(store.entries.first)
        let oldUse = first.capturedAt.addingTimeInterval(-1)
        store.capture("second")
        let before = store.entries
        let saved = await store.markUsedAsync([first.id: oldUse])
        XCTAssertTrue(saved)
        XCTAssertEqual(store.entries, before)
    }
}
