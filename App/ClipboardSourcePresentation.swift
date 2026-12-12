import AppKit
import R1Core
import SwiftUI

@MainActor final class ClipboardSourcePresentation: NSObject {
    let icon: NSImage
    let palette: ClipboardIconPalette
    init(icon: NSImage, palette: ClipboardIconPalette) {
        self.icon = icon; self.palette = palette
    }
}

@MainActor enum ClipboardSourceIcons {
    private static let cache: NSCache<NSString, ClipboardSourcePresentation> = {
        let cache = NSCache<NSString, ClipboardSourcePresentation>()
        cache.countLimit = 64
        cache.totalCostLimit = 4 * 1_048_576
        return cache
    }()
    private static var pending: [String: Task<ClipboardSourcePresentation?, Never>] = [:]
    private static var missing: [String: Date] = [:]

    /// A body evaluation only reads memory; it never queries LaunchServices,
    /// loads an application icon or samples pixels synchronously.
    static func presentation(for source: ClipboardSource?) -> ClipboardSourcePresentation? {
        guard let identifier = source?.normalized?.bundleIdentifier else { return nil }
        return cache.object(forKey: identifier as NSString)
    }
    static func load(for source: ClipboardSource?) async -> ClipboardSourcePresentation? {
        guard !Task.isCancelled, let identifier = source?.normalized?.bundleIdentifier,
              !["com.apple.systempreferences", "com.apple.systemsettings"].contains(identifier) else { return nil }
        if let cached = cache.object(forKey: identifier as NSString) { return cached }
        if let expiry = missing[identifier], expiry > Date() { return nil }
        if let task = pending[identifier] { return await task.value }
        let task = Task { @MainActor in
            let prepared = try? await ClipboardResourceWorker.prepare { prepare(identifier: identifier) }
            guard let prepared else {
                // Retry eventually if an app is installed while r1 stays open.
                if missing.count >= 128 { missing.removeAll(keepingCapacity: true) }
                missing[identifier] = Date().addingTimeInterval(60)
                return nil as ClipboardSourcePresentation?
            }
            let presentation = ClipboardSourcePresentation(
                icon: NSImage(cgImage: prepared.image, size: NSSize(width: 32, height: 32)),
                palette: prepared.palette)
            cache.setObject(presentation, forKey: identifier as NSString, cost: 128 * 128 * 4)
            return presentation
        }
        pending[identifier] = task
        let result = await task.value
        pending[identifier] = nil
        return result
    }
    private struct Prepared: @unchecked Sendable {
        let image: CGImage
        let palette: ClipboardIconPalette
    }
    nonisolated private static func prepare(identifier: String) -> Prepared? {
        precondition(!Thread.isMainThread)
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        var proposedRect = NSRect(x: 0, y: 0, width: 128, height: 128)
        guard let original = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) else { return nil }
        func render(_ size: Int) -> (CGImage, [UInt8])? {
            var pixels = [UInt8](repeating: 0, count: size * size * 4)
            let bitmap: CGImage? = pixels.withUnsafeMutableBytes { storage in
                guard let context = CGContext(data: storage.baseAddress, width: size, height: size,
                    bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
                context.interpolationQuality = .high
                context.draw(original, in: CGRect(x: 0, y: 0, width: size, height: size))
                return context.makeImage()
            }
            return bitmap.map { ($0, pixels) }
        }
        guard let display = render(128), let sample = render(32) else { return nil }
        return Prepared(image: display.0, palette: ClipboardIconPalette.sample(sample.1))
    }
}

struct ClipboardSourceIcon: View {
    let source: ClipboardSource?
    var fallback = "app"
    @State private var presentation: ClipboardSourcePresentation?
    @State private var loadedIdentifier: String?
    var body: some View {
        Group {
            if loadedIdentifier == source?.normalized?.bundleIdentifier, let presentation {
                Image(nsImage: presentation.icon).resizable().interpolation(.high)
            } else { Image(systemName: fallback) }
        }.task(id: source?.normalized?.bundleIdentifier) {
            let prepared = await ClipboardSourceIcons.load(for: source)
            guard !Task.isCancelled else { return }
            presentation = prepared
            loadedIdentifier = source?.normalized?.bundleIdentifier
        }
    }
}
