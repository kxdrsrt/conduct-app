import AppKit
import Combine

/// What the menu and the windows show about the running app. Main thread only.
final class AppStatus: ObservableObject {
    static let shared = AppStatus()

    /// The media keys reach Conduct.
    @Published var isListening = false
    /// The player that got the last command in Auto mode.
    @Published var autoTarget: MusicApp?

    /// Why the last command did not arrive, nil if it did.
    @Published private(set) var problem: DeliveryProblem?

    func report(_ new: DeliveryProblem?) {
        if new != problem { problem = new }
    }

    func line(selected: MusicApp = Preferences.shared.selectedApp) -> String {
        guard isListening else { return L("status.noAccess") }
        if let problem = problem { return problem.text }
        guard selected == .auto else { return selected.displayName }
        guard let target = autoTarget else { return L("status.auto") }
        return String(format: L("status.autoTarget"), target.displayName)
    }
}
