import AppKit
import QuartzCore
import R1Core

/// Own named pasteboard and synthetic history only. No global keyboard events.
@main struct DirectPasteLatencyProbe {
    @MainActor final class Destination: DirectPasteAccess {
        var isAuthorized = true
        var ownPID: Int32 = 10
        var frontmostPID: Int32? = 20
        var submittedAt: Double?
        func isRunning(_ pid: Int32) -> Bool { pid == 20 }
        func isDestinationFocused(_ pid: Int32) -> Bool { pid == 20 }
        func activate(_ pid: Int32) -> Bool { true }
        func sendPaste(_ pid: Int32) -> Bool { submittedAt = CACurrentMediaTime(); return true }
    }
    @MainActor static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("r1-paste-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("history.json")
        var entries: [ClipboardEntry] = []
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 512, pixelsHigh: 512,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        var random: UInt64 = 37
        for i in stride(from: 0, to: image.bytesPerRow * image.pixelsHigh, by: 4) {
            random ^= random << 13; random ^= random >> 7; random ^= random << 17
            image.bitmapData![i] = UInt8(truncatingIfNeeded: random)
            image.bitmapData![i + 1] = UInt8(truncatingIfNeeded: random >> 8)
            image.bitmapData![i + 2] = UInt8(truncatingIfNeeded: random >> 16)
            image.bitmapData![i + 3] = 255
        }
        for index in 0..<2000 {
            var entry = try JSONDecoder().decode(ClipboardEntry.self, from: JSONSerialization.data(withJSONObject: [
                "id": UUID().uuidString, "text": "Synthetic card \(index) " + String(repeating: "Local fixture. ", count: 100),
                "kind": "text", "createdAt": 1.0, "capturedAt": 1.0, "isFavorite": false]))
            if index < 16 {
                image.bitmapData![0] = UInt8(index)
                let png = image.representation(using: .png, properties: [:])!
                entry.kind = .image; entry.text = "Fixture image \(index)"
                entry.mediaContent = .image(data: png, type: "public.png", name: entry.text)
            }
            entries.append(entry)
        }
        try JSONEncoder().encode(entries).write(to: file)
        if let index = CommandLine.arguments.firstIndex(of: "--fixture"), CommandLine.arguments.count > index + 1 {
            try Data(contentsOf: file).write(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
        }
        let bytes = try Data(contentsOf: file).count
        let history = HistoryStore(fileURL: file)
        precondition(history.entries.count == 2000)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: board))
        let access = Destination()
        let coordinator = DirectPasteCoordinator(access: access)
        var samples: [Double] = []
        for index in 0..<6 {
            let selected = entries[100 + index]
            monitor.setPanelVisible(true)
            let start = CACurrentMediaTime()
            let result = await coordinator.perform(targetPID: 20, copy: { monitor.copy(selected) }, dismiss: {
                // Model the existing AppKit animation separately from disk latency.
                if CommandLine.arguments.contains("--build41-animation") { try? await Task.sleep(for: .milliseconds(240)) }
                monitor.setPanelVisible(false)
            })
            precondition(result == .submitted)
            precondition(board.string(forType: .string) == selected.text)
            samples.append((access.submittedAt! - start) * 1000)
            // Wait for durable recency without placing persistence in front of Paste.
            for _ in 0..<1000 {
                if history.entries.first?.id == selected.id { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            precondition(history.entries.first?.id == selected.id)
            precondition(HistoryStore(fileURL: file).entries == history.entries)
        }
        let result: [String: Any] = ["entries": 2000, "images": 16, "jsonBytes": bytes,
            "millisecondsToSubmitted": samples, "meanMS": samples.reduce(0, +) / Double(samples.count),
            "scope": "real copy, monitor close and history persistence; simulated destination; no system events"]
        print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
    }
}
