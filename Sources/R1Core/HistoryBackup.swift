import Foundation
import CryptoKit

/// Bounds are inclusive at the start and exclusive at the end. Filtering never sorts.
public struct HistoryExportRange: Sendable {
    public let start: Date?
    public let end: Date?
    public init(start: Date? = nil, end: Date? = nil) { self.start = start; self.end = end }
    public func select(_ entries: [ClipboardEntry]) -> [ClipboardEntry] {
        entries.filter { entry in
            (start == nil || entry.capturedAt >= start!) && (end == nil || entry.capturedAt < end!)
        }
    }
}

public enum HistoryExportPeriod: String, CaseIterable, Sendable {
    case oneDay, sevenDays, fourteenDays, thirtyDays, all
    public var title: String {
        switch self {
        case .oneDay: "最近 1 天"
        case .sevenDays: "最近 7 天"
        case .fourteenDays: "最近 14 天"
        case .thirtyDays: "最近 30 天（一个月）"
        case .all: "全部历史"
        }
    }
    public func range(at now: Date = Date(), calendar: Calendar = .current) -> HistoryExportRange {
        let start: Date?
        switch self {
        case .oneDay: start = calendar.date(byAdding: .day, value: -1, to: now)
        case .sevenDays: start = calendar.date(byAdding: .day, value: -7, to: now)
        case .fourteenDays: start = calendar.date(byAdding: .day, value: -14, to: now)
        case .thirtyDays: start = calendar.date(byAdding: .day, value: -30, to: now)
        case .all: start = nil
        }
        return HistoryExportRange(start: start)
    }
}

public enum HistoryBackupError: LocalizedError {
    case invalid, unsupportedVersion, imageIntegrity, tooLarge
    public var errorDescription: String? {
        switch self {
        case .invalid: "文件不是有效的 r1 历史 JSON，或含有无效卡片。"
        case .unsupportedVersion: "备份版本不受支持，请使用更新版本的 r1。"
        case .imageIntegrity: "图片完整性校验失败，请重新导出原始备份。"
        case .tooLarge: "单次备份最多 512 MiB、100,000 张卡片。请缩小时间范围，分批导出导入。"
        }
    }
}

/// One portable JSON: original image bytes are base64, never thumbnails or re-encoded images.
/// Entries are an ordered sequence; checksums detect accidental image loss/corruption.
/// File cards remain references and never export app-scoped access grants.
public enum HistoryBackup {
    public static let maximumBytes = 512 * 1024 * 1024
    public static let maximumEntries = 100_000
    private struct Document: Codable {
        let format: String
        let version: Int
        let exportedAt: Date
        let entries: [ClipboardEntry]
        let imageSHA256: [String: String]
    }
    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    public static func encode(_ entries: [ClipboardEntry], at date: Date = Date()) throws -> Data {
        guard entries.count <= maximumEntries else { throw HistoryBackupError.tooLarge }
        var hashes: [String: String] = [:]
        let portable = entries.map { value in
            var entry = value
            entry.fileBookmarks = nil
            if let data = entry.mediaContent?.imageData { hashes[entry.id.uuidString] = digest(data) }
            return entry
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(Document(format: "r1-history", version: 1, exportedAt: date,
                                              entries: portable, imageSHA256: hashes))
        guard data.count <= maximumBytes else { throw HistoryBackupError.tooLarge }
        return data
    }
    public static func decode(_ data: Data, maxTextBytes: Int = 65_536) throws -> [ClipboardEntry] {
        guard data.count <= maximumBytes else { throw HistoryBackupError.tooLarge }
        let entries: [ClipboardEntry]
        do {
            let decoder = JSONDecoder()
            if data.first(where: { ![9, 10, 13, 32].contains($0) }) == 91 { // Legacy raw history array.
                entries = try decoder.decode([ClipboardEntry].self, from: data)
            } else {
                // Read the header first to distinguish future formats from damaged v1 documents.
                struct Header: Decodable { let format: String; let version: Int }
                let header = try decoder.decode(Header.self, from: data)
                guard header.format == "r1-history" else { throw HistoryBackupError.invalid }
                guard header.version == 1 else { throw HistoryBackupError.unsupportedVersion }
                let document = try decoder.decode(Document.self, from: data)
                entries = document.entries
                var imageIDs = Set<String>()
                for entry in entries {
                    if let image = entry.mediaContent?.imageData {
                        guard document.imageSHA256[entry.id.uuidString] == digest(image) else {
                            throw HistoryBackupError.imageIntegrity
                        }
                        imageIDs.insert(entry.id.uuidString)
                    }
                }
                guard imageIDs == Set(document.imageSHA256.keys) else { throw HistoryBackupError.imageIntegrity }
            }
        } catch let error as HistoryBackupError { throw error }
        catch { throw HistoryBackupError.invalid }
        guard entries.count <= maximumEntries else { throw HistoryBackupError.tooLarge }
        return try entries.map { value in
            var entry = value
            guard !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  entry.text.utf8.count <= maxTextBytes,
                  entry.createdAt.timeIntervalSinceReferenceDate.isFinite,
                  entry.capturedAt.timeIntervalSinceReferenceDate.isFinite else { throw HistoryBackupError.invalid }
            if entry.kind == .image || entry.kind == .file {
                guard let media = entry.mediaContent?.normalized,
                      entry.kind == (media.imageData == nil ? .file : .image) else { throw HistoryBackupError.invalid }
                entry.mediaContent = media
            } else if entry.mediaContent != nil { throw HistoryBackupError.invalid }
            entry.fileBookmarks = nil
            entry.richContent = entry.richContent?.normalized
            entry.source = entry.source?.normalized
            entry.customTitle = CardTitle.normalize(entry.customTitle)
            entry.webTitle = entry.kind == .link ? CardTitle.normalize(entry.webTitle) : nil
            return entry
        }
    }

    /// Existing duplicates win. Merge by recency without rearranging either sequence;
    /// equal timestamps prefer the local sequence. An empty store restores exact backup order.
    static func merge(local: [ClipboardEntry], imported: [ClipboardEntry]) -> [ClipboardEntry] {
        var ids = Set(local.map(\.id)), identities = Set(local.map(\.identity))
        let additions = imported.filter { entry in
            guard !ids.contains(entry.id), !identities.contains(entry.identity) else { return false }
            ids.insert(entry.id); identities.insert(entry.identity)
            return true
        }
        var result: [ClipboardEntry] = []
        result.reserveCapacity(local.count + additions.count)
        var left = 0, right = 0
        while left < local.count && right < additions.count {
            if local[left].capturedAt >= additions[right].capturedAt {
                result.append(local[left]); left += 1
            } else { result.append(additions[right]); right += 1 }
        }
        result.append(contentsOf: local[left...]); result.append(contentsOf: additions[right...])
        return result
    }
}
