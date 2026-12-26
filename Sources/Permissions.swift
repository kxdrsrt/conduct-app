import AppKit

/// The two permissions Conduct needs: Accessibility for the keys, Automation for each player.
enum Permissions {
    static var accessibility: Bool { AXIsProcessTrusted() }

    /// Puts Conduct on the list in System Settings and opens it there.
    static func askForAccessibility() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        openSettings("Privacy_Accessibility")
    }

    static func openAutomationSettings() { openSettings("Privacy_Automation") }

    private static func openSettings(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }

    enum Automation { case allowed, denied, notAsked, appClosed }

    /// Whether we may control an app. Never opens the app. Waits while macOS asks the user, whatever
    /// it asks about, so go through `AutomationGate` where that matters.
    static func automation(for bundleID: String, mayPrompt: Bool = false) -> Automation {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return .appClosed }
        switch AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, mayPrompt) {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
        default: return .appClosed // procNotFound: macOS answers only for open apps
        }
    }
}
