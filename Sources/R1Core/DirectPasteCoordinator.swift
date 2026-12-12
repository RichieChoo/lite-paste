import Foundation

@MainActor
public protocol DirectPasteAccess: AnyObject {
    var isAuthorized: Bool { get }
    var ownPID: Int32 { get }
    var frontmostPID: Int32? { get }
    func isRunning(_ pid: Int32) -> Bool
    func isDestinationFocused(_ pid: Int32) -> Bool
    func activate(_ pid: Int32) -> Bool
    func sendPaste(_ pid: Int32) -> Bool
}

public enum DirectPasteResult: Equatable, Sendable {
    case submitted, permissionRequired, noDestination, copyFailed, copyReplaced, focusChanged, activationFailed, cancelled, eventFailed

    /// Only shown on the next manual opening. Never include card contents or a target name.
    public var recoveryMessage: String? {
        switch self {
        case .copyFailed: "上次复制失败，未粘贴。请检查原内容后重试。"
        case .copyReplaced: "剪贴板内容已变化，上次未粘贴。请重新选择卡片。"
        case .noDestination, .activationFailed: "上次已复制，未粘贴。请先点进目标输入框，再重新取用。"
        case .focusChanged: "上次已复制，窗口切换后未粘贴。请在目标窗口重新取用。"
        case .eventFailed: "上次已复制，未粘贴。请检查目标输入框后重新取用。"
        case .submitted, .cancelled, .permissionRequired: nil
        }
    }
}

@MainActor
public final class DirectPasteCoordinator {
    private let access: any DirectPasteAccess
    private let pause: @MainActor () async -> Void
    public init(access: any DirectPasteAccess, pause: @escaping @MainActor () async -> Void = { try? await Task.sleep(for: .milliseconds(25)) }) {
        self.access = access; self.pause = pause
    }
    public func perform(targetPID: Int32?, copy: () -> Bool, isCopyCurrent: () -> Bool = { true },
                        dismiss: () async -> Void) async -> DirectPasteResult {
        guard !Task.isCancelled else { return .cancelled }
        // Taking a card always finishes the panel interaction. Authorization and
        // destination checks gate event injection, not copying or dismissal.
        let copied = copy()
        await dismiss()
        guard !Task.isCancelled else { return .cancelled }
        guard copied else { return .copyFailed }
        guard let pid = targetPID, pid != access.ownPID, access.isRunning(pid) else { return .noDestination }
        guard access.isAuthorized else { return .permissionRequired }
        guard access.isRunning(pid) else { return .noDestination }
        // Dismissal can yield to another app. Don't steal focus back to paste.
        guard let frontmost = access.frontmostPID,
              frontmost == pid || frontmost == access.ownPID else { return .focusChanged }
        if frontmost != pid {
            guard isCopyCurrent() else { return .copyReplaced }
            guard access.activate(pid) else { return .activationFailed }
        }
        for _ in 0..<32 {
            guard !Task.isCancelled else { return .cancelled }
            guard access.isRunning(pid) else { return .noDestination }
            guard access.isAuthorized else { return .permissionRequired }
            let current = access.frontmostPID
            if current == pid {
                guard access.isDestinationFocused(pid) else { return .focusChanged }
                guard isCopyCurrent() else { return .copyReplaced }
                return access.sendPaste(pid) ? .submitted : .eventFailed
            }
            if let current, current != access.ownPID { return .focusChanged }
            await pause()
        }
        return .activationFailed
    }
}
