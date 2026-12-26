import AppKit
import Carbon

/// Controls YouTube and YouTube Music in the browser. In this order, each step tried with the real
/// browsers (see ROADMAP.md):
/// 1. JavaScript in the tab that plays. Exact, works in the background, the user has to allow it.
/// 2. Safari and others with WebKit, while they are heard: the media key goes on to macOS, which gives
///    it to them. Not Chrome, there an open Spotify gets it. Not after a pause, that wears off.
///    Next and previous only for YouTube Music.
/// 3. The site's own shortcut. If YouTube is not the tab in front, it is brought there for a moment.
/// Volume without JavaScript changes the Mac's volume, only YouTube Music has a shortcut for its own.
/// If nothing fits, the user is told.
final class YouTubeController: MusicControllerProtocol {
    let app = MusicApp.youtube

    /// The outside world, replaced in tests.
    struct World {
        var browsers: () -> [Browser] = { Browser.all.filter { $0.runningApp != nil } }
        var assertions: () -> [AudioActivity.Assertion] = AudioActivity.assertions
        /// Bundle ID. Never waits for the user.
        var permission: (String) -> Permissions.Automation = AutomationGate.shared.state
        var pid: (Browser) -> pid_t? = { $0.runningApp?.processIdentifier }
        var run: (String, String) -> Result<NSAppleEventDescriptor, ScriptError> = ScriptRunner.execute
        var postKey: (MediaKeyEvent) -> Bool = SystemMediaKey.post
        var step: () -> Int = { Preferences.shared.volumeStep }
    }
    private let world: World

    /// Only touched on `appleScriptQueue`.
    private var lastTab: [String: YouTubeTab] = [:]

    init(world: World = World()) { self.world = world }

    /// Whether a supported browser is open. Quick, does not look at the tabs.
    var isRunning: Bool { !world.browsers().isEmpty }

    func perform(_ event: MediaKeyEvent) {
        appleScriptQueue.async { [self] in
            let problem = deliver(event)
            DispatchQueue.main.async { AppStatus.shared.report(problem) }
        }
    }

    // MARK: Looking (on `appleScriptQueue`)

    private func audible(_ browsers: [Browser]) -> [Browser] {
        guard !browsers.isEmpty else { return [] }
        let assertions = world.assertions()
        return browsers.filter { b in world.pid(b).map { AudioActivity.isPlaying(b, pid: $0, in: assertions) } ?? false }
    }
    var browserIsAudible: Bool { !audible(world.browsers()).isEmpty }

    /// Whether an open browser has YouTube open.
    func hasOpenTab(onlyAudible: Bool = false) -> Bool {
        let browsers = world.browsers()
        return (onlyAudible ? audible(browsers) : browsers).contains { !((try? tabs(in: $0).get()) ?? []).isEmpty }
    }

    private func tabs(in browser: Browser) -> Result<[YouTubeTab], ScriptError> {
        if let script = BrowserScripts.tabs(browser) {
            switch world.permission(browser.id) {
            case .allowed: break
            case .notAsked, .denied: return .failure(ScriptError(code: Int(errAEEventNotPermitted), message: ""))
            case .appClosed: return .success([])
            }
            return world.run(script, browser.name).map { YouTubeTab.parse($0.stringValue ?? "") }
        }
        guard let pid = world.pid(browser) else { return .success([]) }
        return world.run(BrowserScripts.frontTitle(pid: pid), browser.name).map {
            let title = $0.stringValue ?? ""
            guard title.contains("YouTube") else { return [] }
            let host = title.contains("YouTube Music") ? "music" : "www"
            return [YouTubeTab(window: "", index: 0, isFront: true, address: "https://\(host).youtube.com/")]
        }
    }

    // MARK: Commands (on `appleScriptQueue`)

    /// - Returns: nil if the command was delivered
    func deliver(_ event: MediaKeyEvent) -> DeliveryProblem? {
        let running = world.browsers(), loud = audible(running)
        var problem = DeliveryProblem.noYouTube
        // The browser that can be heard first
        for browser in loud + running.filter({ !loud.contains($0) }) {
            guard let pid = world.pid(browser) else { continue }
            let mayPost = browser.usesWebKit && loud.contains(browser) && !event.isVolume
            let tabs: [YouTubeTab]
            switch self.tabs(in: browser) {
            case .success(let found): tabs = found
            case .failure(let error):
                // Without a look at the tabs only macOS can still help
                if mayPost, world.postKey(event) { return nil }
                if problem == .noYouTube { problem = error.problem(browser.name) }
                continue
            }
            guard !tabs.isEmpty else { continue }

            if browser.allowsJavaScript, runJavaScript(event, tabs, browser) { return nil }
            // YouTube itself ignores next and previous from macOS for a single video, its shortcut does not
            let ignored = [.next, .previous].contains(event) && !tabs.contains(where: \.isMusic)
            if mayPost, !ignored, world.postKey(event) { return nil }
            let tab = shortcutTab(tabs, browser)
            // YouTube takes the arrow keys only while its player has the focus and scrolls the page otherwise
            if [.volumeUp, .volumeDown].contains(event), !tab.isMusic, world.postKey(event) { return nil }
            if let failed = pressShortcut(event, tab, browser, pid) { problem = failed } else { return nil }
        }
        return problem
    }

    /// The tab in front, else the one we controlled last, else any. There is at least one.
    private func shortcutTab(_ tabs: [YouTubeTab], _ browser: Browser) -> YouTubeTab {
        let last = lastTab[browser.id]
        return tabs.first(where: \.isFront) ?? tabs.first { $0.index == last?.index && $0.window == last?.window } ?? tabs[0]
    }

    /// - Returns: nil if it worked
    private func pressShortcut(_ event: MediaKeyEvent, _ tab: YouTubeTab, _ browser: Browser, _ pid: pid_t) -> DeliveryProblem? {
        // System Events starts by itself when it is needed, so "closed" is fine
        guard [.allowed, .appClosed].contains(world.permission("com.apple.systemevents")) else { return .notAllowed("System Events") }
        var oldTab: String?
        if !tab.isFront {
            guard let reveal = BrowserScripts.reveal(tab, of: browser) else { return .bringToFront(browser.name) }
            guard case .success(let old) = world.run(reveal, browser.name), let old = old.stringValue, old != "no" else {
                return .needsJavaScript(browser.name)
            }
            oldTab = old
        }
        defer {
            if let oldTab = oldTab, let script = BrowserScripts.restore(oldTab, window: tab.window, of: browser) { _ = world.run(script, browser.name) }
        }
        let key = BrowserScripts.key(event, isMusic: tab.isMusic, restarts: tab.isSingleVideo)
        switch world.run(BrowserScripts.press(key, isMusic: tab.isMusic, pid: pid, in: browser), "System Events") {
        case .success(let result) where result.booleanValue:
            lastTab[browser.id] = tab
            return nil
        case .success: return .failed(browser.name)
        case .failure(let error): return error.problem("System Events")
        }
    }

    private func runJavaScript(_ event: MediaKeyEvent, _ tabs: [YouTubeTab], _ browser: Browser) -> Bool {
        var known: [YouTubeTab] = []
        for var tab in tabs {
            guard let script = BrowserScripts.javaScript(YouTubeJavaScript.state, in: tab, of: browser) else { return false }
            // Switched off for the whole browser: the first tab already tells
            guard case .success(let result) = world.run(script, browser.name + " JavaScript") else { break }
            tab.state = YouTubeTab.State(rawValue: result.stringValue ?? "") ?? .none
            known.append(tab)
            if tab.state == .playing { break }
        }
        guard let tab = YouTubeTab.choose(known, last: lastTab[browser.id]),
              let script = BrowserScripts.javaScript(YouTubeJavaScript.action(event, step: world.step()), in: tab, of: browser),
              case .success(let result) = world.run(script, browser.name + " JavaScript"), result.stringValue == "ok" else { return false }
        lastTab[browser.id] = tab
        return true
    }
}
