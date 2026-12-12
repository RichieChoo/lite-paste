public enum ClipboardTypeFilter: String, CaseIterable, Sendable {
    case all, text, link, image, file

    public var kind: ClipboardEntry.Kind? { ClipboardEntry.Kind(rawValue: rawValue) }

    public func advanced(by direction: Int) -> Self {
        let types = Self.allCases
        let index = types.firstIndex(of: self)!
        return types[(index + direction % types.count + types.count) % types.count]
    }
}
