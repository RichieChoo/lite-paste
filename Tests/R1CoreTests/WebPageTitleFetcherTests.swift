import XCTest
@testable import R1Core

private final class TitleFixtureProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "r1-title.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let path = url.path
        var contentType = "text/html; charset=utf-8"
        var status = 200
        var body = Data("<html><head><title>网页 &amp; 标题</title></head><body>fixture</body></html>".utf8)
        if path == "/json" { contentType = "application/json" }
        if path == "/auth" { status = 401 }
        if path == "/huge" { body = Data(("<head>" + String(repeating: " ", count: 270_000) + "<title>too late</title></head>").utf8) }
        if path == "/latin" {
            contentType = "text/html; charset=iso-8859-1"
            body = Data(Array("<title>Caf".utf8) + [233] + Array("</title>".utf8))
        }
        if path == "/partial-utf8" {
            body = Data("<head><title>中文标题</title></head><body>".utf8)
            body.append(Data(repeating: 32, count: 1023 - body.count))
            body.append(contentsOf: [0xE4, 0xB8, 0xAD])
        }
        if path == "/privacy" {
            let clean = request.httpMethod == "GET" && !request.httpShouldHandleCookies &&
                request.value(forHTTPHeaderField: "Cookie") == nil && request.value(forHTTPHeaderField: "Authorization") == nil
            body = Data("<title>\(clean ? "clean" : "leak")</title>".utf8)
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": contentType])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor final class WebPageTitleFetcherTests: XCTestCase {
    private func fetcher() -> WebPageTitleFetcher {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TitleFixtureProtocol.self]
        config.httpCookieStorage = nil; config.urlCredentialStorage = nil
        let session = URLSession(configuration: config)
        addTeardownBlock { session.invalidateAndCancel() }
        return WebPageTitleFetcher(session: session)
    }
    func testFetchesHTMLTitleWithRealURLSessionPipelineAndLegacyEncoding() async {
        let fetcher = fetcher()
        let utf8 = await fetcher.title(for: URL(string: "https://r1-title.test/ok")!)
        let latin = await fetcher.title(for: URL(string: "https://r1-title.test/latin")!)
        XCTAssertEqual(utf8, "网页 & 标题")
        XCTAssertEqual(latin, "Café")
    }
    func testDoesNotReturnAuthErrorNonHTMLOrUnboundedLateTitle() async {
        let fetcher = fetcher()
        for path in ["auth", "json", "huge"] {
            let result = await fetcher.title(for: URL(string: "https://r1-title.test/\(path)")!)
            XCTAssertNil(result)
        }
    }
    func testRejectsCredentialsAndNonHTTPAndHonorsCancellation() async {
        let fetcher = fetcher()
        for raw in ["file:///tmp/fixture.html", "https://user:secret@r1-title.test/ok"] {
            let title = await fetcher.title(for: URL(string: raw)!)
            XCTAssertNil(title)
        }
        let task = Task { await fetcher.title(for: URL(string: "https://r1-title.test/ok")!) }
        task.cancel()
        let title = await task.value
        XCTAssertNil(title)
    }
    func testRequestIsGETWithoutCookiesOrAuthentication() async {
        let title = await fetcher().title(for: URL(string: "https://r1-title.test/privacy")!)
        XCTAssertEqual(title, "clean")
    }
    func testChunkEndingMidUTF8CharacterDoesNotCorruptEarlierChineseTitle() async {
        let title = await fetcher().title(for: URL(string: "https://r1-title.test/partial-utf8")!)
        XCTAssertEqual(title, "中文标题")
    }
}
