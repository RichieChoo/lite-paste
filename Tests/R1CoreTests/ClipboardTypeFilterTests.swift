import XCTest
@testable import R1Core

final class ClipboardTypeFilterTests: XCTestCase {
    func testForwardCycleIncludesEveryTypeAndWrapsBackToAll() {
        var filter = ClipboardTypeFilter.all
        for expected in [ClipboardTypeFilter.text, .link, .image, .file, .all] {
            filter = filter.advanced(by: 1)
            XCTAssertEqual(filter, expected)
        }
    }

    func testReverseCycleWrapsFromAllToFiles() {
        var filter = ClipboardTypeFilter.all
        for expected in [ClipboardTypeFilter.file, .image, .link, .text, .all] {
            filter = filter.advanced(by: -1)
            XCTAssertEqual(filter, expected)
        }
        XCTAssertNil(filter.kind)
        XCTAssertEqual(ClipboardTypeFilter.image.kind, .image)
        XCTAssertEqual(ClipboardTypeFilter.text.kind, .text)
    }
}
