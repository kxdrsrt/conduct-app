import ServiceManagement

/// Manages the login item. macOS is the only source of truth, the user can change it there too.
enum LaunchAtLoginManager {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Changes the login item and returns the state that really resulted.
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        let service = SMAppService.mainApp
        do {
            if enabled && service.status != .enabled { try service.register() }
            if !enabled && service.status != .notRegistered { try service.unregister() }
        } catch {
            NSLog("Conduct: login item: %@", error.localizedDescription)
        }
        // Switched off in System Settings before: only the user can allow it again
        if enabled && service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        return isEnabled
    }

    /// Version 1.0 used a LaunchAgent on macOS 11 and 12. After a system update it would start
    /// the app a second time.
    static func removeLegacyAgent() {
        let agent = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.conductapp.Conduct.plist")
        guard FileManager.default.fileExists(atPath: agent.path) else { return }
        try? FileManager.default.removeItem(at: agent)
        setEnabled(true)
    }
}
