import Foundation
import Combine
import Darwin

public enum HistoryRetentionPolicy: String, CaseIterable, Codable, Sendable {
    case oneDay, sevenDays, fourteenDays, thirtyDays, quarter, year, threeYears, unlimited
    public var title: String {
        switch self {
        case .oneDay: "1 天"
        case .sevenDays: "7 天"
        case .fourteenDays: "14 天"
        case .thirtyDays: "30 天（一个月）"
        case .quarter: "一个季度"
        case .year: "1 年"
        case .threeYears: "3 年"
        case .unlimited: "不限"
        }
    }
    public func cutoff(at date: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .oneDay: calendar.date(byAdding: .day, value: -1, to: date)
        case .sevenDays: calendar.date(byAdding: .day, value: -7, to: date)
        case .fourteenDays: calendar.date(byAdding: .day, value: -14, to: date)
        case .thirtyDays: calendar.date(byAdding: .day, value: -30, to: date)
        case .quarter: calendar.date(byAdding: .month, value: -3, to: date)
        case .year: calendar.date(byAdding: .year, value: -1, to: date)
        case .threeYears: calendar.date(byAdding: .year, value: -3, to: date)
        case .unlimited: nil
        }
    }
}

public struct HistoryRetentionChange: Identifiable, Sendable {
    public let id = UUID()
    public let policy: HistoryRetentionPolicy
    public let cutoff: Date?
    public let expiredCount: Int
}

/// Settings share the history's local (or isolated test) directory. Loading is
/// read-only; cleanup runs only when the application explicitly maintains it.
@MainActor public final class HistoryRetentionController: ObservableObject {
    @Published public private(set) var policy: HistoryRetentionPolicy = .unlimited
    @Published public private(set) var errorMessage: String?
    public private(set) var canChange = true
    public let settingsURL: URL
    private let history: HistoryStore
    private struct Settings: Codable { let policy: HistoryRetentionPolicy }

    public init(history: HistoryStore, settingsURL: URL? = nil) {
        self.history = history
        self.settingsURL = settingsURL ?? history.fileURL.deletingLastPathComponent().appendingPathComponent("history-retention.json")
        guard FileManager.default.fileExists(atPath: self.settingsURL.path) else { return }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: self.settingsURL.path)
            guard let size = attributes[.size] as? NSNumber, size.intValue <= 4096 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            policy = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: self.settingsURL)).policy
        } catch {
            canChange = false
            errorMessage = "保留时长配置读取失败，已暂停自动清理并保留原文件。"
        }
    }
    public func preview(_ policy: HistoryRetentionPolicy, at date: Date = Date()) -> HistoryRetentionChange {
        let cutoff = policy.cutoff(at: date)
        return HistoryRetentionChange(policy: policy, cutoff: cutoff, expiredCount: history.expiredEntryCount(before: cutoff))
    }
    /// UI confirms a preview before calling this when existing cards expire.
    /// Recheck favorites and recency at deletion time; never delete a newly
    /// favorited/reused card because an older preview included it.
    @discardableResult public func apply(_ change: HistoryRetentionChange) -> Bool {
        guard canChange else { return false }
        do {
            let directory = settingsURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            let temporary = directory.appendingPathComponent(".retention-\(UUID().uuidString).tmp")
            defer { try? FileManager.default.removeItem(at: temporary) }
            try JSONEncoder().encode(Settings(policy: change.policy)).write(to: temporary, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
            guard Darwin.rename(temporary.path, settingsURL.path) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
        } catch {
            errorMessage = "无法保存保留时长，配置和历史记录均未更改。"
            return false
        }
        policy = change.policy
        guard history.pruneHistory(before: change.cutoff) else {
            errorMessage = "保留时长已保存，但清理失败，历史记录已保留。稍后会自动重试。"
            return false
        }
        errorMessage = nil
        return true
    }
    @discardableResult public func maintain(at date: Date = Date()) -> Bool {
        guard canChange else { return false }
        guard history.pruneHistory(before: policy.cutoff(at: date)) else {
            errorMessage = "自动清理失败，历史记录已保留，稍后会重试。"
            return false
        }
        errorMessage = nil
        return true
    }
}
