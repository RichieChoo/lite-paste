import AppKit
import ImageIO
import QuartzCore
import R1Core

@main struct ThumbnailDecodingProbe {
    @MainActor static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("r1-images-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let context = CGContext(data: nil, width: 6000, height: 4000, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 6000, height: 4000))
        let bytes = NSMutableData()
        let destination = CGImageDestinationCreateWithData(bytes, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(destination))
        let data = bytes as Data
        precondition(history.captureMedia(.image(data: data, type: "public.png", name: "Synthetic large image")))
        let original = history.entries[0]
        var ticks = 0
        let heartbeat = Task { @MainActor in
            while !Task.isCancelled {
                ticks += 1
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        await Task.yield()
        let start = CACurrentMediaTime()
        for _ in 0..<6 {
            var entry = original
            entry.id = UUID() // Six uncached images, sharing only synthetic bytes.
            let image = await ClipboardMediaPreview.image(for: entry)
            precondition(image != nil && max(image!.size.width, image!.size.height) <= 512)
        }
        heartbeat.cancel()
        let result = "six6000x4000ImagesMS=\((CACurrentMediaTime() - start) * 1000) mainActorHeartbeats=\(ticks)\n"
        FileHandle.standardOutput.write(Data(result.utf8))
        precondition(ticks > 2, "Thumbnail decoding must release the main actor so input and animation can run")
        precondition(history.entries[0].mediaContent?.imageData == data, "Preview must preserve original bytes")
        let cached = await ClipboardMediaPreview.image(for: original)
        let again = await ClipboardMediaPreview.image(for: original)
        precondition(cached != nil && cached === again)
        var broken = original
        broken.id = UUID()
        broken.mediaContent = .image(data: Data("invalid image".utf8), type: "public.png", name: "Broken")
        let invalid = await ClipboardMediaPreview.image(for: broken)
        precondition(invalid == nil)
        var uncached = original
        uncached.id = UUID()
        let cancelledEntry = uncached
        let cancelled = Task { await ClipboardMediaPreview.image(for: cancelledEntry) }
        cancelled.cancel()
        let cancelledImage = await cancelled.value
        precondition(cancelledImage == nil)
        FileHandle.standardOutput.write(Data("thumbnail size/cache/cancellation/invalid data/original bytes: passed\n".utf8))
    }
}
