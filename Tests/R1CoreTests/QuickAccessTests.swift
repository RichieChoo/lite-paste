import XCTest
@testable import R1Core

@MainActor
final class QuickAccessTests: XCTestCase {
    func testBatchMenuDeletionOnlyTargetsTheSelectionContainingTheClickedCard() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        for text in ["A", "B", "C"] { store.capture(text) }
        let ids = store.entries.map(\.id)
        let outside = try XCTUnwrap(ids.last)
        var selection = Set(ids.prefix(2))
        XCTAssertNil(QuickAccessSelection.batchMenuTargets(for: outside, selected: selection))
        XCTAssertNil(QuickAccessSelection.batchMenuTargets(for: outside, selected: [outside]))
        XCTAssertNil(QuickAccessSelection.batchMenuTargets(for: outside, selected: []))
        let clicked = try XCTUnwrap(ids.first)
        let targets = try XCTUnwrap(QuickAccessSelection.batchMenuTargets(for: clicked, selected: selection))
        selection.insert(outside)
        store.delete(targets)
        XCTAssertEqual(store.entries.map(\.id), [outside])
    }

    func testEmptySearchArrowsNavigateCards() {
        XCTAssertTrue(QuickAccessSelection.arrowNavigatesCards(direction: 1, isEditingText: true, textLength: 0, caret: 0, selectionLength: 0))
        XCTAssertTrue(QuickAccessSelection.arrowNavigatesCards(direction: -1, isEditingText: true, textLength: 0, caret: 0, selectionLength: 0))
    }

    func testArrowsAtSearchBoundariesEnterCards() {
        XCTAssertTrue(QuickAccessSelection.arrowNavigatesCards(direction: 1, isEditingText: true, textLength: 5, caret: 5, selectionLength: 0))
        XCTAssertTrue(QuickAccessSelection.arrowNavigatesCards(direction: -1, isEditingText: true, textLength: 5, caret: 0, selectionLength: 0))
    }

    func testArrowsInsideSearchTextKeepEditing() {
        XCTAssertFalse(QuickAccessSelection.arrowNavigatesCards(direction: 1, isEditingText: true, textLength: 5, caret: 2, selectionLength: 0))
        XCTAssertFalse(QuickAccessSelection.arrowNavigatesCards(direction: -1, isEditingText: true, textLength: 5, caret: 2, selectionLength: 0))
        XCTAssertFalse(QuickAccessSelection.arrowNavigatesCards(direction: 1, isEditingText: true, textLength: 5, caret: 0, selectionLength: 5))
        XCTAssertTrue(QuickAccessSelection.arrowNavigatesCards(direction: 1, isEditingText: false, textLength: 5, caret: 2, selectionLength: 0))
    }
    func testEmptyHistoryHasNoKeyboardSelection() {
        XCTAssertNil(QuickAccessSelection.move(in: [], from: nil, by: 1))
    }

    func testInitialAndFilteredOutSelectionStartAtFirstCard() {
        let ids = [UUID(), UUID(), UUID()]
        XCTAssertEqual(QuickAccessSelection.move(in: ids, from: nil, by: 1), ids[0])
        XCTAssertEqual(QuickAccessSelection.move(in: ids, from: UUID(), by: -1), ids[0])
    }

    func testArrowsMoveAndStopAtTimelineEdges() {
        let ids = [UUID(), UUID(), UUID()]
        XCTAssertEqual(QuickAccessSelection.move(in: ids, from: ids[0], by: 1), ids[1])
        XCTAssertEqual(QuickAccessSelection.move(in: ids, from: ids[1], by: -1), ids[0])
        XCTAssertEqual(QuickAccessSelection.move(in: ids, from: ids[0], by: -1), ids[0])
        XCTAssertEqual(QuickAccessSelection.move(in: ids, from: ids[2], by: 1), ids[2])
    }

    func testContentTypeCombinesWithQueryAndFavorites() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        store.capture("SwiftUI text")
        store.capture("https://developer.apple.com/swiftui/")
        let link = try XCTUnwrap(store.entries.first?.id)
        store.toggleFavorite(link)
        XCTAssertEqual(store.filtered(query: "SWIFTUI", favoritesOnly: false, kind: .link).map(\.id), [link])
        XCTAssertEqual(store.filtered(query: "SwiftUI", favoritesOnly: false, kind: .text).map(\.text), ["SwiftUI text"])
        XCTAssertEqual(store.filtered(query: "", favoritesOnly: true, kind: .text).count, 0)
    }
}
