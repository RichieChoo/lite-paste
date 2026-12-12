import Foundation

@MainActor public protocol ClipboardFileAccess {
    func bookmark(_ url: URL) -> Data?
    func resolve(_ data: Data) -> URL?
    func begin(_ url: URL) -> Bool
    func end(_ url: URL)
    func exists(_ url: URL) -> Bool
}

@MainActor public struct ScopedClipboardFileAccess: ClipboardFileAccess {
    public init() {}
    public func bookmark(_ url: URL) -> Data? {
        try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                              includingResourceValuesForKeys: nil, relativeTo: nil)
    }
    public func resolve(_ data: Data) -> URL? {
        var stale = false
        // Resolve stale bookmarks too: access is tested before changing the pasteboard.
        return try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                        relativeTo: nil, bookmarkDataIsStale: &stale)
    }
    public func begin(_ url: URL) -> Bool { url.startAccessingSecurityScopedResource() }
    public func end(_ url: URL) { url.stopAccessingSecurityScopedResource() }
    public func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
}
