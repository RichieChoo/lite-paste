import Foundation
import CryptoKit
import ImageIO

/// Images are saved locally as original bytes. Files remain references to the
/// user's originals; collecting a clipboard file never copies or edits it.
public enum ClipboardMediaContent: Codable, Equatable, Sendable {
    case image(data: Data, type: String, name: String)
    case files([URL])

    public var imageData: Data? {
        if case .image(let data, _, _) = self { return data }
        return nil
    }
    public var fileURLs: [URL] {
        if case .files(let urls) = self { return urls }
        return []
    }
    public var displayName: String {
        switch self {
        case .image(_, _, let name): return name
        case .files(let urls): return urls.map(\.lastPathComponent).joined(separator: "\n")
        }
    }
    public var plainText: String? {
        if case .files(let urls) = self { return urls.map(\.path).joined(separator: "\n") }
        return nil // Images have no OCR or text search.
    }
    public var identity: String {
        switch self {
        case .image(let data, _, _): return "image:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        case .files(let urls):
            let data = (try? JSONEncoder().encode(urls.map(\.absoluteString))) ?? Data()
            return "files:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
    }
    public var normalized: Self? {
        switch self {
        case .image(let data, let type, let name):
            guard !data.isEmpty, data.count <= 10 * 1024 * 1024,
                  ["public.png", "public.tiff", "public.jpeg", "public.heic", "com.compuserve.gif", "org.webmproject.webp"].contains(type),
                  let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
                  CGImageSourceGetType(source) as String? == type,
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0, width <= 16384, height <= 16384,
                  Double(width) * Double(height) <= 80_000_000 else { return nil }
            return .image(data: data, type: type, name: String(name.prefix(200)).isEmpty ? "图片" : String(name.prefix(200)))
        case .files(let urls):
            guard !urls.isEmpty, urls.count <= 32,
                  urls.allSatisfy({ $0.isFileURL && !$0.path.isEmpty && $0.absoluteString.utf8.count <= 4096 }) else { return nil }
            var seen = Set<URL>()
            return .files(urls.filter { seen.insert($0).inserted })
        }
    }
}
