import AppKit
import SwiftUI
import R1Core

/// Independent sandbox fixture with synthetic data; never starts the clipboard monitor,
/// global shortcuts, title fetching, login items or permission requests.
@main struct HistoryTransferFixture {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("r1-backup-fixture")
        let history = HistoryStore(fileURL: folder.appendingPathComponent("history.json"))
        if history.entries.isEmpty {
            history.capture("顺序测试 · 较早的文字")
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            memset(bitmap.bitmapData!, 255, bitmap.bytesPerRow * bitmap.pixelsHigh)
            let bytes = bitmap.representation(using: .png, properties: [:])!
            history.captureMedia(.image(data: bytes, type: "public.png", name: "完整原图.png"))
            history.capture("顺序测试 · 最新的文字")
        }
        let root = AppSettingsView(permission: PastePermissionStatus(check: { false }),
            login: LaunchAtLoginController(service: DemoLoginItemService()),
            retention: HistoryRetentionController(history: history), history: history,
            isolatedDemo: true, openPermissionPage: {}, revealApplication: {}, openLoginItems: {}, onClose: {})
        let window = NSWindow(contentRect: NSRect(x: 80, y: 120, width: 480, height: 640),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "r1 · 隔离备份验证"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: root)
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        app.run()
    }
}
