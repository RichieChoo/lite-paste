import AppKit
import SwiftUI
import R1Core

/// Explicit, allowlisted capture of newly copied public website examples only.
/// No existing history, continuous clipboard polling, permissions or paste events.
@MainActor private final class CaptureSource { var value: ClipboardSource? }
@main struct WebsiteCapture {
 @MainActor static func main() async throws {
  NSApplication.shared.setActivationPolicy(.prohibited)
  let dir = URL(fileURLWithPath: CommandLine.arguments[1])
  let output = URL(fileURLWithPath: CommandLine.arguments[2])
  let history = HistoryStore(fileURL: dir.appendingPathComponent("history.json"))
  let verifiedSource = CaptureSource()
  let monitor = ClipboardMonitor(history: history, pasteboard: AppKitClipboard(pasteboard: .general), sourceProvider: {
   return verifiedSource.value
  })
  monitor.start()
  print("READY; only explicit allowlisted requests will read a new clipboard change.")
  fflush(stdout)
  let allowed = ["com.apple.TextEdit", "com.google.Chrome", "com.apple.Preview", "com.apple.finder"]
  for _ in 0..<36000 {
   let request = dir.appendingPathComponent("request.txt")
   if let raw = try? String(contentsOf: request, encoding: .utf8) {
    try FileManager.default.removeItem(at: request)
    let command = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if command == "render" {
     for (name, scheme, appearance) in [("light", ColorScheme.light, NSAppearance.Name.aqua), ("dark", ColorScheme.dark, NSAppearance.Name.darkAqua)] {
      NSApp.appearance = NSAppearance(named: appearance)
      let layout = QuickPanelLayout(screenWidth: 1440, screenHeight: 900)
      let root = HStack(spacing: 16) {
       ForEach(Array(history.entries.enumerated()), id: \.element.id) { index, entry in
        ClipboardCardFace(entry: entry, title: entry.kind == .image ? "图片" : entry.kind == .file ? "文件" : entry.kind == .link ? "链接" : "文本", symbol: entry.kind == .image ? "photo" : entry.kind == .file ? "doc" : entry.kind == .link ? "link" : "text.alignleft", code: false, selected: index == 0, quickNumber: index + 1, layout: layout)
       }
      }.padding(20).frame(width: 1008, height: 215)
       .environment(\.colorScheme, scheme).environment(\.appearsActive, true)
       .background(Color(nsColor: .windowBackgroundColor))
      let view = NSHostingView(rootView: root)
      view.frame = NSRect(x: 0, y: 0, width: 1008, height: 215)
      let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.contentView = view
      view.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(500))
      view.layoutSubtreeIfNeeded()
      guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2016, pixelsHigh: 430, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { fatalError() }
      bitmap.size = view.bounds.size
      view.cacheDisplay(in: view.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("r1-panel-\(name).png"))
      window.contentView = nil
     }
     monitor.stop(); print("RENDERED \(history.entries.count) real copied examples"); return
    }
    // CUA sends bound-window copy events without changing the global frontmost app.
    // The caller verifies the source window and selection before requesting capture.
    if allowed.contains(command), let app = NSRunningApplication.runningApplications(withBundleIdentifier: command).first {
     verifiedSource.value = ClipboardSource(name: app.localizedName ?? command, bundleIdentifier: command)
     let before = history.entries.count
     monitor.poll()
     let entry = history.entries.first
     print("CAPTURE \(command) count=\(history.entries.count) added=\(history.entries.count > before) kind=\(entry?.kind.rawValue ?? "nil") status=\(monitor.statusMessage ?? "nil")")
    } else { print("REFUSED: unexpected foreground source") }
    fflush(stdout)
   }
   try await Task.sleep(for: .milliseconds(100))
  }
  monitor.stop()
 }
}
