import Foundation
import CoreFoundation

public protocol LinkTitleFetching: Sendable {
    func title(for url: URL) async -> String?
}

public struct WebPageTitleFetcher: LinkTitleFetching {
    private let session: URLSession
    public init(session: URLSession? = nil) {
        if let session { self.session = session }
        else {
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.httpCookieStorage = nil
            config.urlCredentialStorage = nil
            config.urlCache = nil
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.timeoutIntervalForRequest = 6
            config.timeoutIntervalForResource = 8
            config.httpMaximumConnectionsPerHost = 2
            self.session = URLSession(configuration: config)
        }
    }
    public func title(for url: URL) async -> String? {
        guard !Task.isCancelled, Self.supported(url) else { return nil }
        do {
            let (bytes, response) = try await session.bytes(for: Self.request(url), delegate: TitleRequestDelegate())
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  response.url.map(Self.supported) == true,
                  response.mimeType.map({ ["text/html", "application/xhtml+xml"].contains($0.lowercased()) }) ?? true else { return nil }
            var data = Data()
            data.reserveCapacity(8192)
            for try await byte in bytes {
                guard !Task.isCancelled else { return nil }
                data.append(byte)
                if data.count % 1024 == 0 {
                    let html = Self.decode(data, encoding: response.textEncodingName)
                    if let title = HTMLTitleParser.title(in: html) { return title }
                }
                if data.count >= 262_144 { break }
            }
            guard !Task.isCancelled else { return nil }
            return HTMLTitleParser.title(in: Self.decode(data, encoding: response.textEncodingName))
        } catch { return nil }
    }
    fileprivate static func supported(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") &&
            !(url.host ?? "").isEmpty && url.user == nil && url.password == nil
    }
    fileprivate static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.httpShouldHandleCookies = false
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        request.setValue("r1/0.1 (Link Title)", forHTTPHeaderField: "User-Agent")
        return request
    }
    private static func decode(_ data: Data, encoding: String?) -> String {
        var name = encoding
        if name == nil {
            let prefix = String(decoding: data.prefix(8192), as: UTF8.self)
            if let match = prefix.range(of: "charset\\s*=\\s*[\"']?\\s*([a-zA-Z0-9_-]+)", options: [.regularExpression, .caseInsensitive]) {
                name = String(prefix[match]).components(separatedBy: "=").last?
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'")))
            }
        }
        if let name {
            let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            // A streamed chunk can end mid-character after a complete title.
            // Do not reinterpret the entire UTF-8 head as Windows-1252.
            if cf == CFStringBuiltInEncodings.UTF8.rawValue { return String(decoding: data, as: UTF8.self) }
            if cf != kCFStringEncodingInvalidId {
                let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
                for tail in 0...min(3, data.count) {
                    if let value = String(data: data.dropLast(tail), encoding: encoding) { return value }
                }
            }
        }
        for tail in 0...min(3, data.count) {
            if let value = String(data: data.dropLast(tail), encoding: .utf8) { return value }
        }
        return String(data: data, encoding: .windowsCP1252) ?? ""
    }
}

/// Each request owns its delegate; the only mutable field is protected by lock.
private final class TitleRequestDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var redirects = 0
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        let allowed = lock.withLock { redirects += 1; return redirects <= 3 }
        guard allowed, let url = request.url, WebPageTitleFetcher.supported(url) else { return nil }
        return WebPageTitleFetcher.request(url)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge)
        async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
            ? (.performDefaultHandling, nil) : (.cancelAuthenticationChallenge, nil)
    }
}
