import Foundation
import Combine

public enum LaunchAtLoginState: Equatable, Sendable {
    case disabled, enabled, requiresApproval, notFound, requiresInstallation, unavailable
    public var isRequested: Bool { self == .enabled || self == .requiresApproval }
    public var canChange: Bool { self != .requiresInstallation && self != .unavailable }
}

/// ServiceManagement's notFound status describes a service, not the app's
/// installation location. Check the running bundle independently.
public enum LaunchAtLoginLocation {
    public static func isInstalled(application: URL, directories: [URL]) -> Bool {
        let components = application.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        return directories.contains { directory in
            let base = directory.resolvingSymlinksInPath().standardizedFileURL.pathComponents
            return components.count > base.count && components.starts(with: base)
        }
    }
}
@MainActor public protocol LaunchAtLoginManaging: AnyObject {
    var state: LaunchAtLoginState { get }
    func register() throws
    func unregister() async throws
}
@MainActor public final class LaunchAtLoginController: ObservableObject {
    @Published public private(set) var state: LaunchAtLoginState
    @Published public private(set) var isBusy = false
    @Published public private(set) var errorMessage: String?
    private let service: any LaunchAtLoginManaging
    public init(service: any LaunchAtLoginManaging) { self.service = service; state = service.state }
    public func refresh() { state = service.state }
    public func setEnabled(_ enabled: Bool) async {
        guard !isBusy else { return }
        refresh()
        guard state.canChange, enabled != state.isRequested else { return }
        isBusy = true; errorMessage = nil
        defer { refresh(); isBusy = false }
        do {
            if enabled { try service.register() }
            else { try await service.unregister() }
        } catch {
            errorMessage = "无法更改开机启动，请稍后重试。\n\(error.localizedDescription)"
        }
    }
}
