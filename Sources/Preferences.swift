import Foundation
import Cocoa

/// Supported music applications
enum MusicApp: String, CaseIterable {
    // Auto detection
    case auto = "auto"

    // Official players (sorted first)
    case appleMusic = "com.apple.Music"
    case spotify = "com.spotify.client"

    // Third-party players
    case doppler = "co.brushedtype.doppler-macos"
    case vox = "com.coppertino.Vox"
    case swinsian = "com.swinsian.Swinsian"
    case cider = "sh.cider.classic"
    case daftCloud = "com.daftcloud.DaftCloud"

    // Browser-based
    case youtube = "youtube"

    var displayName: String {
        switch self {
        case .auto: return L("app.auto")
        case .appleMusic: return L("app.appleMusic")
        case .spotify: return L("app.spotify")
        case .doppler: return L("app.doppler")
        case .vox: return L("app.vox")
        case .swinsian: return L("app.swinsian")
        case .cider: return L("app.cider")
        case .daftCloud: return L("app.daftCloud")
        case .youtube: return L("app.youtube")
        }
    }

    var isOfficialPlayer: Bool {
        switch self {
        case .appleMusic, .spotify: return true
        default: return false
        }
    }

    var isBrowserBased: Bool {
        switch self {
        case .youtube: return true
        default: return false
        }
    }

    /// Whether this app is installed on the system
    var isInstalled: Bool {
        switch self {
        case .auto: return true
        case .youtube: return true // Browser-based, always available
        default:
            // Check if any app with this bundle ID exists
            return NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue) != nil
        }
    }

    /// Whether other apps may control it at all: it has to bring a scripting dictionary.
    /// True for apps that are not installed, nobody knows yet.
    var isScriptable: Bool {
        guard !isBrowserBased, self != .auto,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue),
              let info = Bundle(url: url)?.infoDictionary else { return true }
        return info["OSAScriptingDefinition"] != nil || info["NSAppleScriptEnabled"] != nil
    }

    /// Players that can be offered for selection.
    static var available: [MusicApp] { selectablePlayers.filter(\.isInstalled) }

    /// Icon filename in the app bundle Resources
    private var iconFileName: String {
        switch self {
        case .auto: return "auto"
        case .appleMusic: return "apple-music"
        case .spotify: return "spotify"
        case .doppler: return "doppler"
        case .vox: return "vox"
        case .swinsian: return "swinsian"
        case .cider: return "cider"
        case .daftCloud: return "daftcloud"
        case .youtube: return "youtube"
        }
    }

    /// The app's official logo icon from the bundle
    var icon: NSImage? {
        if let path = Bundle.main.path(forResource: iconFileName, ofType: "png"),
           let image = NSImage(contentsOfFile: path) {
            return image
        }
        // Fallback to system icon
        if self == .auto {
            return NSImage(systemSymbolName: "wand.and.stars", accessibilityDescription: "Auto")
        }
        return NSImage(systemSymbolName: "music.note", accessibilityDescription: displayName)
    }

    /// The user's order for Auto mode, completed with players it does not contain yet.
    static var effectivePriority: [MusicApp] {
        let saved = Preferences.shared.autoPriority.compactMap(MusicApp.init(rawValue:)).filter { $0 != .auto }
        return saved + defaultPriority.filter { !saved.contains($0) }
    }

    /// Puts the reordered apps (the installed ones, which the settings show) back into the full
    /// order, the others keep their places.
    static func merge(_ shown: [MusicApp], into full: [MusicApp]) -> [MusicApp] {
        var next = shown.makeIterator()
        return full.map { shown.contains($0) ? next.next() ?? $0 : $0 }
    }

    /// The next target for the global shortcut: Auto and every installed player, in turn.
    static func next(after current: MusicApp, installed: (MusicApp) -> Bool = { $0.isInstalled }) -> MusicApp {
        let all = allCases
        let start = all.firstIndex(of: current) ?? 0
        return (1...all.count).map { all[(start + $0) % all.count] }.first(where: installed) ?? .auto
    }

    /// All cases excluding .auto, used for auto-detection scanning
    static var selectablePlayers: [MusicApp] {
        allCases.filter { $0 != .auto }
    }

    /// Default Auto-mode priority order, sorted by popularity:
    /// Spotify, Apple Music, YouTube, DaftCloud, Doppler, Cider, Vox, Swinsian.
    static var defaultPriority: [MusicApp] {
        let preferred: [MusicApp] = [.spotify, .appleMusic, .youtube, .daftCloud, .doppler, .cider, .vox, .swinsian]
        return preferred + selectablePlayers.filter { !preferred.contains($0) }
    }
}

/// User preferences
class Preferences {
    static let shared = Preferences()

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let selectedApp = "selectedMusicApp"
        static let controlVolumeKeys = "controlVolumeKeys"
        static let pauseOthersOnPlay = "pauseOthersOnPlay"
        static let autoPriority = "autoPriority"
        static let globalHotkeyEnabled = "globalHotkeyEnabled"
        static let globalHotkeyKeyCode = "globalHotkeyKeyCode"
        static let globalHotkeyModifiers = "globalHotkeyModifiers"
        static let notifyOnSwitch = "notifyOnSwitch"
        static let hideMenuBarIcon = "hideMenuBarIcon"
        static let ignoredApps = "ignoredApps"
        static let volumeStep = "volumeStep"
        static let playOnWake = "playOnWake"
        static let showSplashOnLaunch = "showSplashOnLaunch"

        static let all = [selectedApp, controlVolumeKeys, pauseOthersOnPlay, autoPriority,
                          globalHotkeyEnabled, globalHotkeyKeyCode, globalHotkeyModifiers,
                          notifyOnSwitch, hideMenuBarIcon, ignoredApps, volumeStep, playOnWake, showSplashOnLaunch]
    }

    func registerDefaults() {
        defaults.register(defaults: [
            Keys.selectedApp: MusicApp.auto.rawValue,
            Keys.controlVolumeKeys: false,
            Keys.pauseOthersOnPlay: true,
            Keys.autoPriority: [String](),
            Keys.globalHotkeyEnabled: false,
            Keys.globalHotkeyKeyCode: 46, // M key (virtual key code)
            Keys.globalHotkeyModifiers: 6144, // controlKey (4096) | optionKey (2048) = ⌃⌥
            Keys.notifyOnSwitch: false, // needs a permission, asked for when it is switched on
            Keys.hideMenuBarIcon: false,
            Keys.ignoredApps: [String](),
            Keys.volumeStep: 5,
            Keys.playOnWake: false,
            Keys.showSplashOnLaunch: true,
        ])
    }

    var selectedApp: MusicApp {
        get {
            let raw = defaults.string(forKey: Keys.selectedApp) ?? MusicApp.auto.rawValue
            return MusicApp(rawValue: raw) ?? .auto
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.selectedApp)
        }
    }

    var controlVolumeKeys: Bool {
        get { defaults.bool(forKey: Keys.controlVolumeKeys) }
        set { defaults.set(newValue, forKey: Keys.controlVolumeKeys) }
    }

    var pauseOthersOnPlay: Bool {
        get { defaults.bool(forKey: Keys.pauseOthersOnPlay) }
        set { defaults.set(newValue, forKey: Keys.pauseOthersOnPlay) }
    }

    /// Custom priority order for Auto mode (array of MusicApp rawValues)
    var autoPriority: [String] {
        get { defaults.stringArray(forKey: Keys.autoPriority) ?? [] }
        set { defaults.set(newValue, forKey: Keys.autoPriority) }
    }


    var globalHotkeyEnabled: Bool {
        get { defaults.bool(forKey: Keys.globalHotkeyEnabled) }
        set { defaults.set(newValue, forKey: Keys.globalHotkeyEnabled) }
    }

    var globalHotkeyKeyCode: Int {
        get { defaults.integer(forKey: Keys.globalHotkeyKeyCode) }
        set { defaults.set(newValue, forKey: Keys.globalHotkeyKeyCode) }
    }

    var globalHotkeyModifiers: Int {
        get { defaults.integer(forKey: Keys.globalHotkeyModifiers) }
        set { defaults.set(newValue, forKey: Keys.globalHotkeyModifiers) }
    }

    var notifyOnSwitch: Bool {
        get { defaults.bool(forKey: Keys.notifyOnSwitch) }
        set { defaults.set(newValue, forKey: Keys.notifyOnSwitch) }
    }

    var hideMenuBarIcon: Bool {
        get { defaults.bool(forKey: Keys.hideMenuBarIcon) }
        set { defaults.set(newValue, forKey: Keys.hideMenuBarIcon) }
    }

    /// Array of MusicApp rawValues to ignore in Auto mode
    var ignoredApps: [String] {
        get { defaults.stringArray(forKey: Keys.ignoredApps) ?? [] }
        set { defaults.set(newValue, forKey: Keys.ignoredApps) }
    }

    /// Volume step size (1-20, representing percentage per press)
    var volumeStep: Int {
        get { defaults.integer(forKey: Keys.volumeStep) }
        set { defaults.set(newValue, forKey: Keys.volumeStep) }
    }

    var playOnWake: Bool {
        get { defaults.bool(forKey: Keys.playOnWake) }
        set { defaults.set(newValue, forKey: Keys.playOnWake) }
    }

    var showSplashOnLaunch: Bool {
        get { defaults.bool(forKey: Keys.showSplashOnLaunch) }
        set { defaults.set(newValue, forKey: Keys.showSplashOnLaunch) }
    }

    /// Reset all preferences to their default values. Only our own: the same domain also holds
    /// Sparkle's update settings and window positions.
    /// - Returns: what the user had set, for `restore`
    @discardableResult
    func resetToDefaults() -> [String: Any] {
        let own = Bundle.main.bundleIdentifier.flatMap(defaults.persistentDomain) ?? [:]
        for key in Keys.all { defaults.removeObject(forKey: key) }
        return own.filter { Keys.all.contains($0.key) }
    }

    func restore(_ values: [String: Any]) {
        for (key, value) in values where Keys.all.contains(key) { defaults.set(value, forKey: key) }
    }
}
