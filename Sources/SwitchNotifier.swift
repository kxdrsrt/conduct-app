import UserNotifications

/// Tells which app gets the media keys from now on, if the user wants that.
enum SwitchNotifier {
    static func show(_ key: String, _ app: MusicApp) {
        guard Preferences.shared.notifyOnSwitch else { return }
        requestPermission { granted in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Conduct"
            content.body = String(format: L(key), app.displayName)
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: "conduct-switch", content: content, trigger: nil))
        }
    }

    /// macOS asks the user only once, later calls return the earlier answer. Main thread.
    static func requestPermission(_ done: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, _ in
            DispatchQueue.main.async { done(granted) }
        }
    }
}
