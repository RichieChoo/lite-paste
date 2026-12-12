import Combine

public enum PastePermissionAuthorization: Equatable, Sendable {
    case unknown, allowed, denied
    public init(_ value: Bool?) {
        self = value.map { $0 ? .allowed : .denied } ?? .unknown
    }
}

/// Reads this app's current permission; never requests access or opens settings.
@MainActor
public final class PastePermissionStatus: ObservableObject {
    @Published public private(set) var authorization: PastePermissionAuthorization
    public var isAuthorized: Bool { authorization == .allowed }
    private let check: @MainActor () -> Bool?
    private var hasHandledLaunch = false
    private enum SettingsVisit { case idle, opening, away }
    private var settingsVisit = SettingsVisit.idle

    public init(check: @escaping @MainActor () -> Bool?) {
        self.check = check
        authorization = PastePermissionAuthorization(check())
    }
    public func handleLaunch(showGuidance: () -> Void) {
        guard !hasHandledLaunch else { return }
        hasHandledLaunch = true
        refresh()
        if !isAuthorized { showGuidance() }
    }
    public func refresh() {
        let updated = PastePermissionAuthorization(check())
        if updated != authorization { authorization = updated }
    }

    public func beginSettingsVisit() {
        refresh()
        settingsVisit = isAuthorized ? .idle : .opening
    }

    public func leaveForSettings() {
        if settingsVisit == .opening { settingsVisit = .away }
    }

    public func cancelSettingsVisit() { settingsVisit = .idle }

    public func returnFromSettings() -> Bool {
        refresh()
        guard settingsVisit == .away else { return false }
        settingsVisit = .idle
        return !isAuthorized
    }
}

/// AX access and CG event posting are separate capabilities. This app pastes
/// through CGEvent and does not inspect another application's AX elements.
public struct PasteAuthorizationSnapshot: Equatable, Sendable {
    public let accessibilityTrusted: Bool
    public let eventPostingAllowed: Bool
    public var canPaste: Bool { eventPostingAllowed }
    /// The automatic-paste row reflects PostEvent, not AX UI-reading access.
    /// Both privileges share a settings page, but neither implies the other.
    public var isPermissionEnabled: Bool { canPaste }
    public init(accessibilityTrusted: Bool, eventPostingAllowed: Bool) {
        self.accessibilityTrusted = accessibilityTrusted
        self.eventPostingAllowed = eventPostingAllowed
    }
}

/// Manual expansion survives repeated checks, but a real permission change and
/// reopening settings restore the default for the new authorization state.
public struct PastePermissionGuideState: Equatable, Sendable {
    public private(set) var authorization: PastePermissionAuthorization
    public private(set) var isExpanded: Bool
    public init(authorization: PastePermissionAuthorization) {
        self.authorization = authorization
        isExpanded = authorization != .allowed
    }
    public mutating func toggle() { isExpanded.toggle() }
    public mutating func refresh(authorization: PastePermissionAuthorization) {
        guard self.authorization != authorization else { return }
        self = Self(authorization: authorization)
    }
}
