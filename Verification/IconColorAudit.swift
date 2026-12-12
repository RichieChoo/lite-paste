import AppKit
import R1Core

/// Local inventory preview. Does not launch source apps or access clipboard data.
@main struct IconColorAudit {
    struct Application: Codable {
        let name: String
        let bundleIdentifier: String?
        let path: String
    }
    struct Result: Codable {
        let application: Application
        let iconFile: String?
        let rawRGB: [Double]?
        let headerRGB: [Double]?
        let dominance: Double?
        let lookupMethod: String
    }
    @MainActor static func installedIcon(_ app: Application) -> ClipboardSourcePresentation? {
        guard !["com.apple.systempreferences", "com.apple.systemsettings"].contains(app.bundleIdentifier ?? "") else { return nil }
        let image = NSWorkspace.shared.icon(forFile: app.path)
        var rect = NSRect(x: 0, y: 0, width: 128, height: 128)
        guard let original = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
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
        return ClipboardSourcePresentation(icon: NSImage(cgImage: display.0, size: NSSize(width: 32, height: 32)),
            palette: ClipboardIconPalette.sample(sample.1))
    }
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        let apps = try JSONDecoder().decode([Application].self,
            from: Data(contentsOf: directory.appendingPathComponent("applications.json")))
        let icons = directory.appendingPathComponent("icons")
        try FileManager.default.createDirectory(at: icons, withIntermediateDirectories: true)
        var results: [Result] = []
        for (index, app) in apps.enumerated() {
            let source = ClipboardSource(name: app.name, bundleIdentifier: app.bundleIdentifier)
            let runtime = await ClipboardSourceIcons.load(for: source)
            guard let presentation = runtime ?? installedIcon(app),
                  let image = presentation.icon.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                results.append(Result(application: app, iconFile: nil, rawRGB: nil, headerRGB: nil, dominance: nil, lookupMethod: "unavailable"))
                continue
            }
            let file = "icons/\(index).png"
            try png.write(to: directory.appendingPathComponent(file))
            let rgb = presentation.palette.header
            let raw = [rgb.red, rgb.green, rgb.blue]
            results.append(Result(application: app, iconFile: file, rawRGB: raw,
                headerRGB: raw.map { 0.86 + $0 * 0.14 }, dominance: presentation.palette.dominance,
                lookupMethod: runtime == nil ? "installed-path-fallback" : "r1"))
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(results).write(to: directory.appendingPathComponent("colors.json"))
        print("Icons sampled: \(results.filter { $0.rawRGB != nil }.count) / \(results.count)")
    }
}
