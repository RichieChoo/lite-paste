import XCTest
@testable import R1Core

final class SearchFilterBackspaceTests: XCTestCase {
    private func action(code: Int = 51, editing: Bool = true, empty: Bool = true,
                        filters: Bool = true, command: Bool = false, shift: Bool = false,
                        option: Bool = false, control: Bool = false) -> CardShortcut? {
        CardShortcut.resolve(keyCode: code, character: nil, command: command, shift: shift,
            option: option, control: control, editingSearch: editing,
            searchIsEmpty: empty, hasFilters: filters)
    }
    func testEmptySearchClearsAnyActiveFilterWithoutDeletingCards() {
        XCTAssertEqual(action(), .clearFilters)
        XCTAssertNil(action(filters: false), "Subsequent backspaces remain native empty-field edits")
        XCTAssertEqual(action(editing: false), .delete, "Card-focus deletion keeps its existing behavior")
    }
    func testNonemptyTextAndForwardDeleteStayNative() {
        XCTAssertNil(action(empty: false))
        XCTAssertNil(action(code: 117))
        XCTAssertEqual(action(code: 117, editing: false), .delete)
    }
    func testModifiedTextEditingDoesNotClearFilters() {
        XCTAssertNil(action(command: true))
        XCTAssertNil(action(shift: true))
        XCTAssertNil(action(option: true))
        XCTAssertNil(action(control: true))
    }
}
