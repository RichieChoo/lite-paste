import Foundation

public struct ClipboardExcerpt: Equatable, Identifiable, Sendable {
    public static let maximumCount = 20
    public static let maximumBytes = 65_536

    public let id: UUID
    public let text: String
    public let source: String?

    public init?(_ entry: ClipboardEntry) {
        guard entry.kind == .text || entry.kind == .link,
              !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        id = entry.id
        text = entry.text
        source = entry.source?.name
    }

    public static func assemble(_ excerpts: [Self], includeSources: Bool) -> String {
        excerpts.map { excerpt in
            guard includeSources, let source = excerpt.source else { return excerpt.text }
            let name = source.split(whereSeparator: \.isNewline).joined(separator: " ")
            guard !name.isEmpty else { return excerpt.text }
            return excerpt.text + "\n— " + name
        }.joined(separator: "\n\n")
    }

    public static func canCopy(_ text: String) -> Bool {
        text.utf8.count <= maximumBytes && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
