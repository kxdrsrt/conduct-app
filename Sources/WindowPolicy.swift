import AppKit

/// The app has a Dock icon only while one of its windows is open. One place decides, so that
/// closing one window cannot send another one to the background.
enum WindowPolicy {
    static func update() {
        let anyOpen = SettingsWindowController.shared.isOpen || WelcomeWindowController.shared.isOpen
        let policy: NSApplication.ActivationPolicy = anyOpen ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }

    /// For `windowWillClose`: decides once the window is gone, and has the status item shown again,
    /// which can disappear when the policy changes.
    static func windowClosed() {
        DispatchQueue.main.async {
            update()
            DispatchQueue.main.async { NotificationCenter.default.post(name: .settingsChanged, object: nil) }
        }
    }
}

extension Notification.Name {
    /// Asks the app to apply all settings again.
    static let settingsChanged = Notification.Name("ConductSettingsChanged")
}
