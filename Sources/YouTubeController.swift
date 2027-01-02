import AppKit
import Carbon

/// Controls YouTube and YouTube Music in the browser. In this order, each step tried with the real
/// browsers (see ROADMAP.md):
/// 1. JavaScript in the tab that plays. Exact, works in the background, the user has to allow it.
/// 2. Safari and others with WebKit, while they are heard: the media key goes on to macOS, which gives
///    it to them. Not Chrome, there an open Spotify gets it. Not after a pause, that wears off.
///    Next and previous only for YouTube Music.
/// 3. The site's own shortcut. If YouTube is not the tab in front, it is brought there for a moment.
/// Search takes no JavaScript and no commands for its tabs, but it can be controlled from behind, see
/// `BackgroundBrowser`. macOS alone is not enough there: Search gives the media keys back ten seconds
/// after a pause.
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
        var background: (pid_t) -> BackgroundBrowser = { SearchInBackground(pid: $0) }
        var sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
        var step: () -> Int = { Preferences.shared.volumeStep }
    }
    private let world: World

    /// Only touched on `appleScriptQueue`.
    private var lastTab: [String: YouTubeTab] = [:]
    /// The title of a tab that was paused through macOS, its address is not known then.
    private var lastTitle: [String: String] = [:]

    /// A look at a hidden tab, open as long as more key presses wait. Going back and forth between them
    /// would take longer, and the switches would overlap. Only touched on `appleScriptQueue`.
    private struct Visit {
        let background: BackgroundBrowser, browser: Browser, window: String, wasInPicture: Bool
        var isAway = false, startsVideo = false
    }
    private var visit: Visit?

    /// When "next" last worked. While the video after it loads, YouTube does not know the one after that
    /// and ignores the key. Only then it is pressed again, and only as long as nothing has changed.
    private var lastNext = Date.distantPast
    private func untilNext(_ press: () -> Bool?) -> Bool? {
        var tries = Date().timeIntervalSince(lastNext) < 6 ? 5 : 1
        while true {
            let arrived = press()
            tries -= 1
            if arrived == true { lastNext = Date() }
            if arrived != false || tries == 0 { return arrived }
        }
    }

    /// macOS may give the key to another player that is open, so this looks whether the browser falls
    /// silent. Only once for each key press, a second one could start it again.
    private var askedMacOS = false
    private func pausesThroughMacOS(_ browser: Browser) -> Bool {
        guard !askedMacOS else { return false }
        askedMacOS = true
        guard world.postKey(.playPause) else { return false }
        for _ in 0..<60 {
            if audible([browser]).isEmpty { return true }
            world.sleep(0.02)
        }
        return false
    }

    /// Key presses that wait for the one before.
    private var waiting = 0
    private let waitingLock = NSLock()
    private func changeWaiting(by n: Int) -> Int { waitingLock.lock(); defer { waitingLock.unlock() }; waiting += n; return waiting }

    init(world: World = World()) { self.world = world }

    /// Whether a supported browser is open. Quick, does not look at the tabs.
    var isRunning: Bool { !world.browsers().isEmpty }

    func perform(_ event: MediaKeyEvent) {
        _ = changeWaiting(by: 1)
        appleScriptQueue.async { [self] in
            _ = changeWaiting(by: -1)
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
        defer { endVisit() }
        askedMacOS = false
        let running = world.browsers(), loud = audible(running)
        var problem = DeliveryProblem.noYouTube
        // The browser that can be heard first
        for browser in loud + running.filter({ !loud.contains($0) }) {
            guard let pid = world.pid(browser) else { continue }
            let mayPost = browser.usesWebKit && loud.contains(browser) && !event.isVolume
            if browser.kind == .readOnly, let arrived = deliverAtOnce(event, browser, pid, isLoud: loud.contains(browser)) {
                return arrived ? nil : .failed(browser.name)
            }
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
            if browser.kind == .readOnly {
                if let failed = deliverBehind(event, tabs, browser, pid, isLoud: loud.contains(browser)) { problem = failed; continue }
                return nil
            }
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

    /// The tab in front, else the one we controlled last, else one with a video, else any. There is at least one.
    private func shortcutTab(_ tabs: [YouTubeTab], _ browser: Browser) -> YouTubeTab {
        tabs.first(where: \.isFront) ?? lastUsed(tabs, browser) ?? tabs.first { $0.address.contains("/watch") } ?? tabs[0]
    }

    /// Tabs move, so the address counts before the place.
    private func lastUsed(_ tabs: [YouTubeTab], _ browser: Browser) -> YouTubeTab? {
        guard let last = lastTab[browser.id] else { return nil }
        return tabs.first { $0.address == last.address } ?? tabs.first { $0.index == last.index && $0.window == last.window }
    }

    /// - Returns: nil if it worked
    private func pressShortcut(_ event: MediaKeyEvent, _ tab: YouTubeTab, _ browser: Browser, _ pid: pid_t) -> DeliveryProblem? {
        // System Events starts by itself when it is needed, so "closed" is fine
        guard [.allowed, .appClosed].contains(world.permission("com.apple.systemevents")) else { return .notAllowed("System Events") }
        var oldTab: String?
        if !tab.isFront {
            guard let reveal = BrowserScripts.reveal(tab, of: browser),
                  case .success(let old) = world.run(reveal, browser.name), let old = old.stringValue, old != "no" else {
                return .needsJavaScript(browser.name)
            }
            oldTab = old
        }
        defer {
            if let oldTab = oldTab, let script = BrowserScripts.restore(oldTab, window: tab.window, of: browser) { _ = world.run(script, browser.name) }
        }
        let key = BrowserScripts.key(event, isMusic: tab.isMusic, restarts: tab.isSingleVideo)
        switch world.run(BrowserScripts.press(key, isMusic: tab.isMusic, pid: pid), "System Events") {
        case .success(let result) where result.booleanValue:
            lastTab[browser.id] = tab
            return nil
        case .success: return .failed(browser.name)
        case .failure(let error): return error.problem("System Events")
        }
    }

    /// For a browser that stays behind: what works without a look at the tabs, which takes longer than
    /// everything here together. Nothing moves, also while the window is minimized.
    /// - Returns: whether it arrived, nil if this way does not fit
    private func deliverAtOnce(_ event: MediaKeyEvent, _ browser: Browser, _ pid: pid_t, isLoud: Bool) -> Bool? {
        if event == .volumeUp || event == .volumeDown { return nil }
        let background = world.background(pid)
        if event == .mute, background.toggleTabSound() { return true }

        if event == .playPause, background.isInPictureInPicture, let title = isLoud ? background.audibleTitle : lastTitle[browser.id],
           title.contains("YouTube"), background.pressPictureInPicture(pause: isLoud) {
            lastTitle[browser.id] = title
            return true
        }

        // What floats is the one, unless it is silent and another tab is heard
        guard let video = background.floating, video.isPlaying || !isLoud else {
            guard event == .playPause else { return nil }
            var title = background.toggleSidebarPlayer(pausesOnly: isLoud)
            if title == nil, isLoud, let heard = background.audibleTitle, heard.contains("YouTube"), pausesThroughMacOS(browser) { title = heard }
            guard let title = title else { return nil }
            lastTitle[browser.id] = title
            return true
        }
        let tab = YouTubeTab(window: "", index: 0, isFront: false, address: video.address)
        defer {
            lastTab[browser.id] = YouTubeTab(window: "", index: 0, isFront: false, address: background.floating?.address ?? video.address)
            lastTitle[browser.id] = nil
        }
        if event == .playPause { return background.toggleFloatingVideo() ? true : nil }
        let key = BrowserScripts.character(event, isMusic: tab.isMusic, restarts: tab.isSingleVideo)
        guard event == .next, !tab.isMusic else { return background.typeIntoFloat(key, arrived: nil) }
        return untilNext { background.typeIntoFloat(key) { background.floating?.address != video.address } }
    }

    /// The rest, for a tab that does not float: it is shown inside its window for a moment.
    /// - Returns: nil if it worked
    private func deliverBehind(_ event: MediaKeyEvent, _ tabs: [YouTubeTab], _ browser: Browser, _ pid: pid_t, isLoud: Bool) -> DeliveryProblem? {
        let background = visit?.background ?? world.background(pid)
        // Showing a tab for every step of the volume would flicker, so YouTube Music's own only in front
        if [.volumeUp, .volumeDown].contains(event), !tabs.contains(where: { $0.isFront && $0.isMusic }), world.postKey(event) { return nil }

        guard case .success(let result) = world.run(BrowserScripts.titles(tabs, of: browser), browser.name) else { return .notAnswering(browser.name) }
        let lines = (result.stringValue ?? "").components(separatedBy: "\n").map { $0.components(separatedBy: "\t") }
        guard lines.count >= tabs.count, lines.prefix(tabs.count).allSatisfy({ $0.count == 3 }) else { return .bringToFront(browser.name) }
        let title = (isLoud ? background.audibleTitle : nil) ?? lastTitle[browser.id]
        let tab = zip(tabs, lines).first { $1[0] == title }?.0 ?? shortcutTab(tabs, browser)
        // YouTube itself ignores next and previous from macOS for a single video
        if isLoud, event == .playPause ? pausesThroughMacOS(browser) : tab.isMusic && !event.isVolume && world.postKey(event) {
            lastTab[browser.id] = tab
            return nil
        }

        let line = lines[tabs.firstIndex(of: tab) ?? 0]
        if visit?.window != tab.window || visit?.browser != browser {
            endVisit(now: true)
            visit = Visit(background: background, browser: browser, window: tab.window, wasInPicture: background.isInPictureInPicture)
            background.select(window: tab.window)
        }
        /// Nothing is typed before the browser itself says that YouTube is in front.
        func shown() -> YouTubeTab? {
            guard let address = background.frontAddress, YouTubeTab.isYouTube(address) else { return nil }
            return YouTubeTab(window: tab.window, index: tab.index, isFront: true, address: address)
        }
        var target = tab.isFront ? shown() : nil
        if target == nil {
            visit?.isAway = false // the user went to another tab in between, that one stays
            let before = background.frontAddress
            func show(_ line: [String]) -> Bool { background.showTab(titled: line[0], front: line[2], isShown: { target = shown(); return target != nil }) }
            /// The title changes with the video, maybe just now.
            func newTitle() -> [String]? {
                guard case .success(let result) = world.run(BrowserScripts.titles([tab], of: browser), browser.name) else { return nil }
                let now = (result.stringValue ?? "").components(separatedBy: "\n")[0].components(separatedBy: "\t")
                return now.count == 3 && now[0] != line[0] ? now : nil
            }
            guard show(line) || newTitle().map(show) ?? false else {
                // Another tab may have opened instead
                if let now = background.frontAddress, now != before { background.goBack() }
                return .bringToFront(browser.name)
            }
            visit?.isAway = true
        }
        guard let target = target else { return .bringToFront(browser.name) }
        if visit?.isAway == true {
            // A page takes keys as soon as its player is there
            var looks = 0
            while background.playButton == nil, looks < 20 { looks += 1; world.sleep(0.02) }
            world.sleep(0.05)
        }
        guard type(event, target, background, address: { background.frontAddress }) else { return .failed(browser.name) }
        let now = shown() ?? target
        if now != target { visit?.startsVideo = true }
        lastTab[browser.id] = now
        lastTitle[browser.id] = nil
        return nil
    }

    /// Everything goes back to where it was, unless the next key press already waits.
    private func endVisit(now: Bool = false) {
        guard let open = visit, now || changeWaiting(by: 0) == 0 else { return }
        if open.isAway {
            if open.wasInPicture, open.startsVideo, !now {
                waitForNextVideo(in: open.browser)
                if changeWaiting(by: 0) > 0 { return }
            }
            // Unless the user went to another tab in between
            if open.background.frontAddress.map(YouTubeTab.isYouTube) ?? true { open.background.goBack() }
        }
        open.background.restoreWindows()
        visit = nil
    }

    /// macOS's picture in picture comes back only if the video already plays when its tab is left. The one
    /// before falls silent first. Another key press ends the wait.
    private func waitForNextVideo(in browser: Browser) {
        func wait(_ steps: Int, until isLoud: Bool) {
            var steps = steps
            while steps > 0, audible([browser]).isEmpty == isLoud, changeWaiting(by: 0) == 0 { steps -= 1; world.sleep(0.05) }
        }
        wait(20, until: false)
        wait(50, until: true)
        if changeWaiting(by: 0) == 0 { world.sleep(0.3) }
    }

    /// Types the shortcut and looks whether the page took it, where that can be seen.
    private func type(_ event: MediaKeyEvent, _ tab: YouTubeTab, _ background: BackgroundBrowser, address: () -> String?) -> Bool {
        func changes(_ look: () -> String?, from before: String) -> Bool {
            for _ in 0..<50 {
                world.sleep(0.015)
                if let now = look(), now != before { return true }
            }
            return false
        }
        let key = BrowserScripts.character(event, isMusic: tab.isMusic, restarts: tab.isSingleVideo)
        if event == .next, !tab.isMusic {
            return untilNext { background.type(key) ? changes(address, from: tab.address) : nil } ?? false
        }
        let button = event == .playPause ? background.playButton : nil
        guard background.type(key) else { return false }
        if let button = button {
            if changes({ background.playButton }, from: button) { return true }
            return background.type(key) && changes({ background.playButton }, from: button)
        }
        world.sleep(0.2) // the page reacts
        return true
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
