import XCTest
@testable import R1Core

@MainActor final class HistoryRetentionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func fixture() throws -> HistoryStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("r1-retention-" + UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let day: TimeInterval = 86_400
        let entries = [
            ClipboardEntry(id: UUID(), text: "old", kind: .text, createdAt: now.addingTimeInterval(-30 * day), capturedAt: now.addingTimeInterval(-8 * day), isFavorite: false),
            ClipboardEntry(id: UUID(), text: "favorite", kind: .text, createdAt: now.addingTimeInterval(-100 * day), capturedAt: now.addingTimeInterval(-100 * day), isFavorite: true),
            ClipboardEntry(id: UUID(), text: "boundary", kind: .text, createdAt: now.addingTimeInterval(-30 * day), capturedAt: now.addingTimeInterval(-7 * day), isFavorite: false),
            ClipboardEntry(id: UUID(), text: "reused", kind: .text, createdAt: now.addingTimeInterval(-100 * day), capturedAt: now, isFavorite: false)
        ]
        let url = directory.appendingPathComponent("history.json")
        try JSONEncoder().encode(entries).write(to: url)
        return HistoryStore(fileURL: url)
    }
    func testDefaultUnlimitedAndAllSliderStopsAreOrdered() throws {
        let history = try fixture()
        let settings = HistoryRetentionController(history: history)
        XCTAssertEqual(settings.policy, .unlimited)
        XCTAssertEqual(HistoryRetentionPolicy.allCases.map(\.title), ["1 天", "7 天", "14 天", "30 天（一个月）", "一个季度", "1 年", "3 年", "不限"])
        XCTAssertTrue(settings.maintain(at: now))
        XCTAssertEqual(history.entries.count, 4)
    }
    func testCleanupKeepsFavoritesExactBoundaryAndRecentlyReusedEntries() throws {
        let history = try fixture()
        let settings = HistoryRetentionController(history: history)
        let change = settings.preview(.sevenDays, at: now)
        XCTAssertEqual(change.expiredCount, 1)
        XCTAssertEqual(history.entries.count, 4, "Dragging/previewing must not delete anything")
        XCTAssertTrue(settings.apply(change))
        XCTAssertEqual(history.entries.map(\.text), ["favorite", "boundary", "reused"])
        XCTAssertEqual(HistoryStore(fileURL: history.fileURL).entries.map(\.text), ["favorite", "boundary", "reused"])
        let restored = HistoryRetentionController(history: history)
        XCTAssertEqual(restored.policy, .sevenDays)
    }
    func testFavoriteAndRecencyAreRecheckedAfterConfirmationPreview() throws {
        let history = try fixture()
        let settings = HistoryRetentionController(history: history)
        let change = settings.preview(.oneDay, at: now)
        let old = try XCTUnwrap(history.entries.first { $0.text == "old" })
        history.toggleFavorite(old.id)
        let boundary = try XCTUnwrap(history.entries.first { $0.text == "boundary" })
        XCTAssertTrue(history.markUsed(boundary.id, at: now))
        XCTAssertTrue(settings.apply(change))
        XCTAssertEqual(history.entries.count, 4)
    }
    func testMaintenancePrunesAfterTimePassesAndUnfavoritingMakesOldCardEligible() throws {
        let history = try fixture()
        let settings = HistoryRetentionController(history: history)
        XCTAssertTrue(settings.apply(settings.preview(.sevenDays, at: now)))
        let favorite = try XCTUnwrap(history.entries.first { $0.isFavorite })
        history.toggleFavorite(favorite.id)
        XCTAssertTrue(settings.maintain(at: now.addingTimeInterval(86_400)))
        XCTAssertEqual(history.entries.map(\.text), ["reused"])
    }
    func testUnlimitedRestoresNoDeletedCardsAndDoesNotRewriteHistory() throws {
        let history = try fixture()
        let settings = HistoryRetentionController(history: history)
        XCTAssertTrue(settings.apply(settings.preview(.oneDay, at: now)))
        let before = try Data(contentsOf: history.fileURL)
        XCTAssertTrue(settings.apply(settings.preview(.unlimited, at: now)))
        XCTAssertTrue(settings.maintain(at: now.addingTimeInterval(1000 * 86_400)))
        XCTAssertEqual(try Data(contentsOf: history.fileURL), before)
        XCTAssertEqual(history.entries.map(\.text), ["favorite", "reused"])
    }
    func testUnreadableOrFutureSettingsArePreservedAndDoNotDeleteHistory() throws {
        let history = try fixture()
        let url = history.fileURL.deletingLastPathComponent().appendingPathComponent("history-retention.json")
        let bytes = Data("{\"policy\":\"future-policy\"}".utf8)
        try bytes.write(to: url)
        let settings = HistoryRetentionController(history: history)
        XCTAssertNotNil(settings.errorMessage)
        XCTAssertFalse(settings.canChange)
        XCTAssertFalse(settings.maintain(at: now))
        XCTAssertFalse(settings.apply(settings.preview(.oneDay, at: now)))
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        XCTAssertEqual(history.entries.count, 4)
    }
    func testSettingsSaveFailureDoesNotDeleteHistoryOrChangePolicy() throws {
        let history = try fixture()
        let blocked = history.fileURL.deletingLastPathComponent().appendingPathComponent("blocked")
        try Data("not a directory".utf8).write(to: blocked)
        let settings = HistoryRetentionController(history: history, settingsURL: blocked.appendingPathComponent("retention.json"))
        XCTAssertFalse(settings.apply(settings.preview(.oneDay, at: now)))
        XCTAssertEqual(settings.policy, .unlimited)
        XCTAssertEqual(history.entries.count, 4)
        XCTAssertNotNil(settings.errorMessage)
    }
    func testHistorySaveFailurePreservesEntriesAndCanRetryMaintenance() throws {
        let history = try fixture()
        let settings = HistoryRetentionController(history: history)
        try FileManager.default.removeItem(at: history.fileURL)
        try FileManager.default.createDirectory(at: history.fileURL, withIntermediateDirectories: false)
        XCTAssertFalse(settings.apply(settings.preview(.oneDay, at: now)))
        XCTAssertEqual(history.entries.count, 4)
        XCTAssertNotNil(settings.errorMessage)
        try FileManager.default.removeItem(at: history.fileURL)
        XCTAssertTrue(settings.maintain(at: now))
        XCTAssertEqual(history.entries.map(\.text), ["favorite", "reused"])
    }
    func testQuarterAndYearsUseCalendarBoundariesIncludingLeapYear() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let leap = calendar.date(from: DateComponents(year: 2024, month: 2, day: 29, hour: 12))!
        XCTAssertEqual(HistoryRetentionPolicy.year.cutoff(at: leap, calendar: calendar), calendar.date(from: DateComponents(year: 2023, month: 2, day: 28, hour: 12)))
        XCTAssertEqual(HistoryRetentionPolicy.quarter.cutoff(at: leap, calendar: calendar), calendar.date(byAdding: .month, value: -3, to: leap))
        XCTAssertEqual(HistoryRetentionPolicy.threeYears.cutoff(at: leap, calendar: calendar), calendar.date(byAdding: .year, value: -3, to: leap))
        XCTAssertNil(HistoryRetentionPolicy.unlimited.cutoff(at: leap, calendar: calendar))
    }
    func testImageFileAndLinkFavoritesAreProtectedLikeText() throws {
        let history = try fixture()
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aV9sAAAAASUVORK5CYII=")!
        let old = now.addingTimeInterval(-100 * 86_400)
        let media: [(ClipboardEntry.Kind, ClipboardMediaContent?)] = [(.image, .image(data: png, type: "public.png", name: "image")), (.file, .files([URL(fileURLWithPath: "/tmp/synthetic-reference")])), (.link, nil)]
        var entries: [ClipboardEntry] = []
        for (kind, content) in media {
            for favorite in [true, false] {
                entries.append(ClipboardEntry(id: UUID(), text: "\(kind)-\(favorite)", kind: kind, createdAt: old, capturedAt: old, isFavorite: favorite, mediaContent: content))
            }
        }
        // Distinct PNG/file identities are unnecessary here: exercise pruning
        // on independently loaded favorite/nonfavorite stores instead.
        for favorite in [true, false] {
            let selected = entries.filter { $0.isFavorite == favorite }
            try JSONEncoder().encode(selected).write(to: history.fileURL)
            let loaded = HistoryStore(fileURL: history.fileURL)
            XCTAssertEqual(loaded.entries.count, 3)
            let settings = HistoryRetentionController(history: loaded)
            XCTAssertTrue(settings.apply(settings.preview(.oneDay, at: now)))
            XCTAssertEqual(loaded.entries.count, favorite ? 3 : 0)
        }
    }
}
