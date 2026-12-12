import XCTest
@testable import R1Core

@MainActor final class ApplicationFilterTests: XCTestCase {
    private let safari = ClipboardSource(name: "Safari", bundleIdentifier: "com.apple.Safari")
    private let chrome = ClipboardSource(name: "Google Chrome", bundleIdentifier: "com.google.Chrome")
    private func withHistory(_ run: (HistoryStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try run(HistoryStore(fileURL: directory.appendingPathComponent("history.json")))
    }
    func testSourceShortcutCyclesInDisplayedOrderAndWrapsThroughAll() {
        let options = [ClipboardApplicationOption(source: chrome), ClipboardApplicationOption(source: safari), ClipboardApplicationOption(source: nil)]
        var filter = ClipboardApplicationFilter.all
        for expected in options.map(\.id) + [.all] {
            filter = filter.advanced(in: options)
            XCTAssertEqual(filter, expected)
        }
        XCTAssertEqual(ClipboardApplicationFilter.all.advanced(in: []), .all)
        XCTAssertEqual(ClipboardApplicationFilter.name("removed app").advanced(in: options), .all)
    }
    func testApplicationAndTypeQueryFavoritesAreIntersected() throws {
        try withHistory { history in
            history.capture("https://example.com/alpha", source: safari)
            let wanted = try XCTUnwrap(history.entries.first?.id)
            history.setFavorite([wanted], isFavorite: true)
            history.capture("https://example.com/other", source: safari)
            history.capture("alpha text", source: safari)
            history.capture("https://example.com/chrome-alpha", source: chrome)
            let result = history.filtered(query: "alpha", favoritesOnly: true, kind: .link, application: .init(source: safari))
            XCTAssertEqual(result.map(\.id), [wanted])
            XCTAssertEqual(history.filtered(query: "alpha", favoritesOnly: false, application: .init(source: safari)).count, 2)
        }
    }
    func testClearingApplicationPreservesOtherCriteria() throws {
        try withHistory { history in
            history.capture("text", source: safari)
            history.capture("https://example.com/alpha", source: chrome)
            let id = try XCTUnwrap(history.entries.first?.id)
            history.setFavorite([id], isFavorite: true)
            XCTAssertTrue(history.filtered(query: "alpha", favoritesOnly: true, kind: .link, application: .init(source: safari)).isEmpty)
            XCTAssertEqual(history.filtered(query: "alpha", favoritesOnly: true, kind: .link, application: .all).map(\.id), [id])
        }
    }
    func testBundleIdentitySeparatesSameNamedApplicationsAndGroupsRenamedApp() {
        let filter = ClipboardApplicationFilter(source: safari)
        XCTAssertTrue(filter.matches(ClipboardSource(name: "Localized Safari", bundleIdentifier: "com.apple.Safari")))
        XCTAssertFalse(filter.matches(ClipboardSource(name: "Safari", bundleIdentifier: "other.safari")))
        XCTAssertFalse(filter.matches(nil))
        XCTAssertTrue(ClipboardApplicationFilter(source: ClipboardSource(name: "Named App")).matches(ClipboardSource(name: "Named App")))
    }
    func testLegacyUnknownSourceCanBeFilteredWithoutInventingApplication() throws {
        try withHistory { history in
            history.capture("legacy")
            history.capture("known", source: safari)
            XCTAssertEqual(history.filtered(query: "", favoritesOnly: false, application: .unknown).map(\.text), ["legacy"])
            XCTAssertTrue(ClipboardApplicationFilter.all.matches(nil))
        }
    }
    func testApplicationOptionsUseWholeHistoryAndDeduplicateByBundleIdentity() throws {
        try withHistory { history in
            history.capture("old", source: safari)
            history.capture("new", source: ClipboardSource(name: "Safari Localized", bundleIdentifier: "com.apple.Safari"))
            history.capture("other", source: chrome)
            history.capture("legacy")
            let options = history.applicationOptions
            XCTAssertEqual(options.count, 3)
            let option = try XCTUnwrap(options.first { $0.id == .init(source: safari) })
            XCTAssertEqual(option.source?.name, "Safari Localized")
            XCTAssertEqual(option.count, 2)
            XCTAssertEqual(options.last?.id, .unknown)
            _ = history.filtered(query: "nothing", favoritesOnly: true, kind: .image, application: .unknown)
            XCTAssertEqual(history.applicationOptions, options)
        }
    }
}
