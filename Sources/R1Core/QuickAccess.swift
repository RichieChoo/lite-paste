import Foundation

public enum CardSelectionMode: Equatable { case replace, toggle, range }

public enum QuickAccessSelection {
    public static func batchMenuTargets(for card: UUID, selected: Set<UUID>) -> Set<UUID>? {
        guard selected.count > 1, selected.contains(card) else { return nil }
        return selected
    }

    public static func select(in ids: [UUID], current: Set<UUID>, clicked: UUID, anchor: UUID?, mode: CardSelectionMode) -> Set<UUID> {
        let visible = Set(ids)
        guard visible.contains(clicked) else { return current.intersection(visible) }
        switch mode {
        case .replace: return [clicked]
        case .toggle:
            var result = current.intersection(visible)
            if !result.insert(clicked).inserted { result.remove(clicked) }
            return result
        case .range:
            guard let anchor, let start = ids.firstIndex(of: anchor), let end = ids.firstIndex(of: clicked) else { return [clicked] }
            return Set(ids[min(start, end)...max(start, end)])
        }
    }
    public static func arrowNavigatesCards(direction: Int, isEditingText: Bool, textLength: Int, caret: Int, selectionLength: Int) -> Bool {
        guard isEditingText else { return true }
        if textLength == 0 { return true }
        guard selectionLength == 0 else { return false }
        return direction < 0 ? caret == 0 : caret == textLength
    }
    public static func move(in ids: [UUID], from current: UUID?, by step: Int) -> UUID? {
        guard !ids.isEmpty else { return nil }
        guard let current, let index = ids.firstIndex(of: current) else { return ids.first }
        return ids[max(0, min(ids.count - 1, index + step))]
    }
}
