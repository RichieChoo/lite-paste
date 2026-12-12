import AppKit
import R1Core

private final class Workload: @unchecked Sendable {
    private let lock = NSLock()
    private var active = 0
    private(set) var peak = 0
    func run() -> Bool {
        precondition(!Thread.isMainThread)
        lock.lock(); active += 1; peak = max(peak, active); lock.unlock()
        Thread.sleep(forTimeInterval: 0.008)
        lock.lock(); active -= 1; lock.unlock()
        return true
    }
}

@main struct ResourceWorkerProbe {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let workload = Workload()
        var heartbeats = 0
        let heartbeat = Task { @MainActor in
            while !Task.isCancelled {
                heartbeats += 1
                try? await Task.sleep(for: .milliseconds(4))
            }
        }
        await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<24 { group.addTask { (try? await ClipboardResourceWorker.prepare { workload.run() }) ?? false } }
            for await value in group { precondition(value) }
        }
        heartbeat.cancel()
        precondition(workload.peak == 2 && heartbeats > 5, "Resource work must overlap, stay bounded and release the UI actor")
        let cancelled = Task { try await ClipboardResourceWorker.prepare { () -> Bool in fatalError("Cancelled queued work must not execute") } }
        cancelled.cancel()
        do { _ = try await cancelled.value; fatalError("Expected cancellation") }
        catch is CancellationError {}
        let source = ClipboardSource(name: "Finder", bundleIdentifier: "com.apple.finder")
        let icons = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
            for _ in 0..<12 { group.addTask { await ClipboardSourceIcons.load(for: source) != nil } }
            var values: [Bool] = []
            for await value in group { values.append(value) }
            return values
        }
        precondition(icons.allSatisfy { $0 })
        let first = await ClipboardSourceIcons.load(for: source)
        let second = await ClipboardSourceIcons.load(for: source)
        precondition(first === second && first != nil, "Concurrent requests must share a cached icon")
        let missing = await ClipboardSourceIcons.load(for: ClipboardSource(name: "Synthetic", bundleIdentifier: "com.sleepworks.fixture.missing"))
        precondition(missing == nil)
        let original = "struct LongFixture { " + String(repeating: "完整内容🧪", count: 8_000) + " }"
        let entry = try JSONDecoder().decode(ClipboardEntry.self, from: JSONSerialization.data(withJSONObject: [
            "id": UUID().uuidString, "text": original, "kind": "text", "createdAt": 1.0,
            "capturedAt": 1.0, "isFavorite": false, "customTitle": String(repeating: "标题", count: 400)]))
        let preview = try await ClipboardResourceWorker.prepare { ClipboardCardPreview.prepare(entry) }
        precondition(preview.text.count == 512 && preview.heading?.count == 128 && preview.label == "代码")
        precondition(entry.text == original, "A bounded display model must never truncate saved/copied/exported content")
        print("Resource worker peak=\(workload.peak), mainActorHeartbeats=\(heartbeats); icon coalescing/cache/missing, bounded Unicode preview and original content: passed")
    }
}
