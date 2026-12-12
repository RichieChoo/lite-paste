import Foundation
import Combine

@MainActor public final class LinkTitleEnricher {
    private let history: HistoryStore
    private let fetcher: any LinkTitleFetching
    private var observer: AnyCancellable?
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var attempted: Set<UUID> = []
    private var forced: Set<UUID> = []
    private var stopped = false
    private let automatic: Bool
    public init(history: HistoryStore, fetcher: any LinkTitleFetching = WebPageTitleFetcher(), automatic: Bool = true) {
        self.history = history; self.fetcher = fetcher
        self.automatic = automatic
        observer = history.$entries.sink { [weak self] entries in self?.reconcile(entries) }
    }
    public func isFetching(_ id: UUID) -> Bool { tasks[id] != nil }
    public func refresh(_ id: UUID) {
        guard !stopped, !isFetching(id), history.entries.contains(where: { $0.id == id && $0.kind == .link }) else { return }
        forced.insert(id); attempted.remove(id)
        reconcile(history.entries)
    }
    public func stop() {
        stopped = true; observer = nil
        tasks.values.forEach { $0.cancel() }; tasks = [:]
    }
    private func reconcile(_ entries: [ClipboardEntry]) {
        guard !stopped else { return }
        let ids = Set(entries.map(\.id))
        attempted.formIntersection(ids); forced.formIntersection(ids)
        for id in Array(tasks.keys) where !ids.contains(id) { tasks.removeValue(forKey: id)?.cancel() }
        for entry in entries {
            guard tasks.count < 2 else { break }
            guard entry.kind == .link, !attempted.contains(entry.id), !isFetching(entry.id),
                  forced.contains(entry.id) || (automatic && entry.webTitle == nil && entry.customTitle == nil),
                  let url = URL(string: entry.text.trimmingCharacters(in: .whitespacesAndNewlines)) else { continue }
            attempted.insert(entry.id)
            let fetcher = fetcher
            tasks[entry.id] = Task { [weak self] in
                let title = await fetcher.title(for: url)
                guard !Task.isCancelled else { return }
                self?.completed(entry, title: title)
            }
        }
    }
    private func completed(_ entry: ClipboardEntry, title: String?) {
        tasks.removeValue(forKey: entry.id); forced.remove(entry.id)
        if let title { history.setWebTitle(title, for: entry.id, expectedText: entry.text) }
        reconcile(history.entries)
    }
}
