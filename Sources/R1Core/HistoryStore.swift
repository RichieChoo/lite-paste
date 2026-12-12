import Foundation
import Combine
import Darwin

public enum ClipboardPasteStyle: Equatable, Sendable { case plain, formatted }

public struct ClipboardRichContent: Codable, Equatable, Sendable {
    public var rtf: Data?
    public var html: Data?
    public init(rtf: Data? = nil, html: Data? = nil) { self.rtf = rtf; self.html = html }
    public var normalized: ClipboardRichContent? {
        let rtf = self.rtf.flatMap { $0.isEmpty ? nil : $0 }
        let html = self.html.flatMap { $0.isEmpty ? nil : $0 }
        guard rtf != nil || html != nil else { return nil }
        if (rtf?.count ?? 0) + (html?.count ?? 0) <= 65_536 { return ClipboardRichContent(rtf: rtf, html: html) }
        if let rtf, rtf.count <= 65_536 { return ClipboardRichContent(rtf: rtf) }
        if let html, html.count <= 65_536 { return ClipboardRichContent(html: html) }
        return nil
    }
}

public struct ClipboardEntry: Identifiable, Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case text, link, image, file }
    public var id: UUID
    public var text: String
    public var kind: Kind
    public var createdAt: Date
    public var capturedAt: Date
    public var isFavorite: Bool
    public var richContent: ClipboardRichContent? = nil
    public var mediaContent: ClipboardMediaContent? = nil
    public var source: ClipboardSource? = nil
    public var customTitle: String? = nil
    public var webTitle: String? = nil
    public var fileBookmarks: [Data]? = nil
    public var displayTitle: String? { customTitle ?? (kind == .link ? webTitle : nil) }
    public var identity: String { mediaContent?.identity ?? "text:" + text }
}

/// Immutable identity for one result set. UI-only focus and selection changes
/// reuse the same indices instead of enumerating the complete history again.
public final class ClipboardHistoryResults: Sendable {
    public let entries: [ClipboardEntry]
    public let ids: [UUID]
    public let positions: [UUID: Int]
    public init(entries: [ClipboardEntry]) {
        self.entries = entries
        ids = entries.map(\.id)
        positions = Dictionary(ids.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
    }
}

@MainActor
public final class HistoryStore: ObservableObject {
    @Published public private(set) var entries: [ClipboardEntry] = [] {
        didSet {
            revision &+= 1
            cachedFilter = nil
            cachedDefaultResults = nil
            cachedApplications = nil
        }
    }
    @Published public private(set) var errorMessage: String?
    public let fileURL: URL
    private let maxBytes: Int
    private var loadFailed = false
    private var revision: UInt64 = 0
    private struct FilterKey: Equatable {
        let query: String
        let favoritesOnly: Bool
        let kind: String?
        let application: ClipboardApplicationFilter
    }
    // Retain just the current result; avoid accumulating full-history arrays
    // for every query/application combination.
    private var cachedFilter: (key: FilterKey, results: ClipboardHistoryResults)?
    private var cachedDefaultResults: ClipboardHistoryResults?
    private var cachedApplications: [ClipboardApplicationOption]?
    private var favoriteRequests: [(ids: Set<UUID>, continuation: CheckedContinuation<Bool, Never>)] = []
    private var processingFavorites = false
    var hasPendingFavoriteChanges: Bool { processingFavorites }

    public static var defaultFileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.sleepworks.r1", isDirectory: true)
            .appendingPathComponent("history.json")
    }
    /// The previous clipboard identity; retain it only for migration and the shared instance lock.
    public static var legacyFileURL: URL {
        defaultFileURL.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("com.sleepworks.r5", isDirectory: true).appendingPathComponent("history.json")
    }

    public init(fileURL: URL, maxBytes: Int = 65_536, legacyFileURL: URL? = nil) {
        self.fileURL = fileURL
        self.maxBytes = max(1, maxBytes)
        if !FileManager.default.fileExists(atPath: fileURL.path), let legacyFileURL,
           legacyFileURL.standardizedFileURL != fileURL.standardizedFileURL,
           FileManager.default.fileExists(atPath: legacyFileURL.path) {
            do {
                let bytes = try Data(contentsOf: legacyFileURL)
                _ = try JSONDecoder().decode([ClipboardEntry].self, from: bytes)
                let directory = fileURL.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700])
                let temporary = directory.appendingPathComponent(".migration-\(UUID().uuidString).tmp")
                defer { try? FileManager.default.removeItem(at: temporary) }
                try bytes.write(to: temporary, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
                // Publish atomically without overwriting even if another writer created the destination.
                if Darwin.link(temporary.path, fileURL.path) != 0 && errno != EEXIST {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
            } catch {
                loadFailed = true
                errorMessage = "旧剪贴板历史迁移失败，原文件已保留。请备份并检查文件后重新打开应用。"
                return
            }
        }
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try JSONDecoder().decode([ClipboardEntry].self, from: data)
            var ids = Set<UUID>()
            var texts = Set<String>()
            entries = decoded.filter {
                !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                $0.text.utf8.count <= self.maxBytes && ids.insert($0.id).inserted && texts.insert($0.identity).inserted
            }.compactMap { value -> ClipboardEntry? in
                var entry = value
                entry.richContent = entry.richContent?.normalized
                entry.mediaContent = entry.mediaContent?.normalized
                entry.source = entry.source?.normalized
                entry.customTitle = CardTitle.normalize(entry.customTitle)
                entry.webTitle = entry.kind == .link ? CardTitle.normalize(entry.webTitle) : nil
                if entry.fileBookmarks?.count != entry.mediaContent?.fileURLs.count ||
                    entry.fileBookmarks?.contains(where: { $0.isEmpty || $0.count > 65_536 }) == true {
                    entry.fileBookmarks = nil
                }
                if entry.kind == .image || entry.kind == .file {
                    guard let media = entry.mediaContent,
                          entry.kind == (media.imageData == nil ? .file : .image) else { return nil }
                } else if entry.mediaContent != nil { return nil }
                return entry
            }
        } catch {
            loadFailed = true
            errorMessage = "历史记录读取失败，已保留原文件。请先备份并修复文件，再重新打开应用。\n\(fileURL.path)"
        }
    }

    @discardableResult
    public func capture(_ text: String, richContent: ClipboardRichContent? = nil, source: ClipboardSource? = nil) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard text.utf8.count <= maxBytes else { return false }
        var candidate = entries
        let now = Date()
        if let index = candidate.firstIndex(where: { $0.mediaContent == nil && $0.text == text }) {
            var entry = candidate.remove(at: index)
            entry.capturedAt = now
            entry.richContent = richContent?.normalized
            entry.source = source?.normalized
            candidate.insert(entry, at: 0)
        } else {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let url = URL(string: trimmed)
            let isLink = !trimmed.contains(where: \.isWhitespace) &&
                ["http", "https"].contains(url?.scheme?.lowercased() ?? "") && !(url?.host ?? "").isEmpty
            candidate.insert(ClipboardEntry(id: UUID(), text: text, kind: isLink ? .link : .text,
                                            createdAt: now, capturedAt: now, isFavorite: false, richContent: richContent?.normalized,
                                            source: source?.normalized), at: 0)
        }
        return save(candidate)
    }

    @discardableResult
    public func captureMedia(_ content: ClipboardMediaContent, source: ClipboardSource? = nil, fileBookmarks: [Data]? = nil) -> Bool {
        guard let media = content.normalized else { return false }
        guard media.displayName.utf8.count <= maxBytes else { return false }
        let now = Date()
        let identity = media.identity
        var candidate = entries
        var entry: ClipboardEntry
        if let index = candidate.firstIndex(where: { $0.identity == identity }) {
            entry = candidate.remove(at: index)
            entry.capturedAt = now
            entry.mediaContent = media
        } else {
            entry = ClipboardEntry(id: UUID(), text: media.displayName, kind: media.imageData == nil ? .file : .image,
                createdAt: now, capturedAt: now, isFavorite: false, mediaContent: media)
        }
        entry.source = source?.normalized
        entry.fileBookmarks = nil
        if let fileBookmarks, fileBookmarks.count == media.fileURLs.count,
           !fileBookmarks.isEmpty, fileBookmarks.allSatisfy({ !$0.isEmpty && $0.count <= 65_536 }) {
            entry.fileBookmarks = fileBookmarks
        }
        candidate.insert(entry, at: 0)
        return save(candidate)
    }

    /// Reusing a saved card changes recency, never its payload or identity.
    @discardableResult
    public func markUsed(_ id: UUID, at usedAt: Date = Date()) -> Bool {
        var candidate = entries
        guard let index = candidate.firstIndex(where: { $0.id == id }) else { return false }
        // A delayed use must not override a later copy/use of the same card.
        guard usedAt >= candidate[index].capturedAt else { return true }
        var entry = candidate.remove(at: index)
        entry.capturedAt = usedAt
        let insertion = candidate.firstIndex(where: { $0.capturedAt <= usedAt }) ?? candidate.endIndex
        candidate.insert(entry, at: insertion)
        return save(candidate)
    }

    /// Paste must not wait for encoding a history containing full image bytes.
    /// Retry against newer captures/edits and defer publication if the panel reopened.
    @discardableResult
    public func markUsedAsync(_ uses: [UUID: Date], canCommit: @escaping @MainActor () -> Bool = { true }) async -> Bool {
        guard !loadFailed else { return false }
        while canCommit() {
            var candidate = entries
            var changed = false
            for (id, usedAt) in uses.sorted(by: { $0.value < $1.value }) {
                guard let index = candidate.firstIndex(where: { $0.id == id }),
                      usedAt >= candidate[index].capturedAt else { continue }
                var entry = candidate.remove(at: index)
                entry.capturedAt = usedAt
                let insertion = candidate.firstIndex(where: { $0.capturedAt <= usedAt }) ?? candidate.endIndex
                candidate.insert(entry, at: insertion)
                changed = true
            }
            // Avoid a full image-payload equality scan on the main actor.
            guard changed else { return true }
            let expectedRevision = revision
            let destination = fileURL
            do {
                let snapshot = candidate
                let temporary = try await Task.detached(priority: .userInitiated) {
                    try Self.prepareHistoryFile(snapshot, destination: destination)
                }.value
                defer { try? FileManager.default.removeItem(at: temporary) }
                guard canCommit() else { return false }
                guard revision == expectedRevision else { continue }
                try commitPreparedFile(temporary, candidate: candidate)
                return true
            } catch {
                reportSaveFailure()
                return false
            }
        }
        return false
    }

    /// Display metadata only: preserve payload, identity, position and timestamps.
    @discardableResult public func rename(_ id: UUID, title: String) -> Bool {
        var candidate = entries
        guard let index = candidate.firstIndex(where: { $0.id == id }) else { return false }
        candidate[index].customTitle = CardTitle.normalize(title)
        return candidate == entries || save(candidate)
    }
    @discardableResult public func setWebTitle(_ title: String, for id: UUID, expectedText: String) -> Bool {
        guard let title = CardTitle.normalize(title) else { return false }
        var candidate = entries
        guard let index = candidate.firstIndex(where: { $0.id == id && $0.kind == .link && $0.text == expectedText }) else { return false }
        candidate[index].webTitle = title
        return candidate == entries || save(candidate)
    }

    public func toggleFavorite(_ id: UUID) {
        var candidate = entries
        guard let index = candidate.firstIndex(where: { $0.id == id }) else { return }
        candidate[index].isFavorite.toggle()
        save(candidate)
    }

    public func delete(_ id: UUID) { save(entries.filter { $0.id != id }) }
    public func delete(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        save(entries.filter { !ids.contains($0.id) })
    }
    public func setFavorite(_ ids: Set<UUID>, isFavorite: Bool) {
        guard !ids.isEmpty else { return }
        save(entries.map { value in
            var entry = value
            if ids.contains(entry.id) { entry.isFavorite = isFavorite }
            return entry
        })
    }
    /// A mixed selection is favorited together; an all-favorite selection is cleared.
    public func toggleFavorites(_ ids: Set<UUID>) {
        let selected = entries.filter { ids.contains($0.id) }
        guard !selected.isEmpty else { return }
        setFavorite(ids, isFavorite: !selected.allSatisfy(\.isFavorite))
    }
    /// UI actions queue in arrival order. Encode/write off the main actor and
    /// publish only after durable commit; a concurrent capture/delete/rename
    /// invalidates the prepared snapshot and is included in the retry.
    @discardableResult public func toggleFavoritesAsync(_ ids: Set<UUID>) async -> Bool {
        guard !ids.isEmpty, !loadFailed else { return false }
        return await withCheckedContinuation { continuation in
            favoriteRequests.append((ids, continuation))
            if !processingFavorites {
                processingFavorites = true
                Task { await processFavoriteRequests() }
            }
        }
    }
    private func processFavoriteRequests() async {
        while !favoriteRequests.isEmpty {
            let request = favoriteRequests.removeFirst()
            request.continuation.resume(returning: await persistFavoriteToggle(request.ids))
        }
        processingFavorites = false
    }
    private func persistFavoriteToggle(_ ids: Set<UUID>) async -> Bool {
        while true {
            let selected = entries.filter { ids.contains($0.id) }
            guard !selected.isEmpty, !loadFailed else { return false }
            let favorite = !selected.allSatisfy(\.isFavorite)
            var candidate = entries
            for index in candidate.indices where ids.contains(candidate[index].id) {
                candidate[index].isFavorite = favorite
            }
            let expectedRevision = revision
            let destination = fileURL
            do {
                let snapshot = candidate
                let temporary = try await Task.detached(priority: .userInitiated) {
                    try Self.prepareHistoryFile(snapshot, destination: destination)
                }.value
                defer { try? FileManager.default.removeItem(at: temporary) }
                guard revision == expectedRevision else { continue }
                try commitPreparedFile(temporary, candidate: candidate)
                return true
            } catch {
                reportSaveFailure()
                return false
            }
        }
    }
    public func clear() { save([]) }
    public func expiredEntryCount(before cutoff: Date?) -> Int {
        guard let cutoff else { return 0 }
        return entries.reduce(0) { $0 + (!$1.isFavorite && $1.capturedAt < cutoff ? 1 : 0) }
    }
    @discardableResult public func pruneHistory(before cutoff: Date?) -> Bool {
        guard let cutoff else { return true }
        // A queued favorite must get the chance to commit before retention
        // decides it is unprotected. The normal maintenance tick retries.
        guard !processingFavorites else { return true }
        let retained = entries.filter { $0.isFavorite || $0.capturedAt >= cutoff }
        guard retained.count != entries.count else { return true }
        return save(retained)
    }
    public func dismissError() { if !loadFailed { errorMessage = nil } }

    public func filtered(query: String, favoritesOnly: Bool, kind: ClipboardEntry.Kind? = nil,
                         application: ClipboardApplicationFilter = .all) -> [ClipboardEntry] {
        results(query: query, favoritesOnly: favoritesOnly, kind: kind, application: application).entries
    }

    public func results(query: String, favoritesOnly: Bool, kind: ClipboardEntry.Kind? = nil,
                        application: ClipboardApplicationFilter = .all) -> ClipboardHistoryResults {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // The default panel needs the existing array, not a fresh full-history
        // scan and allocation for each SwiftUI dependency evaluation.
        if query.isEmpty, !favoritesOnly, kind == nil, application == .all {
            if let cachedDefaultResults { return cachedDefaultResults }
            let results = ClipboardHistoryResults(entries: entries)
            cachedDefaultResults = results
            return results
        }
        let key = FilterKey(query: query, favoritesOnly: favoritesOnly, kind: kind?.rawValue, application: application)
        if let cachedFilter, cachedFilter.key == key { return cachedFilter.results }
        let result = entries.filter {
            (!favoritesOnly || $0.isFavorite) && (kind == nil || $0.kind == kind) &&
            (application == .all || application == ClipboardApplicationFilter(normalizedSource: $0.source)) &&
            (query.isEmpty || ($0.kind != .image && ($0.text.localizedStandardContains(query) || ($0.displayTitle?.localizedStandardContains(query) ?? false))))
        }
        let results = ClipboardHistoryResults(entries: result)
        cachedFilter = (key, results)
        return results
    }

    /// Imports only after an explicit file selection. Existing local entries win;
    /// foreign app-scoped bookmarks never confer access to this installation.
    @discardableResult
    public func importHistory(_ data: Data) -> Bool {
        do {
            let imported = try HistoryBackup.decode(data, maxTextBytes: maxBytes)
            return save(HistoryBackup.merge(local: entries, imported: imported))
        } catch {
            reportImportFailure(error)
            return false
        }
    }

    /// Decode, image verification and disk encoding stay off the main actor.
    /// Retry the merge if capture/edit/favorite changes the local history before commit.
    @discardableResult
    public func importHistoryAsync(_ data: Data) async -> Bool {
        guard !loadFailed else { return false }
        do {
            let textLimit = maxBytes
            let imported = try await Task.detached(priority: .userInitiated) {
                try HistoryBackup.decode(data, maxTextBytes: textLimit)
            }.value
            while true {
                let snapshot = entries, expectedRevision = revision, destination = fileURL
                let prepared = try await Task.detached(priority: .userInitiated) {
                    let candidate = HistoryBackup.merge(local: snapshot, imported: imported)
                    let temporary = try Self.prepareHistoryFile(candidate, destination: destination)
                    return (candidate, temporary)
                }.value
                defer { try? FileManager.default.removeItem(at: prepared.1) }
                guard revision == expectedRevision else { continue }
                try commitPreparedFile(prepared.1, candidate: prepared.0)
                return true
            }
        } catch {
            reportImportFailure(error)
            return false
        }
    }
    private func reportImportFailure(_ error: Error) {
        guard !loadFailed else { return }
        errorMessage = "导入失败：\(error.localizedDescription) 现有记录未更改。"
    }

    @discardableResult
    public func authorizeFiles(for id: UUID, urls: [URL], bookmarks: [Data]) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id && $0.kind == .file }),
              let media = ClipboardMediaContent.files(urls).normalized,
              media.fileURLs.count == urls.count, bookmarks.count == urls.count,
              bookmarks.allSatisfy({ !$0.isEmpty && $0.count <= 65_536 }) else { return false }
        var candidate = entries
        candidate[index].mediaContent = media
        candidate[index].text = media.displayName
        candidate[index].fileBookmarks = bookmarks
        guard Set(candidate.map(\.identity)).count == candidate.count else { return false }
        return save(candidate)
    }

    /// Options remain available even when another filter yields no cards.
    public var applicationOptions: [ClipboardApplicationOption] {
        if let cachedApplications { return cachedApplications }
        var options: [ClipboardApplicationFilter: ClipboardApplicationOption] = [:]
        for entry in entries {
            let key = ClipboardApplicationFilter(normalizedSource: entry.source)
            if options[key] != nil { options[key]?.count += 1 }
            else { options[key] = ClipboardApplicationOption(source: entry.source) }
        }
        let result = options.values.sorted { lhs, rhs in
            if lhs.id == .unknown { return false }
            if rhs.id == .unknown { return true }
            let order = lhs.title.localizedStandardCompare(rhs.title)
            return order == .orderedSame ? lhs.id.identifier < rhs.id.identifier : order == .orderedAscending
        }
        cachedApplications = result
        return result
    }

    @discardableResult
    private func save(_ candidate: [ClipboardEntry]) -> Bool {
        guard !loadFailed else { return false }
        do {
            let temporary = try Self.prepareHistoryFile(candidate, destination: fileURL)
            defer { try? FileManager.default.removeItem(at: temporary) }
            try commitPreparedFile(temporary, candidate: candidate)
            return true
        } catch {
            reportSaveFailure()
            return false
        }
    }
    nonisolated private static func prepareHistoryFile(_ candidate: [ClipboardEntry], destination: URL) throws -> URL {
        let directory = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let temporary = directory.appendingPathComponent(".history-\(UUID().uuidString).tmp")
        do {
            let data = try JSONEncoder().encode(candidate)
            try data.write(to: temporary, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
            return temporary
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }
    private func commitPreparedFile(_ temporary: URL, candidate: [ClipboardEntry]) throws {
        guard Darwin.rename(temporary.path, fileURL.path) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        entries = candidate
        errorMessage = nil
    }
    private func reportSaveFailure() {
        errorMessage = "无法保存历史记录，现有记录未更改。请检查磁盘空间和文件访问权限。"
    }
}
