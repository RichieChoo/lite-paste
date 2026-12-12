import AppKit
import SwiftUI
import QuartzCore
import Carbon
import ServiceManagement
import R1Core

private final class QuickAccessPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class QuickPanelController {
    private var panel: NSPanel?
    private var hostingView: NSHostingView<AnyView>?
    private let history: HistoryStore
    private let monitor: ClipboardMonitor
    private let isolatedDemo: Bool
    private let titleEnricher: LinkTitleEnricher?
    private let retention: HistoryRetentionController
    private let auxiliaryWindows = AuxiliaryWindowController()
    private let pasteAccess = AppKitDirectPasteAccess()
    private lazy var permissionStatus = PastePermissionStatus(check: { [weak self] in
        guard let self else { return nil }
        guard !self.isolatedDemo else { return false }
        return self.pasteAccess.authorizationSnapshot.isPermissionEnabled
    })
    private lazy var loginStatus: LaunchAtLoginController = {
        if isolatedDemo { return LaunchAtLoginController(service: DemoLoginItemService()) }
        return LaunchAtLoginController(service: SystemLoginItemService())
    }()
    private lazy var pasteCoordinator = DirectPasteCoordinator(access: pasteAccess)
    private var destinationPID: Int32?
    private var activationObservers: [NSObjectProtocol] = []
    private var outsideClickMonitor: Any?
    private var pasteTask: Task<Void, Never>?
    private var lastPasteFailure: String?
    private var presentationRevision = 0
    private var presentationFrame = NSRect.zero
    var shortcutMessage: String?

    init(history: HistoryStore, monitor: ClipboardMonitor, isolatedDemo: Bool, titleEnricher: LinkTitleEnricher? = nil) {
        PanelTextInputWarmup.prepare()
        self.history = history; self.monitor = monitor; self.isolatedDemo = isolatedDemo
        self.titleEnricher = titleEnricher
        retention = HistoryRetentionController(history: history)
        let center = NotificationCenter.default
        activationObservers = [
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.permissionStatus.leaveForSettings() }
            },
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.returnedToApp() }
            }
        ]
    }
    func maintainHistory() {
        // A large history rewrite must never interrupt an open panel or a
        // settings confirmation. The next timer/launch retries when hidden.
        guard panel?.isVisible != true, !auxiliaryWindows.settingsVisible else { return }
        retention.maintain()
    }
    func showOnLaunch(reopenedForPermissions: Bool = false) {
        guard !isolatedDemo else { show(); return }
        let authorization = pasteAccess.authorizationSnapshot
        FileHandle.standardError.write(Data("[r1 authorization] post=\(authorization.eventPostingAllowed)\n".utf8))
        if reopenedForPermissions {
            showSettings()
        } else {
            permissionStatus.handleLaunch { showSettings() }
            if permissionStatus.isAuthorized { show() }
        }
    }
    func showShortcuts() {
        pasteTask?.cancel()
        hide { [weak self] in self?.auxiliaryWindows.showShortcuts() }
    }
    func toggle() {
        if panel?.isVisible == true { pasteTask?.cancel(); hide() } else { show() }
    }
    func showPrivacy() {
        pasteTask?.cancel()
        hide { [weak self] in
            guard let self else { return }
            self.auxiliaryWindows.showPrivacy(fileURL: self.history.fileURL)
        }
    }
    func showSettings() {
        pasteTask?.cancel()
        if !isolatedDemo, panel?.isVisible != true { destinationPID = pasteAccess.captureDestination() }
        hide { [weak self] in
            guard let self else { return }
            self.auxiliaryWindows.showSettings(permission: self.permissionStatus, login: self.loginStatus,
                retention: self.retention, history: self.history, isolatedDemo: self.isolatedDemo,
                openPermissionPage: { [weak self] in self?.openAccessibilitySettings() },
                openLoginItems: { [weak self] in
                    guard self?.isolatedDemo == false else { return }
                    // Only a user click on the explicitly labelled login-items button invokes this.
                    SMAppService.openSystemSettingsLoginItems()
                }, onClose: { [weak self] in
                    guard let self else { return }
                    self.permissionStatus.cancelSettingsVisit()
                    self.show(preservingDestination: self.destinationPID != nil)
                })
        }
    }
    func openAccessibilitySettings() {
        guard !isolatedDemo else { return }
        pasteTask?.cancel()
        hide { [weak self] in
            guard let self else { return }
            self.pasteAccess.requestPostingAuthorization()
            // User explicitly requested this exact permission page; do not change switches.
            guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
            self.permissionStatus.beginSettingsVisit()
            if !NSWorkspace.shared.open(url) {
                self.permissionStatus.cancelSettingsVisit()
                print("[r1 authorization] Unable to open the Accessibility permission page.")
            }
        }
    }

    private func returnedToApp() {
        guard !isolatedDemo, auxiliaryWindows.settingsVisible else { return }
        if permissionStatus.returnFromSettings() {
            auxiliaryWindows.showPermissionRestartPrompt {
                AppInstanceCoordinator.relaunchCurrentApp()
            }
        }
    }

    func show(preservingDestination: Bool = false, selecting id: UUID? = nil) {
        pasteTask?.cancel()
        if !isolatedDemo {
            permissionStatus.refresh()
            // Capture has no start/pause setting. Reopening retries after the
            // user has allowed clipboard access; it never changes system grants.
            if !monitor.isMonitoring { monitor.start() }
        }
        if !preservingDestination { destinationPID = isolatedDemo ? nil : pasteAccess.captureDestination() }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let layout = QuickPanelLayout(screenWidth: screen.frame.width, screenHeight: screen.frame.height)
        presentationFrame = NSRect(x: screen.frame.minX, y: screen.visibleFrame.minY, width: screen.frame.width, height: layout.panelHeight)
        presentationRevision += 1
        if panel == nil {
            let window = QuickAccessPanel(contentRect: presentationFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.title = AppBrand.displayName
            window.identifier = NSUserInterfaceItemIdentifier("r1.quickPanel")
            window.isReleasedWhenClosed = false
            window.isFloatingPanel = true
            window.hidesOnDeactivate = false
            window.becomesKeyOnlyIfNeeded = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.animationBehavior = .none
            window.level = .floating
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            panel = window
        }
        let wasVisible = panel?.isVisible == true
        monitor.setPanelVisible(true)
        // Do not consume a one-shot recovery message behind a higher-priority error.
        let canShowRecovery = history.errorMessage == nil && monitor.captureIssue == nil
        let previousFailure = canShowRecovery ? lastPasteFailure : nil
        if canShowRecovery { lastPasteFailure = nil }
        let content = AnyView(QuickPasteView(history: history, monitor: monitor,
            isolatedDemo: isolatedDemo, shortcutMessage: previousFailure ?? shortcutMessage, layout: layout, compactTypeTabs: screen.frame.width < 1100,
            initialSelectionID: id,
            requestRename: { [weak self] entry in
                self?.pasteTask?.cancel()
                self?.hide { [weak self] in
                    guard let self else { return }
                    self.auxiliaryWindows.showRenameCard(entry, history: self.history,
                        onClose: { [weak self] in self?.show(preservingDestination: true, selecting: entry.id) })
                }
            },
            requestTitleRefresh: { [weak self] entry in self?.refreshTitle(entry) },
            requestClear: { [weak self] in
                self?.pasteTask?.cancel()
                self?.hide { [weak self] in
                    guard let self else { return }
                    self.auxiliaryWindows.showClearHistory(self.history)
                }
            },
            pasteEntry: { [weak self] entry, style in self?.paste(entry, style: style) },
            dismiss: { [weak self] in
                self?.pasteTask?.cancel()
                self?.hide()
            }, requestFileAccess: AppDistribution.isStore ? { [weak self] entry in self?.authorizeFileEntry(entry) } : nil,
            presentationID: presentationRevision,
            requestShortcuts: { [weak self] in self?.showShortcuts() },
            requestExcerptDraft: { [weak self] excerpts in self?.showExcerptDraft(excerpts) })
            .environment(\.appearsActive, true))
        // Keep AppKit/SwiftUI layout, glass and responder infrastructure alive
        // between invocations. A new presentation resets only transient state.
        if let hostingView {
            hostingView.rootView = content
        } else {
            let view = NSHostingView(rootView: content)
            hostingView = view
            panel?.contentView = view
        }
        guard let panel else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let start = presentationFrame.offsetBy(dx: 0, dy: -presentationFrame.height)
        panel.setFrame(wasVisible || reduceMotion ? presentationFrame : start, display: true)
        panel.alphaValue = !wasVisible && !reduceMotion ? 0 : 1
        panel.makeKeyAndOrderFront(nil)
        startOutsideClickMonitor()
        FileHandle.standardError.write(Data("[r1 panel] shown\n".utf8))
        if !wasVisible && !reduceMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.48
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(presentationFrame, display: true)
            }
        }
    }

    private func startOutsideClickMonitor() {
        guard outsideClickMonitor == nil else { return }
        // A nonactivating panel leaves the destination app active. Application
        // deactivation alone cannot detect clicks back into that same app.
        // Global mouse monitors exclude our cards, popovers and menus, and do
        // not consume or modify the click delivered to the destination.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.outsideClickMonitor != nil, self.panel?.isVisible == true else { return }
                self.pasteTask?.cancel()
                FileHandle.standardError.write(Data("[r1 panel] outside-click\n".utf8))
                self.hide()
            }
        }
    }

    private func stopOutsideClickMonitor() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    private func hide(animated: Bool = true, completion: @escaping @MainActor () -> Void = {}) {
        // Remove before the closing animation: later clicks must not cancel
        // an already accepted card's paste or invalidate its hide completion.
        stopOutsideClickMonitor()
        presentationRevision += 1
        let revision = presentationRevision
        guard let panel, panel.isVisible else {
            monitor.setPanelVisible(false)
            completion(); return
        }
        if !animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.orderOut(nil)
            monitor.setPanelVisible(false)
            FileHandle.standardError.write(Data("[r1 panel] hidden\n".utf8))
            completion(); return
        }
        let end = presentationFrame.offsetBy(dx: 0, dy: -presentationFrame.height)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.24
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // Keep the glass's compositing and tint unchanged while sliding
            // out. Fading alpha makes the background visibly change color.
            panel.animator().setFrame(end, display: true)
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.presentationRevision == revision else { return }
                self.panel?.orderOut(nil)
                self.monitor.setPanelVisible(false)
                FileHandle.standardError.write(Data("[r1 panel] hidden\n".utf8))
                completion()
            }
        }
    }
    private func showExcerptDraft(_ excerpts: [ClipboardExcerpt]) {
        pasteTask?.cancel()
        hide(animated: false)
        auxiliaryWindows.showExcerptDraft(excerpts, copy: { [weak self] in self?.monitor.copyExcerptDraft($0) == true })
    }

    private func refreshTitle(_ entry: ClipboardEntry) {
        if AppDistribution.isStore, URL(string: entry.text)?.scheme?.lowercased() != "https" {
            let alert = NSAlert(); alert.messageText = "仅支持 HTTPS 网页标题"
            alert.informativeText = "此链接仍可复制或重命名。"; alert.runModal(); return
        }
        titleEnricher?.refresh(entry.id)
    }
    private func authorizeFileEntry(_ entry: ClipboardEntry) {
        guard !isolatedDemo else { return }
        hide { [weak self] in
            guard let self else { return }
            StoreFileAccess.authorizeFiles(entry, history: self.history)
            self.show(preservingDestination: true, selecting: entry.id)
        }
    }
    private func paste(_ entry: ClipboardEntry, style: ClipboardPasteStyle) {
        if isolatedDemo {
            if monitor.copy(entry, preserveFormatting: style == .formatted) { hide() }
            return // Demo never posts keyboard events into another app.
        }
        pasteTask?.cancel()
        let target = destinationPID
        pasteTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let started = CACurrentMediaTime()
            var copiedAt = started
            var hiddenAt = started
            var fileFailure: String?
            var copyRevision: Int?
            let result = await self.pasteCoordinator.perform(targetPID: target,
                copy: {
                    let copied = self.monitor.copy(entry, preserveFormatting: style == .formatted)
                    copyRevision = self.monitor.cardCopyChangeCount
                    if !copied, entry.kind == .file { fileFailure = self.monitor.statusMessage }
                    copiedAt = CACurrentMediaTime()
                    return copied
                },
                isCopyCurrent: { self.monitor.isCardCopyCurrent(copyRevision) },
                dismiss: {
                    // A nonactivating panel must relinquish its key window before
                    // posting Paste. Closing animation and history I/O must not gate it.
                    self.hide(animated: false)
                    hiddenAt = CACurrentMediaTime()
                })
            guard !Task.isCancelled else { return }
            self.lastPasteFailure = fileFailure.map { "上次未粘贴。\($0)" } ?? result.recoveryMessage
            // Missing permission must lead to authorization guidance rather than
            // silently presenting a manual-paste workflow as successful pasting.
            if result == .permissionRequired { self.showSettings() }
            if result != .cancelled {
                let authorization = self.pasteAccess.authorizationSnapshot
                let timings = String(format: "copy=%.1fms close=%.1fms total=%.1fms", (copiedAt - started) * 1000,
                    (hiddenAt - copiedAt) * 1000, (CACurrentMediaTime() - started) * 1000)
                FileHandle.standardError.write(Data("[r1 direct-paste] \(result) post=\(authorization.eventPostingAllowed) target=\(target ?? -1) \(timings)\n".utf8))
            }
        }
    }
}

/// Registers one OS hotkey; it does not inspect arbitrary key presses or request Accessibility access.
@MainActor
final class GlobalQuickShortcut {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    let onInvoke: @MainActor () -> Void
    private(set) var message: String?

    init(onInvoke: @escaping @MainActor () -> Void) {
        self.onInvoke = onInvoke
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<GlobalQuickShortcut>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in owner.onInvoke() }
            return noErr
        }
        let installed = InstallEventHandler(GetApplicationEventTarget(), callback, 1, &event,
                                            Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard installed == noErr else {
            message = "快捷键暂不可用，请从菜单栏打开快速取用。"
            return
        }
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(cmdKey | shiftKey),
                                         EventHotKeyID(signature: 0x53573535, id: 1),
                                         GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr { message = "⌘⇧V 已被占用或不可用，请从菜单栏打开快速取用。" }
        // The singleton is retained by AppModel for the full application lifetime.
        // macOS releases both registrations on process exit; no settings are persisted.
    }
}
