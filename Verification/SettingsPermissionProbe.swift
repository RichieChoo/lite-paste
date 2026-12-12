import AppKit
import SwiftUI
import R1Core

@MainActor enum SettingsPermissionProbeActions {
    static var toggle: (() -> Void)?
    static var expanded: (() -> Bool)?
    static var title: (() -> String)?
}

/// Offscreen, injected authorization only. Does not read/request system access,
/// register login items, inspect another app, or write the system clipboard.
@main struct SettingsPermissionProbe {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        final class CheckValue { var result: Bool? = true }
        let check = CheckValue()
        let permission = PastePermissionStatus(check: { check.result })
        let history = HistoryStore(fileURL: output.appendingPathComponent("synthetic-history.json"))
        let retention = HistoryRetentionController(history: history)
        let login = LaunchAtLoginController(service: DemoLoginItemService())
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
            styleMask: .borderless, backing: .buffered, defer: false)
        func root(_ scheme: ColorScheme = .light) -> some View {
            AppSettingsView(permission: permission, login: login, retention: retention, history: history,
                isolatedDemo: true, openPermissionPage: { fatalError("No permission interaction") },
                revealApplication: { fatalError("No Finder interaction") },
                openLoginItems: { fatalError("No login registration") }, onClose: {})
                .environment(\.colorScheme, scheme).environment(\.appearsActive, true)
                .background(Color(nsColor: .windowBackgroundColor))
        }
        let view = NSHostingView(rootView: root())
        window.contentView = view
        defer { window.contentView = nil }
        func settle() async throws {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            view.layoutSubtreeIfNeeded()
        }
        func assertNoScrollbars(_ node: NSView) {
            if let scroll = node as? NSScrollView {
                precondition(!scroll.hasVerticalScroller || scroll.verticalScroller?.isHidden != false,
                             "Settings must never display a vertical scrollbar")
                precondition(!scroll.hasHorizontalScroller || scroll.horizontalScroller?.isHidden != false,
                             "Settings must never display a horizontal scrollbar")
            }
            for child in node.subviews { assertNoScrollbars(child) }
        }
        func capture(_ name: String) throws {
            assertNoScrollbars(view)
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!
                .write(to: output.appendingPathComponent(name + ".png"))
        }
        try await settle()
        precondition(SettingsPermissionProbeActions.expanded?() == false)
        precondition(SettingsPermissionProbeActions.title?() == "已开启")
        try capture("authorized-collapsed")
        SettingsPermissionProbeActions.toggle?()
        try await settle()
        precondition(SettingsPermissionProbeActions.expanded?() == true)
        permission.refresh()
        try await settle()
        precondition(SettingsPermissionProbeActions.expanded?() == true, "Unchanged polling preserves manual expansion")
        try capture("authorized-manual-expanded")
        check.result = false; permission.refresh()
        try await settle()
        precondition(SettingsPermissionProbeActions.expanded?() == true)
        precondition(SettingsPermissionProbeActions.title?() == "未开启")
        try capture("denied-expanded")
        SettingsPermissionProbeActions.toggle?()
        try await settle()
        precondition(SettingsPermissionProbeActions.expanded?() == false)
        check.result = nil; permission.refresh()
        try await settle()
        precondition(SettingsPermissionProbeActions.expanded?() == true)
        precondition(SettingsPermissionProbeActions.title?() == "未确认" && !permission.isAuthorized)
        try capture("unknown-expanded")
        check.result = true; permission.refresh()
        try await settle()
        precondition(SettingsPermissionProbeActions.expanded?() == false, "Granting collapses the guide")
        check.result = false; permission.refresh()
        try await settle()
        precondition(SettingsPermissionProbeActions.expanded?() == true, "Revocation expands the guide")
        window.contentView = nil
        let reopened = NSHostingView(rootView: root(.dark))
        window.contentView = reopened
        reopened.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        precondition(SettingsPermissionProbeActions.expanded?() == true, "Reopening uses current denied permission")
        assertNoScrollbars(reopened)
        check.result = true; permission.refresh()
        try await Task.sleep(for: .milliseconds(100))
        precondition(SettingsPermissionProbeActions.expanded?() == false)
        assertNoScrollbars(reopened)
        print("Settings: default/manual expansion, stable polling, grant, denial, revocation, unknown, reopen, light/dark, no scrollbars passed; no system permissions changed")
    }
}
