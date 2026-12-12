import XCTest
@testable import R1Core

final class CardShortcutTests: XCTestCase {
    func testCommandQuestionMarkOpensShortcutsFromCardsAndSearch() {
        for editing in [false, true] {
            XCTAssertEqual(key(44, command: true, shift: true, editing: editing, character: "?").map { String(describing: $0) }, "shortcuts")
            XCTAssertEqual(key(44, command: true, shift: true, editing: editing, character: "？").map { String(describing: $0) }, "shortcuts")
            XCTAssertEqual(key(0, command: true, editing: editing, character: "?").map { String(describing: $0) }, "shortcuts")
            XCTAssertNil(key(44, command: true, character: "/"))
            XCTAssertNil(key(44, shift: true, character: "?"))
            XCTAssertNil(key(44, command: true, shift: true, character: "?", option: true))
        }
    }
    private func key(_ code: Int, command: Bool = false, shift: Bool = false,
                     editing: Bool = false, character: String? = nil,
                     option: Bool = false) -> CardShortcut? {
        CardShortcut.resolve(keyCode: code, character: character, command: command,
                             shift: shift, option: option, control: false, editingSearch: editing)
    }
    func testPasteDefaultsToOriginalFormattingAndShiftStripsItEvenFromSearch() {
        XCTAssertEqual(key(36), .paste(.formatted))
        XCTAssertEqual(key(76, editing: true), .paste(.formatted))
        XCTAssertEqual(key(36, shift: true, editing: true), .paste(.plain))
        XCTAssertNil(key(36, command: true))
        XCTAssertNil(key(36, option: true))
    }
    func testNumberShortcutsUseBothFormattingModesAndOnlyOneThroughNine() {
        let shifted = ["!", "@", "#", "$", "%", "^", "&", "*", "("]
        for (index, code) in [18, 19, 20, 21, 23, 22, 26, 28, 25].enumerated() {
            let number = index + 1
            XCTAssertEqual(key(code, command: true, character: String(number)), .quickPaste(index, .formatted))
            XCTAssertEqual(key(code, command: true, shift: true, editing: true, character: shifted[index]), .quickPaste(index, .plain))
        }
        XCTAssertNil(key(29, command: true, character: "0"))
        XCTAssertNil(key(18, character: "1"))
    }
    func testSelectionSearchAndFocusShortcuts() {
        XCTAssertEqual(key(126, command: true, editing: true), .first)
        XCTAssertEqual(key(125, command: true), .last)
        XCTAssertEqual(key(123, shift: true), .move(-1, extending: true))
        XCTAssertEqual(key(124), .move(1, extending: false))
        XCTAssertEqual(key(48, editing: true), .cycleType(1))
        XCTAssertEqual(key(48, shift: true), .cycleType(-1))
        XCTAssertEqual(key(3, command: true, character: "f"), .search)
        XCTAssertEqual(key(0, command: true, character: "a"), .selectAll)
    }
    func testTabCyclesTypesFromCardsAndSearchWithoutCommandModifiers() {
        for editing in [false, true] {
            XCTAssertEqual(key(48, editing: editing), .cycleType(1))
            XCTAssertEqual(key(48, shift: true, editing: editing), .cycleType(-1))
            XCTAssertNil(key(48, command: true, editing: editing))
            XCTAssertNil(key(48, editing: editing, option: true))
        }
    }
    func testEditingSearchKeepsNativeTextCopySelectionAndDelete() {
        XCTAssertNil(key(8, command: true, editing: true, character: "c"))
        XCTAssertNil(key(0, command: true, editing: true, character: "a"))
        XCTAssertNil(key(51, editing: true))
        XCTAssertNil(key(117, editing: true))
        XCTAssertEqual(key(8, command: true, character: "c"), .copy)
        XCTAssertEqual(key(51), .delete)
        XCTAssertEqual(key(117), .delete)
        XCTAssertEqual(key(53, editing: true), .dismiss)
        XCTAssertNil(key(124, command: true)) // No accidental pinboard shortcut.
    }
    func testCommandDCollectsCardsFromBothCardAndSearchFocus() {
        XCTAssertEqual(key(2, command: true, character: "d"), .favorite)
        XCTAssertEqual(key(2, command: true, editing: true, character: "d"), .favorite)
        XCTAssertNil(key(2, character: "d"))
    }
    func testCommandRRenameWorksFromCardsAndSearchWithoutAffectingPlainPasteKeys() {
        for editing in [true, false] {
            XCTAssertEqual(key(15, command: true, editing: editing, character: "r"), .rename)
            XCTAssertNil(key(15, command: true, shift: true, editing: editing, character: "R"))
            XCTAssertNil(key(15, editing: editing, character: "r"))
        }
    }
    func testCommandShiftGCyclesApplicationsFromCardsAndSearchWithIMEKeyIdentity() {
        for editing in [false, true] {
            XCTAssertEqual(key(5, command: true, shift: true, editing: editing, character: "G"), .cycleApplication)
            XCTAssertEqual(key(5, command: true, shift: true, editing: editing, character: "来源"), .cycleApplication)
            XCTAssertNil(key(5, command: true, editing: editing, character: "g"))
            XCTAssertNil(key(5, shift: true, editing: editing, character: "G"))
            XCTAssertNil(key(5, command: true, shift: true, editing: editing, character: "G", option: true))
        }
    }
    func testOptionShiftGClearsApplicationWithoutAcceptingOtherModifierCombinations() {
        for editing in [false, true] {
            XCTAssertEqual(key(5, shift: true, editing: editing, character: "G", option: true), .clearApplication)
            XCTAssertEqual(key(5, shift: true, editing: editing, character: "来源", option: true), .clearApplication)
            XCTAssertNil(key(5, editing: editing, character: "g", option: true))
            XCTAssertNil(key(5, command: true, shift: true, editing: editing, character: "G", option: true))
            XCTAssertNil(CardShortcut.resolve(keyCode: 5, character: "G", command: false, shift: true,
                                             option: true, control: true, editingSearch: editing))
        }
    }
    func testCommandShiftDSwitchesFavoritesWithoutCollectingOrPasting() {
        for editing in [false, true] {
            XCTAssertEqual(key(2, command: true, shift: true, editing: editing, character: "D"), .toggleFavorites)
            XCTAssertEqual(key(2, command: true, shift: true, editing: editing, character: "收藏"), .toggleFavorites)
            XCTAssertNil(key(2, shift: true, editing: editing, character: "D"))
            XCTAssertNil(key(2, command: true, shift: true, editing: editing, character: "D", option: true))
        }
    }
}
