import XCTest
@testable import R1Core

private actor ControlledTitleFetcher: LinkTitleFetching {
    var calls = 0
    var pending: [CheckedContinuation<String?, Never>] = []
    func title(for url: URL) async -> String? {
        calls += 1
        return await withCheckedContinuation { pending.append($0) }
    }
    func resolve(_ title: String?) { if !pending.isEmpty { pending.removeFirst().resume(returning: title) } }
    func finish() { for continuation in pending { continuation.resume(returning: nil) }; pending = [] }
}

@MainActor final class LinkTitleEnricherTests: XCTestCase {
    private func fixture() -> (HistoryStore, ControlledTitleFetcher) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fetcher = ControlledTitleFetcher()
        addTeardownBlock { await fetcher.finish(); try? FileManager.default.removeItem(at: directory) }
        return (HistoryStore(fileURL: directory.appendingPathComponent("history.json")), fetcher)
    }
    private func until(_ condition: @escaping @MainActor () async -> Bool) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !(await condition()) {
            if ContinuousClock.now >= deadline { XCTFail("Title pipeline did not reach expected state"); return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
    func testOnlyTwoFetchesRunAtOnceAndMetadataDoesNotTriggerRepeatRequests() async {
        let (history, fetcher) = fixture()
        for path in ["one", "two", "three"] { history.capture("https://example.com/\(path)") }
        let enricher = LinkTitleEnricher(history: history, fetcher: fetcher)
        defer { enricher.stop() }
        await until { await fetcher.calls == 2 }
        let pending = await fetcher.pending.count
        XCTAssertEqual(pending, 2)
        await fetcher.resolve("网页标题")
        await until { await fetcher.calls == 3 }
        await until { history.entries.contains { $0.webTitle == "网页标题" } }
        history.setFavorite(Set(history.entries.map(\.id)), isFavorite: true)
        let calls = await fetcher.calls
        XCTAssertEqual(calls, 3)
    }
    func testDeletedCardCannotReturnAndManualNameSurvivesLateResponse() async throws {
        let (history, fetcher) = fixture()
        history.capture("https://example.com/one")
        let entry = try XCTUnwrap(history.entries.first)
        let enricher = LinkTitleEnricher(history: history, fetcher: fetcher)
        defer { enricher.stop() }
        await until { await fetcher.calls == 1 }
        history.rename(entry.id, title: "手动名称")
        await fetcher.resolve("自动标题")
        await until { history.entries.first?.webTitle == "自动标题" }
        XCTAssertEqual(history.entries.first?.displayTitle, "手动名称")
        enricher.refresh(entry.id)
        await until { await fetcher.calls == 2 }
        history.delete(entry.id)
        await fetcher.resolve("被删除卡片的标题")
        history.capture("text card")
        XCTAssertEqual(history.entries.map(\.text), ["text card"])
    }
    func testFailureCanBeExplicitlyRetriedAndExistingNamesSkipAutomaticNetwork() async throws {
        let (history, fetcher) = fixture()
        history.capture("https://example.com/named")
        history.rename(try XCTUnwrap(history.entries.first?.id), title: "already named")
        let enricher = LinkTitleEnricher(history: history, fetcher: fetcher)
        defer { enricher.stop() }
        let initialCalls = await fetcher.calls
        XCTAssertEqual(initialCalls, 0)
        history.capture("https://example.com/new")
        let entry = try XCTUnwrap(history.entries.first)
        await until { await fetcher.calls == 1 }
        await fetcher.resolve(nil)
        await until { !enricher.isFetching(entry.id) }
        history.toggleFavorite(entry.id)
        let callsAfterFailure = await fetcher.calls
        XCTAssertEqual(callsAfterFailure, 1)
        enricher.refresh(entry.id)
        await until { await fetcher.calls == 2 }
        await fetcher.resolve("retried title")
        await until { history.entries.first?.displayTitle == "retried title" }
    }
}
