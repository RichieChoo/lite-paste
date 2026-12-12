import Foundation

public struct ClipboardSource: Codable, Equatable, Sendable {
    public var name: String
    public var bundleIdentifier: String?
    public init(name: String, bundleIdentifier: String? = nil) {
        self.name = name; self.bundleIdentifier = bundleIdentifier
    }
    public var normalized: Self? {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        guard !name.isEmpty else { return nil }
        let identifier = bundleIdentifier.flatMap { value -> String? in
            guard !value.isEmpty, value.utf8.count <= 256,
                  value.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_").contains($0) }) else { return nil }
            return value
        }
        return Self(name: name, bundleIdentifier: identifier)
    }
}
