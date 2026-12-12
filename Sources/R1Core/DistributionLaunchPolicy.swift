import Foundation

public struct InstalledApplicationCandidate: Sendable {
    public let bundleID: String
    public let version: String
    public let build: String
    public let signatureMatches: Bool
    public init(bundleID: String, version: String, build: String, signatureMatches: Bool) {
        self.bundleID = bundleID; self.version = version; self.build = build; self.signatureMatches = signatureMatches
    }
}

public enum DistributionLaunchDecision: Equatable, Sendable {
    case runHere, revealInstalledLocation, openInstalledCopy, requireInstallation
}

/// A read-only installer must never become the user's clipboard-monitoring app.
public enum DistributionLaunchPolicy {
    public static func decide(isDistributionImage: Bool, currentVersion: String, currentBuild: String,
                              installed: InstalledApplicationCandidate?, isInstalledLocation: Bool = false,
                              hasRevealedThisRelease: Bool = false,
                              hasRedirectedFromReadOnlyLocation: Bool = false) -> DistributionLaunchDecision {
        guard isDistributionImage else {
            return isInstalledLocation && !hasRevealedThisRelease ? .revealInstalledLocation : .runHere
        }
        guard !hasRedirectedFromReadOnlyLocation else { return .requireInstallation }
        guard let installed, installed.bundleID == "com.sleepworks.r1", installed.signatureMatches,
              validVersion(installed.version), validVersion(currentVersion),
              let installedBuild = UInt64(installed.build), let sourceBuild = UInt64(currentBuild) else {
            return .requireInstallation
        }
        let versionOrder = installed.version.compare(currentVersion, options: .numeric)
        guard versionOrder == .orderedDescending || (versionOrder == .orderedSame && installedBuild >= sourceBuild) else {
            return .requireInstallation
        }
        return .openInstalledCopy
    }
    private static func validVersion(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        return !parts.isEmpty && parts.allSatisfy { UInt64($0) != nil }
    }
}
