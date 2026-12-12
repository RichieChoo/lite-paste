import AppKit
import XCTest
@testable import R1Core

@MainActor
final class MediaClipboardTests: XCTestCase {
    private func fixture() -> (HistoryStore, NSPasteboard, ClipboardMonitor) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let board = NSPasteboard.withUniqueName()
        addTeardownBlock { board.releaseGlobally() }
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        return (history, board, ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board)))
    }
    private func png(_ blue: Bool = false) -> Data {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for y in 0..<2 { for x in 0..<2 {
            let offset = y * bitmap.bytesPerRow + x * 4
            bitmap.bitmapData![offset] = blue ? 0 : 255
            bitmap.bitmapData![offset + 1] = 0
            bitmap.bitmapData![offset + 2] = blue ? 255 : 0
            bitmap.bitmapData![offset + 3] = 255
        } }
        return bitmap.representation(using: .png, properties: [:])!
    }
    func testImageOnlyClipboardPersistsAndCopiesOriginalBytes() throws {
        let (history, board, monitor) = fixture()
        let data = png()
        monitor.start(); board.clearContents(); board.setData(data, forType: .png); monitor.poll()
        let entry = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(entry.kind, .image)
        XCTAssertEqual(entry.mediaContent?.imageData, data)
        let restored = HistoryStore(fileURL: history.fileURL)
        XCTAssertEqual(restored.entries.first?.mediaContent?.imageData, data)
        XCTAssertTrue(monitor.copy(entry, preserveFormatting: true))
        XCTAssertEqual(board.data(forType: .png), data)
        XCTAssertNil(board.string(forType: .string))
    }
    func testPlainImagePasteFallsBackToOriginalImageBytes() throws {
        let (history, board, monitor) = fixture()
        let data = png()
        history.captureMedia(.image(data: data, type: "public.png", name: "图片"))
        let entry = try XCTUnwrap(history.entries.first)
        XCTAssertTrue(monitor.copy(entry, preserveFormatting: false))
        XCTAssertEqual(board.data(forType: .png), data)
        XCTAssertNil(board.string(forType: .string))
    }
    func testFileURLsIncludingVideoCanBeSearchedAndPastedAsFiles() throws {
        let (history, board, monitor) = fixture()
        let url = history.fileURL.deletingLastPathComponent().appendingPathComponent("holiday-video.mp4")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("synthetic file".utf8).write(to: url)
        monitor.start(); board.clearContents(); board.writeObjects([url as NSURL]); monitor.poll()
        let entry = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(entry.kind, .file)
        XCTAssertEqual(history.filtered(query: "holiday", favoritesOnly: false, kind: .file).count, 1)
        XCTAssertTrue(monitor.copy(entry, preserveFormatting: true))
        let copied = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(copied, [url])
        XCTAssertTrue(monitor.copy(entry, preserveFormatting: false))
        XCTAssertEqual(board.string(forType: .string), url.path)
    }
    func testDifferentImagesDoNotCollapseBecauseTheirDisplayTitleMatches() {
        let (history, _, _) = fixture()
        XCTAssertNotEqual(png(false), png(true), "Synthetic images must have different pixels")
        XCTAssertTrue(history.captureMedia(.image(data: png(), type: "public.png", name: "图片")))
        let first = history.entries[0].id
        XCTAssertTrue(history.captureMedia(.image(data: png(), type: "public.png", name: "图片")))
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertEqual(history.entries.first?.id, first)
        XCTAssertTrue(history.captureMedia(.image(data: png(true), type: "public.png", name: "图片")))
        XCTAssertEqual(history.entries.count, 2)
        history.capture("图片")
        XCTAssertEqual(history.entries.count, 3)
    }
    func testMissingFileDoesNotEraseCurrentClipboard() throws {
        let (history, board, monitor) = fixture()
        let url = history.fileURL.deletingLastPathComponent().appendingPathComponent("gone.mov")
        XCTAssertTrue(history.captureMedia(.files([url])))
        board.setString("keep me", forType: .string)
        XCTAssertFalse(monitor.copy(try XCTUnwrap(history.entries.first), preserveFormatting: true))
        XCTAssertEqual(board.string(forType: .string), "keep me")
    }
    func testInvalidOrOversizedImageNeverEntersHistory() {
        let (history, _, _) = fixture()
        XCTAssertFalse(history.captureMedia(.image(data: Data("invalid".utf8), type: "public.png", name: "图片")))
        XCTAssertFalse(history.captureMedia(.image(data: Data(repeating: 0, count: 10 * 1024 * 1024 + 1), type: "public.png", name: "图片")))
        XCTAssertTrue(history.entries.isEmpty)
    }
    func testSensitiveImageIsSkippedBeforeCapture() {
        let (history, board, monitor) = fixture()
        monitor.start()
        let item = NSPasteboardItem()
        item.setData(png(), forType: .png)
        item.setString("1", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        board.clearContents(); board.writeObjects([item]); monitor.poll()
        XCTAssertTrue(history.entries.isEmpty)
    }
    func testImageHistoryBeyondOldBudgetKeepsEveryCardAcrossReload() {
        let (history, _, _) = fixture()
        history.capture("keep this text")
        // Valid PNGs with distinct trailing padding cross the former total budget.
        for index in 0..<4 {
            var data = png()
            data.append(Data(repeating: UInt8(index), count: 9 * 1024 * 1024))
            XCTAssertTrue(history.captureMedia(.image(data: data, type: "public.png", name: "图片 \(index)")))
        }
        XCTAssertEqual(history.entries.filter { $0.kind == .image }.count, 4)
        XCTAssertTrue(history.entries.contains { $0.text == "keep this text" })
        let restored = HistoryStore(fileURL: history.fileURL)
        XCTAssertEqual(restored.entries, history.entries)
    }
    func testMislabeledImageBytesAreRejected() {
        let (history, _, _) = fixture()
        XCTAssertFalse(history.captureMedia(.image(data: png(), type: "public.tiff", name: "图片")))
    }
    func testImageIsExcludedFromTextSearchButCanBeFilteredByType() {
        let (history, _, _) = fixture()
        history.captureMedia(.image(data: png(), type: "public.png", name: "图片"))
        XCTAssertTrue(history.filtered(query: "图片", favoritesOnly: false).isEmpty)
        XCTAssertEqual(history.filtered(query: "", favoritesOnly: false, kind: .image).count, 1)
    }
}
