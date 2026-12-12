import Foundation

public enum ClipboardApplicationFilter: Hashable, Sendable {
    case all, bundleIdentifier(String), name(String), unknown
    public init(source: ClipboardSource?) {
        self.init(normalizedSource: source?.normalized)
    }
    /// HistoryStore normalizes sources at its input boundaries. Its hot paths
    /// need only compare the stored identity, not validate it for every card.
    init(normalizedSource source: ClipboardSource?) {
        guard let source else { self = .unknown; return }
        if let identifier = source.bundleIdentifier { self = .bundleIdentifier(identifier) }
        else { self = .name(source.name) }
    }
    public func matches(_ source: ClipboardSource?) -> Bool { self == .all || self == Self(source: source) }
    /// Use the same complete, ordered options as the source picker, including
    /// unknown legacy sources. Empty/stale selections safely return to All.
    public func advanced(in options: [ClipboardApplicationOption]) -> Self {
        let order: [Self] = [.all] + options.map(\.id)
        guard let index = order.firstIndex(of: self) else { return .all }
        return order[(index + 1) % order.count]
    }
    public var identifier: String {
        switch self {
        case .all: "all"
        case .bundleIdentifier(let value): "bundle:" + value
        case .name(let value): "name:" + value
        case .unknown: "unknown"
        }
    }
}

public struct ClipboardApplicationOption: Identifiable, Equatable, Sendable {
    public let id: ClipboardApplicationFilter
    public let source: ClipboardSource?
    public var count: Int
    public var title: String { source?.name ?? "未知来源" }
    public init(source: ClipboardSource?, count: Int = 1) {
        self.source = source?.normalized; id = ClipboardApplicationFilter(normalizedSource: self.source); self.count = count
    }
}
