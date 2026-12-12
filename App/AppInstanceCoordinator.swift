import AppKit
import R1Core

/// Claims ownership before creating clipboard monitoring, hotkeys or a menu icon.
@MainActor
final class AppInstanceCoordinator {
    #if R1_APP_STORE
    static let bundleID = Bundle.main.bundleIdentifier ?? "com.sleepworks.r1.mac"
    #else
    static let bundleID = "com.sleepworks.r1"
    #endif
    static let reopenNotification = Notification.Name(bundleID + ".show-existing-instance")
    private static var retained: AppInstanceCoordinator?
    private static var relaunching = false
    private let lease: SingleInstanceLease
    private let leaseURL: URL
    let reopenedForPermissions: Bool

    private struct RelaunchRequest: Codable {
        let id: UUID
        let sourcePID: Int32
        let bundlePath: String
        let expires: Date
    }

    @MainActor
    private final class RelaunchAttempt {
        var launchFailed = false
    }

    private enum RelaunchError: Error { case replacementUnavailable }

    static func claimOrActivateExisting(leaseURL customLeaseURL: URL? = nil) -> AppInstanceCoordinator {
        if let retained { return retained }
        let leaseURL = customLeaseURL ?? HistoryStore.legacyFileURL.deletingLastPathComponent()
            .appendingPathComponent("instance.lock")
        let requestURL = relaunchURL(for: leaseURL)
        let pendingRequest = (try? Data(contentsOf: requestURL))
            .flatMap { try? JSONDecoder().decode(RelaunchRequest.self, from: $0) }
        let request = pendingRequest.flatMap { request in
            request.sourcePID != ProcessInfo.processInfo.processIdentifier && request.expires > Date()
                && request.bundlePath == Bundle.main.bundleURL.standardizedFileURL.path ? request : nil
        }
        let lease: SingleInstanceLease
        do {
            var candidate = try SingleInstanceLease(fileURL: leaseURL)
            if let request, !candidate.isOwner {
                // LaunchServices may wait for AppKit registration before calling back.
                // Acknowledge the handoff before waiting for the old process to exit.
                try Data().write(to: readinessURL(for: leaseURL, request: request), options: .atomic)
                let deadline = ProcessInfo.processInfo.systemUptime + 12
                while !candidate.isOwner && ProcessInfo.processInfo.systemUptime < deadline {
                    Thread.sleep(forTimeInterval: 0.05)
                    candidate = try SingleInstanceLease(fileURL: leaseURL)
                }
            }
            lease = candidate
        } catch {
            let alert = NSAlert()
            alert.messageText = "暂时无法启动 \(AppBrand.displayName)"
            alert.informativeText = "无法确认应用运行状态，请检查应用数据目录是否可写后重试。"
            alert.addButton(withTitle: "好")
            alert.runModal()
            exit(EXIT_FAILURE)
        }
        let peers = (NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            + NSRunningApplication.runningApplications(withBundleIdentifier: "com.sleepworks.r5"))
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }
        // Older installations do not participate in the lock; keep their existing session.
        let legacy = peers.first { peer in
            guard let url = peer.bundleURL, let bundle = Bundle(url: url),
                  let value = bundle.object(forInfoDictionaryKey: "R5SingleInstanceProtocol") else { return true }
            return String(describing: value) != "1"
        }
        if !lease.isOwner || legacy != nil {
            DistributedNotificationCenter.default().postNotificationName(reopenNotification,
                object: bundleID, userInfo: nil, deliverImmediately: true)
            DistributedNotificationCenter.default().postNotificationName(Notification.Name("com.sleepworks.r5.show-existing-instance"),
                object: "com.sleepworks.r5", userInfo: nil, deliverImmediately: true)
            (legacy ?? peers.first)?.activate(options: [])
            print("[r1 single-instance] Existing instance activated; duplicate exited before initialization.")
            exit(EXIT_SUCCESS)
        }
        if let request {
            try? FileManager.default.removeItem(at: requestURL)
            try? FileManager.default.removeItem(at: readinessURL(for: leaseURL, request: request))
        }
        let coordinator = AppInstanceCoordinator(lease: lease, leaseURL: leaseURL, reopenedForPermissions: request != nil)
        retained = coordinator
        return coordinator
    }

    static func relaunchCurrentApp() {
        guard let retained, !relaunching else { return }
        relaunching = true
        let appURL = Bundle.main.bundleURL.standardizedFileURL
        let requestURL = relaunchURL(for: retained.leaseURL)
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let request = RelaunchRequest(id: UUID(), sourcePID: currentPID, bundlePath: appURL.path,
                                      expires: Date().addingTimeInterval(20))
        let readyURL = readinessURL(for: retained.leaseURL, request: request)
        Task { @MainActor in
            defer { relaunching = false }
            do {
                // LaunchServices ignores launch arguments from sandboxed apps.
                // The replacement reads this handoff before it starts monitoring.
                try JSONEncoder().encode(request).write(to: requestURL, options: .atomic)
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.createsNewApplicationInstance = true
                configuration.allowsRunningApplicationSubstitution = false
                configuration.activates = false
                configuration.addsToRecentItems = false
                configuration.promptsUserIfNeeded = false
                let attempt = RelaunchAttempt()
                NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { replacement, error in
                    let failed = error != nil || replacement == nil || replacement?.processIdentifier == currentPID
                    if failed { Task { @MainActor in attempt.launchFailed = true } }
                }
                let deadline = ProcessInfo.processInfo.systemUptime + 10
                while !attempt.launchFailed && ProcessInfo.processInfo.systemUptime < deadline {
                    if FileManager.default.fileExists(atPath: readyURL.path) {
                        NSApp.terminate(nil)
                        return
                    }
                    try await Task.sleep(for: .milliseconds(50))
                }
                throw RelaunchError.replacementUnavailable
            } catch {
                try? FileManager.default.removeItem(at: requestURL)
                try? FileManager.default.removeItem(at: readyURL)
                let alert = NSAlert()
                alert.messageText = "无法重新打开\(AppBrand.displayName)"
                alert.informativeText = "请退出应用，再从访达重新打开。"
                alert.runModal()
            }
        }
    }

    private static func relaunchURL(for leaseURL: URL) -> URL {
        leaseURL.deletingLastPathComponent().appendingPathComponent("relaunch.json")
    }

    private static func readinessURL(for leaseURL: URL, request: RelaunchRequest) -> URL {
        leaseURL.deletingLastPathComponent().appendingPathComponent("relaunch-\(request.id.uuidString).ready")
    }

    private init(lease: SingleInstanceLease, leaseURL: URL, reopenedForPermissions: Bool) {
        self.lease = lease
        self.leaseURL = leaseURL
        self.reopenedForPermissions = reopenedForPermissions
    }
}
