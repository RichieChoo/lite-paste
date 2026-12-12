import AppKit
import SwiftUI
import R1Core
import ServiceManagement

@MainActor
final class AuxiliaryWindowController: NSObject, NSWindowDelegate {
    private var shortcutsWindow: NSWindow?
    private var privacyWindow: NSWindow?
    private var clearWindow: NSWindow?
    private var renameWindow: NSWindow?
    private var renameCompletion: (@MainActor () -> Void)?
    private var excerptWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var settingsTimer: Timer?
    private var settingsCompletion: (@MainActor () -> Void)?
    var settingsVisible: Bool { settingsWindow?.isVisible == true }

    func showSettings(permission: PastePermissionStatus, login: LaunchAtLoginController,
                      retention: HistoryRetentionController, history: HistoryStore, isolatedDemo: Bool,
                      openPermissionPage: @escaping () -> Void, openLoginItems: @escaping () -> Void,
                      onClose: @escaping @MainActor () -> Void) {
        let window = settingsWindow ?? makeWindow("\(AppBrand.displayName) 设置与权限", id: "r1.settings", size: NSSize(width: 480, height: 350))
        settingsWindow = window; settingsCompletion = onClose; window.delegate = self
        resizeSettings(window)
        permission.refresh(); login.refresh()
        window.contentView = NSHostingView(rootView: AppSettingsView(permission: permission, login: login, retention: retention, history: history,
            isolatedDemo: isolatedDemo,
            openPermissionPage: openPermissionPage,
            revealApplication: { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) },
            openLoginItems: openLoginItems, onClose: { [weak window] in window?.close() }))
        settingsTimer?.invalidate()
        settingsTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self, weak window, weak permission, weak login] _ in
            Task { @MainActor [weak self, weak window, weak permission, weak login] in
                guard window?.isVisible == true else {
                    self?.settingsTimer?.invalidate(); self?.settingsTimer = nil
                    window?.contentView = nil
                    return
                }
                permission?.refresh(); login?.refresh()
            }
        }
        present(window)
    }

    private func resizeSettings(_ window: NSWindow) {
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        let titleHeight = window.frame.height - window.contentRect(forFrameRect: window.frame).height
        let height = min(640.0 + titleHeight, visible.height)
        var frame = window.frame
        frame.origin.y = max(visible.minY, frame.maxY - height)
        frame.size.height = height
        window.setFrame(frame, display: true, animate: false)
    }

    func showRenameCard(_ entry: ClipboardEntry, history: HistoryStore, onClose: @escaping @MainActor () -> Void) {
        guard let current = history.entries.first(where: { $0.id == entry.id }) else { onClose(); return }
        let window = renameWindow ?? makeWindow("重命名卡片", id: "r1.rename", size: NSSize(width: 460, height: 230))
        renameWindow = window; renameCompletion = onClose; window.delegate = self
        window.contentView = NSHostingView(rootView: RenameCardView(history: history, entry: current,
            onClose: { [weak window] in window?.close() }))
        present(window)
    }

    func showPermissionRestartPrompt(restart: @escaping @MainActor () -> Void) {
        guard let window = settingsWindow, window.isVisible else { return }
        let alert = NSAlert()
        alert.messageText = "退出并重新打开以启用自动粘贴"
        alert.informativeText = "如果你已在系统设置中允许自动粘贴，请重新打开「\(AppBrand.displayName)」以应用权限。"
        alert.addButton(withTitle: "退出并重新打开")
        let later = alert.addButton(withTitle: "稍后")
        later.keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn {
                Task { @MainActor in restart() }
            }
        }
    }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === excerptWindow {
            window.contentView = nil
            excerptWindow = nil
            return
        }
        if window === settingsWindow {
            settingsTimer?.invalidate(); settingsTimer = nil
            window.contentView = nil
            let completion = settingsCompletion; settingsCompletion = nil
            Task { @MainActor in completion?() }
            return
        }
        guard window === renameWindow else { return }
        let completion = renameCompletion; renameCompletion = nil
        Task { @MainActor in completion?() }
    }

    func showExcerptDraft(_ excerpts: [ClipboardExcerpt], copy: @escaping (String) -> Bool) {
        if let excerptWindow, excerptWindow.isVisible {
            present(excerptWindow)
            return
        }
        let window = makeWindow(String(localized: "Compose Excerpt"), id: "r1.excerpt", size: NSSize(width: 690, height: 460))
        excerptWindow = window
        window.delegate = self
        window.contentView = NSHostingView(rootView: ExcerptDraftView(excerpts: excerpts, copy: copy))
        present(window)
    }

    func showShortcuts() {
        let window = shortcutsWindow ?? makeWindow("快捷键说明", id: "r1.shortcuts", size: NSSize(width: 880, height: 520))
        shortcutsWindow = window
        window.contentView = NSHostingView(rootView: ShortcutsView(onClose: { [weak window] in window?.close() }))
        present(window)
    }

    func showPrivacy(fileURL: URL) {
        let window = privacyWindow ?? makeWindow("隐私与存储说明", id: "r1.privacy", size: NSSize(width: 600, height: 560))
        privacyWindow = window
        window.contentView = NSHostingView(rootView: PrivacyView(fileURL: fileURL, onClose: { [weak window] in window?.close() }))
        present(window)
    }

    func showClearHistory(_ history: HistoryStore) {
        let window = clearWindow ?? makeWindow("清空历史", id: "r1.clearHistory", size: NSSize(width: 460, height: 230))
        clearWindow = window
        window.contentView = NSHostingView(rootView: ClearHistoryView(history: history, onClose: { [weak window] in window?.close() }))
        present(window)
    }

    private func makeWindow(_ title: String, id: String, size: NSSize) -> NSWindow {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let rect = NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2, width: size.width, height: size.height)
        let window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = title
        window.identifier = NSUserInterfaceItemIdentifier(id)
        window.isReleasedWhenClosed = false
        window.minSize = size
        return window
    }

    private func present(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

private struct ClearHistoryView: View {
    @ObservedObject var history: HistoryStore
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("清空所有卡片？").font(.headline)
            Text("这会删除本机所有历史与收藏，无法撤销。系统剪贴板中的内容不会改变。")
            if let error = history.errorMessage { Text(error).foregroundStyle(.red).font(.caption) }
            HStack {
                Spacer()
                Button("取消", action: onClose).keyboardShortcut(.cancelAction)
                Button("清空全部记录", role: .destructive) {
                    history.clear()
                    if history.entries.isEmpty { onClose() }
                }
            }
        }.padding(24)
    }
}
