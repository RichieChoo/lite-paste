import Foundation

/// Paste-compatible panel keys. Native search editing keeps its copy/select/delete commands.
public enum CardShortcut: Equatable, Sendable {
    case paste(ClipboardPasteStyle), quickPaste(Int, ClipboardPasteStyle)
    case move(Int, extending: Bool), first, last, selectAll
    case search, shortcuts, cycleType(Int), cycleApplication, clearApplication, clearFilters, focusCards, copy, favorite, toggleFavorites, rename, delete, dismiss

    public static func resolve(keyCode: Int, character: String?, command: Bool, shift: Bool,
                               option: Bool, control: Bool, editingSearch: Bool, searchIsEmpty: Bool = false, hasFilters: Bool = false) -> Self? {
        guard !control else { return nil }
        if option {
            return !command && shift && (keyCode == 5 || character?.lowercased() == "g") ? .clearApplication : nil
        }
        if command {
            if character == "?" || (shift && keyCode == 44) { return .shortcuts }
            // charactersIgnoringModifiers still includes Shift (e.g. ⇧1 is "!").
            // Use the number-row key identity so both modes work with IMEs too.
            let numberKeys = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9]
            if let number = numberKeys[keyCode] ?? character.flatMap(Int.init), (1...9).contains(number) {
                return .quickPaste(number - 1, shift ? .plain : .formatted)
            }
            if shift, keyCode == 2 || character?.lowercased() == "d" { return .toggleFavorites }
            if shift, keyCode == 5 || character?.lowercased() == "g" { return .cycleApplication }
            guard !shift else { return nil }
            switch keyCode {
            case 126: return .first
            case 125: return .last
            default: break
            }
            switch character?.lowercased() {
            case "f": return .search
            case "r": return .rename
            case "d": return .favorite
            case "a" where !editingSearch: return .selectAll
            case "c" where !editingSearch: return .copy
            default: return nil
            }
        }
        switch keyCode {
        case 53: return .dismiss
        case 48: return .cycleType(shift ? -1 : 1)
        case 36, 76: return .paste(shift ? .plain : .formatted)
        case 123: return .move(-1, extending: shift)
        case 124: return .move(1, extending: shift)
        case 125: return .focusCards
        case 51:
            if editingSearch { return !shift && searchIsEmpty && hasFilters ? .clearFilters : nil }
            return .delete
        case 117: return editingSearch ? nil : .delete
        default: return nil
        }
    }
}
