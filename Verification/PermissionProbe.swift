import AppKit
import ApplicationServices

/// Read-only diagnostics: no prompting, settings navigation, event taps,
/// clipboard access or window/field enumeration. Only Finder's app-role type
/// is used to test whether an AX message is actually permitted.
@main struct PermissionProbe {
    static func main() throws {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false] as CFDictionary
        var result: [String: Any] = ["bundleID": Bundle.main.bundleIdentifier ?? "none",
            "AX": AXIsProcessTrusted(), "AXOptionsNoPrompt": AXIsProcessTrustedWithOptions(options),
            "post": CGPreflightPostEventAccess()]
        if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
            let element = AXUIElementCreateApplication(finder.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.25)
            var value: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value)
            result["finderRoleError"] = error.rawValue
            result["finderRoleIsApplication"] = (value as? String) == kAXApplicationRole
        }
        print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: .sortedKeys), as: UTF8.self))
    }
}
