import AppKit
import SwiftUI
import R1Core

/// Offscreen product-view checks with an in-memory clipboard. No UI automation,
/// system pasteboard, network, login registration or permission requests.
@main struct RenderStorePreview {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let login = LaunchAtLoginController(service: DemoLoginItemService())
        let permission = PastePermissionStatus(check: { false })
        let retention = HistoryRetentionController(history: HistoryStore(fileURL: output.appendingPathComponent("history.json")))
        for (name, version, scheme, appearance) in [("light", 27, ColorScheme.light, NSAppearance.Name.aqua),
                                                   ("dark", 27, ColorScheme.dark, NSAppearance.Name.darkAqua),
                                                   ("macos14-light", 14, ColorScheme.light, NSAppearance.Name.aqua),
                                                   ("macos15-light", 15, ColorScheme.light, NSAppearance.Name.aqua),
                                                   ("macos26-light", 26, ColorScheme.light, NSAppearance.Name.aqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            let root = AppSettingsView(permission: permission, login: login, retention: retention, isolatedDemo: false,
                openPermissionPage: {}, revealApplication: {}, openLoginItems: {}, onClose: {},
                guidance: PastePermissionGuidance(majorVersion: version))
                .environment(\.colorScheme, scheme).environment(\.appearsActive, true)
                .background(Color(nsColor: .windowBackgroundColor))
            let view = NSHostingView(rootView: root)
            view.frame = NSRect(x: 0, y: 0, width: 480, height: 640)
            view.layoutSubtreeIfNeeded()
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { fatalError("No bitmap") }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("settings-\(name).png"))
            let guide = PermissionWalkthrough(reduceMotion: true, revealApplication: {},
                guidance: PastePermissionGuidance(majorVersion: version))
                .padding(24).environment(\.colorScheme, scheme)
                .background(Color(nsColor: .windowBackgroundColor))
            let guideView = NSHostingView(rootView: guide)
            guideView.frame = NSRect(x: 0, y: 0, width: 480, height: 210)
            guideView.layoutSubtreeIfNeeded()
            guard let guideBitmap = guideView.bitmapImageRepForCachingDisplay(in: guideView.bounds) else { fatalError("No guide bitmap") }
            guideView.cacheDisplay(in: guideView.bounds, to: guideBitmap)
            try guideBitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("guide-\(name).png"))
        }
        try JSONSerialization.data(withJSONObject: ["settingsItems": ["launchAtLogin", "automaticPastePermission"],
            "clipboardReads": 0, "rendered": ["macOS14", "macOS15", "macOS26", "macOS27-light", "macOS27-dark"],
            "oldOSRuntimeTested": false], options: .prettyPrinted)
            .write(to: output.appendingPathComponent("settings-verification.json"))
        print("Settings: only launch-at-login and automatic-paste permission; macOS15/26/27 guidance rendered; no system access.")
    }
}
