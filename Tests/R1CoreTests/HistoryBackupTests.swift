import AppKit
import XCTest
@testable import R1Core

@MainActor final class HistoryBackupTests: XCTestCase {
    private func store(_ entries: [ClipboardEntry] = []) throws -> HistoryStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("history.json")
        try JSONEncoder().encode(entries).write(to: url)
        return HistoryStore(fileURL: url)
    }
    private func entry(_ text: String, _ time: Double = 100) -> ClipboardEntry {
        ClipboardEntry(id: UUID(), text: text, kind: .text, createdAt: Date(timeIntervalSince1970: time - 1),
                       capturedAt: Date(timeIntervalSince1970: time), isFavorite: false)
    }
    private func image() -> Data {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        memset(bitmap.bitmapData!, 255, bitmap.bytesPerRow * bitmap.pixelsHigh)
        return bitmap.representation(using: .png, properties: [:])!
    }
    func testJSONRoundTripPreservesExactArrayOrderIncludingEqualTimesAndMetadata() throws {
        var a = entry("a"), b = entry("b"), c = entry("c", 200)
        a.isFavorite = true; b.customTitle = "名称"; c.webTitle = nil
        b.richContent = ClipboardRichContent(rtf: Data("{\\rtf1 hello}".utf8))
        let ordered = [a, b, c] // Deliberately not sorted by time: array order is authoritative.
        let data = try HistoryBackup.encode(ordered)
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: data))
        let target = try store()
        XCTAssertTrue(target.importHistory(data))
        XCTAssertEqual(target.entries, ordered)
        XCTAssertEqual(HistoryStore(fileURL: target.fileURL).entries, ordered)
    }
    func testImagesRoundTripWithoutReencodingAndHaveChecksums() throws {
        let source = try store(), bytes = image()
        XCTAssertTrue(source.captureMedia(.image(data: bytes, type: "public.png", name: "原图.png")))
        let data = try HistoryBackup.encode(source.entries)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual((json["imageSHA256"] as? [String: String])?.count, 1)
        let target = try store()
        XCTAssertTrue(target.importHistory(data))
        XCTAssertEqual(target.entries[0].mediaContent, source.entries[0].mediaContent)
        XCTAssertEqual(HistoryStore(fileURL: target.fileURL).entries[0].mediaContent?.imageData, bytes)
    }
    func testTamperedImageChecksumAndMissingChecksumRejectWholeImport() throws {
        let source = try store()
        source.captureMedia(.image(data: image(), type: "public.png", name: "原图"))
        let data = try HistoryBackup.encode(source.entries)
        for checksums in [[source.entries[0].id.uuidString: "bad"], [:]] {
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            json["imageSHA256"] = checksums
            let target = try store([entry("keep")]), before = try Data(contentsOf: target.fileURL)
            XCTAssertFalse(target.importHistory(try JSONSerialization.data(withJSONObject: json)))
            XCTAssertEqual(try Data(contentsOf: target.fileURL), before)
            XCTAssertNotNil(target.errorMessage)
        }
    }
    func testChangedImageBytesFailEvenWhenReplacementIsAValidImage() throws {
        let source = try store()
        source.captureMedia(.image(data: image(), type: "public.png", name: "original"))
        var document = try XCTUnwrap(JSONSerialization.jsonObject(with: HistoryBackup.encode(source.entries)) as? [String: Any])
        var changed = source.entries
        // A different PNG encoding with the same pixels is still different original data.
        let replacement = NSBitmapImageRep(data: image())!.representation(using: .tiff, properties: [:])!
        changed[0].mediaContent = .image(data: replacement, type: "public.tiff", name: "replacement")
        document["entries"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(changed))
        let target = try store([entry("keep")])
        XCTAssertFalse(target.importHistory(try JSONSerialization.data(withJSONObject: document)))
        XCTAssertEqual(target.entries.map(\.text), ["keep"])
    }
    func testCustomCalendarRangeIncludesWholeEndDayAcrossDST() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let day = calendar.date(from: DateComponents(year: 2024, month: 3, day: 10))!
        let next = calendar.date(byAdding: .day, value: 1, to: day)!
        XCTAssertEqual(next.timeIntervalSince(day), 23 * 3600)
        let range = HistoryExportRange(start: day, end: next)
        let last = entry("last second", next.timeIntervalSince1970 - 1)
        let nextDay = entry("next day", next.timeIntervalSince1970)
        XCTAssertEqual(range.select([nextDay, last]).map(\.text), ["last second"])
    }
    func testLegacyArrayAndDuplicateImportKeepOrderAndExistingValues() throws {
        let a = entry("a"), b = entry("b"), c = entry("c")
        let target = try store([a])
        target.setFavorite([a.id], isFavorite: true)
        XCTAssertTrue(target.importHistory(try JSONEncoder().encode([c, a, b])))
        XCTAssertEqual(target.entries.map(\.text), ["a", "c", "b"])
        XCTAssertTrue(target.entries[0].isFavorite)
        let before = target.entries
        XCTAssertTrue(target.importHistory(try HistoryBackup.encode([c, a, b])))
        XCTAssertEqual(target.entries, before)
    }
    func testMergePreservesEachSequenceAndInterleavesByRecency() throws {
        let local = [entry("l1", 500), entry("l2", 200)]
        let imported = [entry("i1", 400), entry("i2", 200), entry("i3", 100)]
        let target = try store(local)
        XCTAssertTrue(target.importHistory(try HistoryBackup.encode(imported)))
        XCTAssertEqual(target.entries.map(\.text), ["l1", "i1", "l2", "i2", "i3"])
    }
    func testRangeFiltersByLastCaptureRetainsFavoritesAndUsesExclusiveEnd() throws {
        var old = entry("old", 99); old.isFavorite = true
        var start = entry("start", 100); start.createdAt = Date(timeIntervalSince1970: 1)
        let middle = entry("middle", 150), end = entry("end", 200)
        let range = HistoryExportRange(start: Date(timeIntervalSince1970: 100), end: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(range.select([middle, old, end, start]).map(\.text), ["middle", "start"])
        XCTAssertEqual(HistoryExportRange().select([old, end]), [old, end])
    }
    func testPresetCutoffsMatchRetentionIntervalsAndAllHasNoCutoff() throws {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2024, month: 3, day: 31, hour: 12))!
        for (period, days) in [(HistoryExportPeriod.oneDay, 1), (.sevenDays, 7), (.fourteenDays, 14), (.thirtyDays, 30)] {
            XCTAssertEqual(period.range(at: now, calendar: calendar).start, calendar.date(byAdding: .day, value: -days, to: now))
        }
        XCTAssertNil(HistoryExportPeriod.all.range(at: now).start)
    }
    func testUnsupportedVersionCorruptionAndInvalidEntryAreAtomicWithErrors() throws {
        let valid = entry("good")
        var invalid = entry("broken"); invalid.kind = .image
        let newBackup = try HistoryBackup.encode([valid])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: newBackup) as? [String: Any])
        json["version"] = 999
        let cases = [try JSONSerialization.data(withJSONObject: json), Data(newBackup.dropLast()),
                     try JSONEncoder().encode([valid, invalid])]
        for data in cases {
            let target = try store([entry("keep")]), before = try Data(contentsOf: target.fileURL)
            XCTAssertFalse(target.importHistory(data))
            XCTAssertEqual(try Data(contentsOf: target.fileURL), before)
            XCTAssertNotNil(target.errorMessage)
        }
    }
    func testExportStripsBookmarksAndLegacyInvalidDuplicateIsStillRejected() throws {
        let source = try store()
        source.captureMedia(.files([URL(fileURLWithPath: "/tmp/photo.jpg")]), fileBookmarks: [Data([1])])
        let restored = try HistoryBackup.decode(HistoryBackup.encode(source.entries))
        XCTAssertNil(restored[0].fileBookmarks)
        var invalid = source.entries[0]; invalid.mediaContent = nil
        XCTAssertFalse(source.importHistory(try JSONEncoder().encode([invalid])))
        XCTAssertEqual(source.entries.count, 1)
    }
    func testAsyncImportAndConcurrentCaptureBothPersist() async throws {
        let target = try store([entry("local")])
        let data = try HistoryBackup.encode([entry("import", 150)])
        async let result = target.importHistoryAsync(data)
        await Task.yield()
        XCTAssertTrue(target.capture("concurrent"))
        let success = await result
        XCTAssertTrue(success)
        XCTAssertEqual(Set(target.entries.map(\.text)), ["local", "import", "concurrent"])
        XCTAssertEqual(HistoryStore(fileURL: target.fileURL).entries, target.entries)
    }
    func testImportWriteFailureKeepsMemoryAndDisk() throws {
        let target = try store([entry("keep")]), before = target.entries
        try FileManager.default.removeItem(at: target.fileURL)
        try FileManager.default.createDirectory(at: target.fileURL, withIntermediateDirectories: true)
        XCTAssertFalse(target.importHistory(try HistoryBackup.encode([entry("incoming")])))
        XCTAssertEqual(target.entries, before)
        XCTAssertNotNil(target.errorMessage)
    }
}
