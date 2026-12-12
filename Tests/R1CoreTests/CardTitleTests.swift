import AppKit
import XCTest
@testable import R1Core

@MainActor final class CardTitleTests: XCTestCase {
    private func store() -> HistoryStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
    }
    func testWebTitleAndManualNamePersistWithoutChangingURLOrOrder() throws {
        let history = store()
        history.capture(" https://example.com/guide ")
        let entry = try XCTUnwrap(history.entries.first)
        history.capture("another card")
        XCTAssertTrue(history.setWebTitle("网页标题", for: entry.id, expectedText: entry.text))
        XCTAssertTrue(history.rename(entry.id, title: "我的名字"))
        let restored = HistoryStore(fileURL: history.fileURL)
        let saved = try XCTUnwrap(restored.entries.first { $0.id == entry.id })
        XCTAssertEqual(saved.displayTitle, "我的名字")
        XCTAssertEqual(saved.webTitle, "网页标题")
        XCTAssertEqual(saved.text, entry.text)
        XCTAssertEqual(saved.identity, entry.identity)
        XCTAssertEqual(saved.capturedAt, entry.capturedAt)
        XCTAssertEqual(restored.entries.first?.text, "another card")
        XCTAssertTrue(history.setWebTitle("更新的网页标题", for: entry.id, expectedText: entry.text))
        XCTAssertEqual(history.entries.last?.displayTitle, "我的名字")
        XCTAssertTrue(history.rename(entry.id, title: " "))
        XCTAssertEqual(history.entries.last?.displayTitle, "更新的网页标题")
    }
    func testRenamePreservesRichPayloadAndOwnCopyAndDuplicateNames() throws {
        let history = store()
        let rich = ClipboardRichContent(rtf: Data("{\\rtf1 original}".utf8))
        history.capture("original content", richContent: rich)
        let id = try XCTUnwrap(history.entries.first?.id)
        XCTAssertTrue(history.rename(id, title: "renamed card"))
        history.capture("original content", richContent: rich)
        let entry = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(entry.customTitle, "renamed card")
        XCTAssertEqual(entry.richContent, rich)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board))
        XCTAssertTrue(monitor.copy(entry, preserveFormatting: true))
        XCTAssertEqual(board.string(forType: .string), "original content")
        XCTAssertEqual(history.entries.first?.customTitle, "renamed card")
    }
    func testRenamingFileCardOnlyChangesDisplayMetadata() throws {
        let history = store()
        let file = history.fileURL.deletingLastPathComponent().appendingPathComponent("clip.mov")
        history.captureMedia(.files([file]))
        let before = try XCTUnwrap(history.entries.first)
        XCTAssertTrue(history.rename(before.id, title: "我的视频"))
        XCTAssertEqual(history.entries.first?.mediaContent, before.mediaContent)
        XCTAssertEqual(history.entries.first?.text, before.text)
        XCTAssertEqual(history.entries.first?.displayTitle, "我的视频")
    }
    func testImageNameDoesNotChangeOriginalBytesOrEnableImageTextSearch() throws {
        let history = store()
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.bitmapData![3] = 255
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        history.captureMedia(.image(data: data, type: "public.png", name: "图片"))
        let entry = try XCTUnwrap(history.entries.first)
        XCTAssertTrue(history.rename(entry.id, title: "设计截图"))
        XCTAssertEqual(history.entries.first?.mediaContent?.imageData, data)
        XCTAssertTrue(history.filtered(query: "设计截图", favoritesOnly: false).isEmpty)
        XCTAssertEqual(HistoryStore(fileURL: history.fileURL).entries.first?.displayTitle, "设计截图")
    }
    func testFailedSaveDoesNotPartiallyApplyManualOrFetchedTitle() throws {
        let history = store()
        history.capture("https://example.com")
        let entry = try XCTUnwrap(history.entries.first)
        try FileManager.default.removeItem(at: history.fileURL)
        try FileManager.default.createDirectory(at: history.fileURL, withIntermediateDirectories: false)
        XCTAssertFalse(history.rename(entry.id, title: "not saved"))
        XCTAssertFalse(history.setWebTitle("not saved", for: entry.id, expectedText: entry.text))
        XCTAssertEqual(history.entries, [entry])
        XCTAssertNotNil(history.errorMessage)
    }
    func testLateWebResultCannotResurrectDeletedCardOrApplyToDifferentURL() throws {
        let history = store()
        history.capture("https://example.com/one")
        let entry = try XCTUnwrap(history.entries.first)
        XCTAssertFalse(history.setWebTitle("wrong", for: entry.id, expectedText: "https://example.com/two"))
        history.delete(entry.id)
        XCTAssertFalse(history.setWebTitle("late", for: entry.id, expectedText: entry.text))
        XCTAssertTrue(history.entries.isEmpty)
    }
    func testTitlesAreBoundedAndSearchableAndLegacyJSONLoads() throws {
        let history = store()
        history.capture("https://example.com")
        let id = try XCTUnwrap(history.entries.first?.id)
        XCTAssertTrue(history.rename(id, title: "  项目\n规划  "))
        XCTAssertEqual(history.entries.first?.customTitle, "项目 规划")
        XCTAssertEqual(history.filtered(query: "规划", favoritesOnly: false).count, 1)
        history.rename(id, title: String(repeating: "长", count: 300))
        XCTAssertEqual(history.entries.first?.customTitle?.count, 200)
        let legacy = Data("""
        {"id":"11111111-1111-1111-1111-111111111111","text":"old","kind":"text","createdAt":0,"capturedAt":0,"isFavorite":false}
        """.utf8)
        let old = try JSONDecoder().decode(ClipboardEntry.self, from: legacy)
        XCTAssertNil(old.customTitle)
        XCTAssertNil(old.webTitle)
    }
}

final class HTMLTitleTests: XCTestCase {
    func testExtractsMultilineTitleAndDecodesEntitiesAndIgnoresScriptExamples() {
        let html = """
        <html><head><!-- <title>comment</title> -->
        <script>const s = "<title>script</title>";</script>
        <TITLE class='x'>  中文\n &amp; Swift &#x1F34E; &ndash; &#169; </TITLE></head>
        <body><title>body</title></body></html>
        """
        XCTAssertEqual(HTMLTitleParser.title(in: html), "中文 & Swift 🍎 – ©")
        XCTAssertNil(HTMLTitleParser.title(in: "<html><head></head><body>no title</body>"))
        XCTAssertNil(HTMLTitleParser.title(in: "<body><title>not a page title</title>"))
    }
    func testEmptyBrokenAndHugeTitlesAreSafeAndBounded() {
        XCTAssertNil(HTMLTitleParser.title(in: "<title>   </title>"))
        XCTAssertNil(HTMLTitleParser.title(in: "<title>unfinished"))
        XCTAssertEqual(HTMLTitleParser.title(in: "<title>" + String(repeating: "x", count: 500) + "</title>")?.count, 200)
        XCTAssertEqual(HTMLTitleParser.title(in: "<title>&lt;literal&gt; &#xD800; &#99999999;</title>"), "<literal> &#xD800; &#99999999;")
    }
}
