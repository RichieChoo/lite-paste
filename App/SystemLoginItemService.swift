import Foundation
import ServiceManagement
import R1Core

@MainActor final class SystemLoginItemService: LaunchAtLoginManaging {
    private let service = SMAppService.mainApp
    var state: LaunchAtLoginState {
        let directories = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
        guard LaunchAtLoginLocation.isInstalled(application: Bundle.main.bundleURL, directories: directories) else {
            return .requiresInstallation
        }
        return switch service.status {
        case .notRegistered: .disabled
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound: .notFound
        @unknown default: .unavailable
        }
    }
    func register() throws { try service.register() }
    func unregister() async throws { try await service.unregister() }
}

/// Isolated demo has no ServiceManagement side effects, including on toggle.
@MainActor final class DemoLoginItemService: LaunchAtLoginManaging {
    var state: LaunchAtLoginState = .disabled
    func register() throws { state = .enabled }
    func unregister() async throws { state = .disabled }
}
