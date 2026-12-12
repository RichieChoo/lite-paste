import AppKit
import ImageIO
import R1Core
import SwiftUI

@MainActor
enum ClipboardMediaPreview {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 16 * 1024 * 1024
        cache.countLimit = 32
        return cache
    }()
    static func image(for entry: ClipboardEntry) async -> NSImage? {
        guard !Task.isCancelled, let data = entry.mediaContent?.imageData else { return nil }
        let key = entry.id.uuidString as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let thumbnail = try? await ClipboardResourceWorker.prepare({ ClipboardThumbnailDecoder.decode(data) }),
              !Task.isCancelled else { return nil }
        let image = NSImage(cgImage: thumbnail, size: NSSize(width: thumbnail.width, height: thumbnail.height))
        cache.setObject(image, forKey: key, cost: thumbnail.width * thumbnail.height * 4)
        return image
    }
}

/// The shared worker bounds transient memory when many large images enter view.
/// ImageIO runs away from the main actor; NSImage and its cache stay on it.
private enum ClipboardThumbnailDecoder {
    static func decode(_ data: Data) -> CGImage? {
        precondition(!Thread.isMainThread)
        guard
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0,
                [kCGImageSourceCreateThumbnailFromImageAlways: true,
                 kCGImageSourceCreateThumbnailWithTransform: true,
                 kCGImageSourceShouldCacheImmediately: true,
                 kCGImageSourceThumbnailMaxPixelSize: 512] as CFDictionary)
    }
}

struct ClipboardImagePreview: View {
    let entry: ClipboardEntry
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                Image(systemName: "photo").font(.system(size: 36))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.task(id: entry.id) {
            image = await ClipboardMediaPreview.image(for: entry)
        }
    }
}
