import AppKit
import SwiftUI
import R1Core

/// Calls the application's actual async operations with disposable files. No chooser,
/// clipboard, UI events, login item, permission request, or external application.
@main struct HistoryTransferOperationProbe {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("r1-native-backup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = HistoryStore(fileURL: folder.appendingPathComponent("source.json"))
        source.capture("earlier text")
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        memset(bitmap.bitmapData!, 255, bitmap.bytesPerRow * bitmap.pixelsHigh)
        let originalImage = bitmap.representation(using: .png, properties: [:])!
        source.captureMedia(.image(data: originalImage, type: "public.png", name: "original.png"))
        source.capture("newer text")
        source.setFavorite([source.entries[1].id], isFavorite: true)
        let url = folder.appendingPathComponent("backup.json")
        try Data("old backup".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        let exporter = HistoryTransferController(history: source)
        precondition(exporter.responds(to: NSSelectorFromString("panel:validateURL:error:")),
            "NSSavePanel must call the actual validation delegate")
        await exporter.exportHistory(source.entries, to: url)
        precondition(!exporter.isBusy && exporter.failure == nil && exporter.completion != nil)
        let bytes = try Data(contentsOf: url)
        let decoded = try HistoryBackup.decode(bytes)
        precondition(decoded == source.entries, "Export must preserve exact order and metadata")
        precondition(decoded[1].mediaContent?.imageData == originalImage)
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as! NSNumber
        precondition(permissions.intValue == 0o600, "Atomic replacement must set private permissions")
        print("PASS export replacement: exact order, original image, metadata and 0600")

        let target = HistoryStore(fileURL: folder.appendingPathComponent("target.json"))
        let importer = HistoryTransferController(history: target)
        await importer.importHistory(from: url)
        precondition(target.entries == source.entries && importer.failure == nil && !importer.isBusy)
        await importer.importHistory(from: url)
        precondition(target.entries == source.entries && target.entries.count == 3)
        precondition(HistoryStore(fileURL: target.fileURL).entries == source.entries)
        print("PASS import/reimport: durable, original bytes, duplicate-safe and no success modal")

        let corrupt = folder.appendingPathComponent("corrupt.json")
        try Data("not JSON".utf8).write(to: corrupt)
        let before = try Data(contentsOf: target.fileURL)
        await importer.importHistory(from: corrupt)
        let after = try Data(contentsOf: target.fileURL)
        precondition(importer.failure != nil && !importer.isBusy && after == before)
        print("PASS failed import: existing memory and disk remain intact")

        let tooMany = Array(repeating: source.entries[0], count: HistoryBackup.maximumEntries + 1)
        await exporter.exportHistory(tooMany, to: url)
        let unchanged = try Data(contentsOf: url)
        precondition(exporter.failure != nil && !exporter.isBusy && unchanged == bytes)
        print("PASS failed export: existing backup remains intact")

        let selection = HistoryExportSelection()
        precondition(selection.period == .all && selection.range.select(source.entries) == source.entries)
        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
        selection.referenceDate = fixedNow; selection.period = .oneDay
        precondition(selection.range.start == Calendar.current.date(byAdding: .day, value: -1, to: fixedNow))
        selection.period = nil
        selection.startDate = fixedNow; selection.endDate = fixedNow.addingTimeInterval(-86400)
        precondition(selection.invalidDates)
        selection.endDate = fixedNow
        precondition(!selection.invalidDates)
        let dayAfter = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: fixedNow))
        precondition(selection.range.end == dayAfter)
        print("PASS export selection: defaults to all, frozen cutoff and inclusive custom end date")

        let host = NSHostingView(rootView: HistoryExportOptionsView(selection: selection, entries: source.entries))
        host.layoutSubtreeIfNeeded()
        let customHeight = host.fittingSize.height
        selection.period = .all
        for _ in 0..<3 { await Task.yield() }
        host.layoutSubtreeIfNeeded()
        let presetHeight = host.fittingSize.height
        precondition(customHeight > presetHeight, "Custom date rows must expand the accessory, not clip")
        print("PASS native hosting layout: custom \(customHeight)pt, preset \(presetHeight)pt")
    }
}
