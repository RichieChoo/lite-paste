import XCTest
@testable import R1Core

@MainActor
final class HistoryMigrationTests: XCTestCase {
    private func locations() throws -> (URL, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return (root.appendingPathComponent("com.sleepworks.r5/history.json"),
                root.appendingPathComponent("com.sleepworks.r1/history.json"))
    }
    func testLegacyHistoryIsCopiedExactlyAndOriginalIsPreserved() throws {
        let (old, new) = try locations()
        let legacy = HistoryStore(fileURL: old)
        legacy.capture("old card", richContent: ClipboardRichContent(html: Data("<b>old card</b>".utf8)))
        let id = try XCTUnwrap(legacy.entries.first?.id)
        legacy.toggleFavorite(id)
        legacy.rename(id, title: "My card")
        let bytes = try Data(contentsOf: old)
        let migrated = HistoryStore(fileURL: new, legacyFileURL: old)
        XCTAssertEqual(migrated.entries, legacy.entries)
        XCTAssertEqual(try Data(contentsOf: new), bytes)
        XCTAssertTrue(migrated.capture("new card"))
        XCTAssertEqual(try Data(contentsOf: old), bytes)
        XCTAssertEqual(HistoryStore(fileURL: new, legacyFileURL: old).entries, migrated.entries)
        let mode = try FileManager.default.attributesOfItem(atPath: new.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(mode?.intValue, 0o600)
    }
    func testExistingNewHistoryWinsIncludingExplicitlyClearedHistory() throws {
        let (old, new) = try locations()
        let legacy = HistoryStore(fileURL: old); legacy.capture("old")
        let current = HistoryStore(fileURL: new); current.capture("current")
        XCTAssertEqual(HistoryStore(fileURL: new, legacyFileURL: old).entries, current.entries)
        current.clear()
        XCTAssertTrue(HistoryStore(fileURL: new, legacyFileURL: old).entries.isEmpty)
    }
    func testMissingLegacyStartsNormallyButCorruptLegacyBlocksOverwrite() throws {
        let (old, new) = try locations()
        XCTAssertTrue(HistoryStore(fileURL: new, legacyFileURL: old).capture("fresh"))
        try FileManager.default.removeItem(at: new)
        try FileManager.default.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
        let corrupt = Data("broken history".utf8)
        try corrupt.write(to: old)
        let migrated = HistoryStore(fileURL: new, legacyFileURL: old)
        XCTAssertNotNil(migrated.errorMessage)
        XCTAssertFalse(migrated.capture("must not overwrite"))
        XCTAssertEqual(try Data(contentsOf: old), corrupt)
        XCTAssertFalse(FileManager.default.fileExists(atPath: new.path))
    }
}
