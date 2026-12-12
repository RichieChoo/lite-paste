import Foundation

/// Calls only the real location classifier. Does not run the app, launch
/// Finder, initialize clipboard services, or read/change system permissions.
@main struct InstallationLocationProbe {
    @MainActor static func main() throws {
        precondition(CommandLine.arguments.count == 3)
        let mounted = URL(fileURLWithPath: CommandLine.arguments[1])
        let developer = URL(fileURLWithPath: CommandLine.arguments[2])
        precondition(!mounted.path.hasPrefix("/Volumes/"), "Use a controlled custom mount point")
        precondition(DistributionLaunchCoordinator.isDistributionImage(mounted), "Read-only app must use the installed copy")
        precondition(!DistributionLaunchCoordinator.isDistributionImage(developer), "Writable developer builds must continue normally")
        print("Read-only custom mount requires installation; writable development app is unaffected. No UI or clipboard access.")
    }
}
