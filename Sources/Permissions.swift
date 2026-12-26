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

    /// Whether we may control an app. Never asks the user and never opens the app.
    /// Can take a moment, so not on the main thread.
    static func automation(for bundleID: String) -> Automation {
        ask(bundleID, mayPrompt: false)
    }

    private static var asked: Set<String> = []

    /// Has macOS ask the user, once per app and start of Conduct. Returns at once.
    static func askForAutomation(_ bundleID: String) {
        DispatchQueue.main.async {
            guard asked.insert(bundleID).inserted else { return }
            DispatchQueue.global(qos: .userInitiated).async { _ = ask(bundleID, mayPrompt: true) }
        }
    }

    private static func ask(_ bundleID: String, mayPrompt: Bool) -> Automation {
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
