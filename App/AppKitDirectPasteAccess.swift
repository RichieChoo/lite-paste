import AppKit
import CoreGraphics
import R1Core

/// This adapter sends only an explicit paste command to a captured destination.
/// It does not install event taps, inspect text values or open System Settings.
@MainActor
final class AppKitDirectPasteAccess: DirectPasteAccess {
    private var lastExternal: NSRunningApplication?
    private var destination: NSRunningApplication?
    private var observer: NSObjectProtocol?

    init() {
        remember(NSWorkspace.shared.frontmostApplication)
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main) { [weak self] notification in
            guard let pid = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier else { return }
            MainActor.assumeIsolated {
                self?.remember(NSRunningApplication(processIdentifier: pid))
            }
        }
    }

    var ownPID: Int32 { ProcessInfo.processInfo.processIdentifier }
    var frontmostPID: Int32? { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    var authorizationSnapshot: PasteAuthorizationSnapshot {
        // PostEvent is sandbox-compatible and shares the system Accessibility
        // settings page. AX trust is a different privilege; never query AX here.
        PasteAuthorizationSnapshot(accessibilityTrusted: false, eventPostingAllowed: CGPreflightPostEventAccess())
    }
    var isAuthorized: Bool { authorizationSnapshot.canPaste }
    func requestPostingAuthorization() {
        if !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }
    }

    func captureDestination() -> Int32? {
        // Only our own windows can legitimately obscure the last external editor.
        guard let current = NSWorkspace.shared.frontmostApplication,
              !current.isTerminated, !isForbidden(current),
              current.processIdentifier == ownPID || current.activationPolicy == .regular else {
            destination = nil
            return nil
        }
        remember(current)
        destination = lastExternal
        guard let destination, !destination.isTerminated else { return nil }
        return destination.processIdentifier
    }

    func isRunning(_ pid: Int32) -> Bool {
        destination?.processIdentifier == pid && destination?.isTerminated == false && !isForbidden(destination)
    }
    func isDestinationFocused(_ pid: Int32) -> Bool {
        // Application activation restores its current editor/caret. AX element
        // identities can change during activation (especially web editors).
        return isRunning(pid) && frontmostPID == pid
    }
    func activate(_ pid: Int32) -> Bool {
        guard isRunning(pid) else { return false }
        let current = frontmostPID
        if current == pid { return true }
        guard current == ownPID else { return false }
        return destination?.activate(options: []) == true
    }
    func sendPaste(_ pid: Int32) -> Bool {
        guard isAuthorized, isRunning(pid), isDestinationFocused(pid),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false) else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        #if R1_APP_STORE
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
        #else
        down.postToPid(pid)
        up.postToPid(pid)
        #endif
        return true // Submitted; the receiving app decides whether its input supports Paste.
    }

    private func remember(_ app: NSRunningApplication?) {
        guard let app, app.processIdentifier != ownPID, !app.isTerminated, !isForbidden(app),
              app.activationPolicy == .regular else { return }
        lastExternal = app
    }
    private func isForbidden(_ app: NSRunningApplication?) -> Bool {
        ["com.apple.systempreferences", "com.apple.systemsettings"].contains(app?.bundleIdentifier ?? "")
    }
}
