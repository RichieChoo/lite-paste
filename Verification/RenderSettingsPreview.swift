import AppKit
import SwiftUI
import R1Core

/// Offscreen fixtures only: no windows, clipboard access, login registration,
/// permission requests or System Settings interactions.
@main struct RenderSettingsPreview {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        NSImage(named: NSImage.applicationIconName)?.setName(nil)
        NSImage(contentsOfFile: "r1/.build/r1-xcode/Build/Products/Debug/Lite Paste.app/Contents/Resources/AppIcon.icns")?
            .setName(NSImage.applicationIconName)
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if CommandLine.arguments.contains("--animation") {
            try await renderAnimation(to: directory)
            return
        }
        let permission = PastePermissionStatus(check: { false })
        let login = LaunchAtLoginController(service: DemoLoginItemService())
        let history = HistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        if history.entries.isEmpty { history.capture("设置预览示例") }
        let retention = HistoryRetentionController(history: history)
        for (name, scheme, appearance) in [("light", ColorScheme.light, NSAppearance.Name.aqua),
                                           ("dark", ColorScheme.dark, NSAppearance.Name.darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            let root = AppSettingsView(permission: permission, login: login, retention: retention, history: history,
                isolatedDemo: true,
                openPermissionPage: {}, revealApplication: {}, openLoginItems: {}, onClose: {})
                .environment(\.colorScheme, scheme).environment(\.appearsActive, true)
                .background(Color(nsColor: .windowBackgroundColor))
            try render(root, size: NSSize(width: 480, height: 640), to: directory.appendingPathComponent("settings-\(name).png"))
            for (suffix, period, height) in [("preset", Optional(HistoryExportPeriod.all), 86.0),
                                              ("custom", nil, 150.0)] {
                let selection = HistoryExportSelection()
                selection.period = period
                let export = HistoryExportOptionsView(selection: selection, entries: history.entries)
                    .environment(\.colorScheme, scheme).environment(\.appearsActive, true)
                    .frame(width: 380, height: height)
                    .background(Color(nsColor: .windowBackgroundColor))
                try render(export, size: NSSize(width: 380, height: height),
                    to: directory.appendingPathComponent("export-\(suffix)-\(name).png"))
            }
            let granted = PastePermissionStatus(check: { true })
            await login.setEnabled(true)
            let enabled = AppSettingsView(permission: granted, login: login, retention: retention, history: history,
                isolatedDemo: false,
                openPermissionPage: {}, revealApplication: {}, openLoginItems: {}, onClose: {})
                .environment(\.colorScheme, scheme).environment(\.appearsActive, true)
                .background(Color(nsColor: .windowBackgroundColor))
            try render(enabled, size: NSSize(width: 480, height: 640), to: directory.appendingPathComponent("settings-enabled-\(name).png"))
            await login.setEnabled(false)
            let shortcuts = ShortcutsView(onClose: {})
                .environment(\.colorScheme, scheme).environment(\.appearsActive, true)
                .background(Color(nsColor: .windowBackgroundColor))
            try render(shortcuts, size: NSSize(width: 880, height: 520), to: directory.appendingPathComponent("shortcuts-\(name).png"))
            let guide = PermissionWalkthrough(reduceMotion: true).padding(20)
                .environment(\.colorScheme, scheme)
                .environment(\.appearsActive, true)
            try render(guide, size: NSSize(width: 460, height: 190), to: directory.appendingPathComponent("guide-\(name).png"))
        }
        print("Rendered light/dark settings and reduced-motion permission guides; no system changes.")
    }
    @MainActor private static func renderAnimation(to directory: URL) async throws {
        NSApp.appearance = NSAppearance(named: .aqua)
        let root = PermissionWalkthrough(reduceMotion: false).padding(20)
            .environment(\.colorScheme, .light).environment(\.appearsActive, true)
            .background(Color(nsColor: .windowBackgroundColor))
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 190),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view // Never ordered on screen or activated.
        view.layoutSubtreeIfNeeded()
        let start = ContinuousClock.now
        for (name, seconds) in [("start", 0.1), ("hover", 1.65), ("press", 1.88),
                                ("enabled", 2.12), ("hold", 2.8), ("reset", 4.3), ("repeat-hover", 5.65)] {
            try await ContinuousClock().sleep(until: start.advanced(by: .seconds(seconds)))
            view.layoutSubtreeIfNeeded()
            try capture(view, to: directory.appendingPathComponent("animation-\(name).png"))
        }
        print("Captured timed animation frames: hover and mouse press precede switch activation.")
        window.contentView = nil
    }
    @MainActor private static func render<V: View>(_ root: V, size: NSSize, to url: URL) throws {
        let view = NSHostingView(rootView: root)
        view.frame = NSRect(origin: .zero, size: size)
        view.layoutSubtreeIfNeeded()
        try capture(view, to: url)
    }
    @MainActor private static func capture(_ view: NSView, to url: URL) throws {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw NSError(domain: "SettingsPreview", code: 1)
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "SettingsPreview", code: 2)
        }
        try data.write(to: url)
    }
}
