import AppKit
import Security
import R1Core

/// Runs before the instance lease, history, clipboard polling or permission checks.
@MainActor enum DistributionLaunchCoordinator {
    static let installedURL = URL(fileURLWithPath: "/Applications/Lite Paste.app", isDirectory: true)
    private static let revealReceiptKey = "r1.revealedInstalledRelease"
    private static let redirectedArgument = "--r1-installed-launch"

    static func redirectIfNeeded() {
        let source = Bundle.main.bundleURL
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let directories = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
        guard isDistributionImage(source) else {
            let receipt = revealReceipt(for: source, version: version, build: build)
            let decision = DistributionLaunchPolicy.decide(isDistributionImage: false,
                currentVersion: version, currentBuild: build, installed: nil,
                isInstalledLocation: LaunchAtLoginLocation.isInstalled(application: source, directories: directories),
                hasRevealedThisRelease: UserDefaults.standard.string(forKey: revealReceiptKey) == receipt)
            if decision == .revealInstalledLocation {
                // Let the app's initial permission window settle before making
                // the installed location visible. Never launch a copy watcher.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    revealInstalledCopy(source, version: version, build: build)
                }
            }
            return
        }
        // Look only for our own app in supported Applications directories.
        let installed = directories.flatMap { directory in
            ["Lite Paste.app", "lite-paste.app"].map { directory.appendingPathComponent($0, isDirectory: true) }
        }.first { url in
            guard let bundle = Bundle(url: url) else { return false }
            let candidate = InstalledApplicationCandidate(bundleID: bundle.bundleIdentifier ?? "",
                version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
                signatureMatches: signaturesMatch(source: source, installed: url))
            return DistributionLaunchPolicy.decide(isDistributionImage: true, currentVersion: version,
                currentBuild: build, installed: candidate,
                hasRedirectedFromReadOnlyLocation: CommandLine.arguments.contains(redirectedArgument)) == .openInstalledCopy
        }
        NSApplication.shared.setActivationPolicy(.accessory)
        guard let installed else {
            showInstallInstructions(wasRedirected: CommandLine.arguments.contains(redirectedArgument))
            exit(EXIT_SUCCESS)
        }
        let result = LaunchResult()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.arguments = [redirectedArgument]
        configuration.createsNewApplicationInstance = true // Never reuse this image process by bundle ID.
        NSWorkspace.shared.openApplication(at: installed, configuration: configuration) { _, error in
            Task { @MainActor in result.failed = error != nil; result.finished = true }
        }
        let deadline = Date().addingTimeInterval(12)
        while !result.finished && Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        guard result.finished && !result.failed else {
            NSWorkspace.shared.activateFileViewerSelecting([installed])
            let alert = NSAlert()
            alert.messageText = "请从“应用程序”打开 \(AppBrand.displayName)"
            alert.informativeText = "已为你找到安装的 \(AppBrand.displayName)。"
            alert.runModal()
            exit(EXIT_FAILURE)
        }
        // Reveal after launching, so activation of the app cannot immediately
        // hide the Finder window behind the app's initial settings window.
        let installedBundle = Bundle(url: installed)
        revealInstalledCopy(installed,
            version: installedBundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? version,
            build: installedBundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? build)
        print("[r1 installation] Opened the installed copy; image process exited before initialization.")
        exit(EXIT_SUCCESS)
    }

    static func isDistributionImage(_ applicationURL: URL) -> Bool {
        // Read-only locations must use an installed copy, regardless of mount
        // path. This also works when Gatekeeper randomises the bundle's path,
        // without relying on private translocation APIs or path conventions.
        (try? applicationURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true
    }

    private static func revealReceipt(for url: URL, version: String, build: String) -> String {
        "\(version) (\(build)) @ \(url.resolvingSymlinksInPath().standardizedFileURL.path)"
    }

    private static func revealInstalledCopy(_ url: URL, version: String, build: String) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
        UserDefaults.standard.set(revealReceipt(for: url, version: version, build: build), forKey: revealReceiptKey)
    }

    static func signaturesMatch(source: URL, installed: URL) -> Bool {
        var sourceCode: SecStaticCode?
        var installedCode: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(source as CFURL, [], &sourceCode) == errSecSuccess, let sourceCode,
              SecCodeCopyDesignatedRequirement(sourceCode, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(installed as CFURL, [], &installedCode) == errSecSuccess, let installedCode else { return false }
        return SecStaticCodeCheckValidity(installedCode,
            SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate), requirement) == errSecSuccess
    }

    private static func showInstallInstructions(wasRedirected: Bool = false) {
        let alert = NSAlert()
        alert.messageText = wasRedirected ? "请从“应用程序”重新打开 \(AppBrand.displayName)" : "请先安装 \(AppBrand.displayName)"
        alert.informativeText = wasRedirected
            ? "已打开应用程序文件夹。请退出镜像中的 \(AppBrand.displayName)，再打开已安装的副本。"
            : "将 \(AppBrand.displayName) 拖入 Applications，再打开应用程序中的 \(AppBrand.displayName)。"
        if wasRedirected { NSWorkspace.shared.open(installedURL.deletingLastPathComponent()) }
        alert.addButton(withTitle: "打开应用程序")
        alert.addButton(withTitle: "退出")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(installedURL.deletingLastPathComponent())
        }
    }
    @MainActor private final class LaunchResult {
        var finished = false
        var failed = false
    }
}
