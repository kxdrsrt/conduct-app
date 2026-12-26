import Sparkle

/// Automatic updates with Sparkle.
final class UpdateController {
    static let shared = UpdateController()

    // Not started here: the tests draw the About page and must not look for updates
    private let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    private var updater: SPUUpdater { controller.updater }

    /// Starts the scheduled checks. Call it once at launch.
    func start() { controller.startUpdater() }

    func checkForUpdates() { controller.checkForUpdates(nil) }

    var lastCheck: Date? { updater.lastUpdateCheckDate }

    /// Stored by Sparkle, on by default (`SUEnableAutomaticChecks` in Info.plist).
    var automaticallyChecksForUpdates: Bool {
        get { updater.automaticallyChecksForUpdates }
        set { updater.automaticallyChecksForUpdates = newValue }
    }
}
