// Offline checks: `make test`. They never run a script, press a key, play sound or open a window.
// With a folder as argument they also draw the windows into PNG files: `make snapshots`.
import AppKit
import Carbon
import JavaScriptCore
import SwiftUI

var failures = 0, checks = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    checks += 1
    if !ok { failures += 1; print("FAIL line \(line): \(what)") }
}

// MARK: Media keys
func data(_ code: Int, down: Bool, isRepeat: Bool = false) -> MediaKeyPress {
    MediaKeyPress(data1: code << 16 | (down ? 0x0A : 0x0B) << 8 | (isRepeat ? 1 : 0))
}
do {
    let up = 0, mute = 7, play = 16
    var f = MediaKeyFilter()
    var r = f.handle(data(play, down: true)) { false }
    check(r.take && r.command == .playPause, "play is taken")
    r = f.handle(data(play, down: true, isRepeat: true)) { false }
    check(r.take && r.command == nil, "holding play does not toggle again")
    r = f.handle(data(play, down: false)) { false }
    check(r.take && r.command == nil, "release of play is taken")
    check(!f.handle(data(up, down: true)) { true }.take, "volume passes while redirection is off")
    check(!f.handle(data(up, down: false)) { true }.take, "its release too")

    f.redirectsVolume = true
    check(!f.handle(data(up, down: true)) { false }.take, "volume passes without a player")
    check(!f.handle(data(up, down: false)) { true }.take, "its release passes even if a player appeared")
    r = f.handle(data(up, down: true)) { true }
    check(r.take && r.command == .volumeUp, "volume is redirected")
    r = f.handle(data(up, down: true, isRepeat: true)) { false }
    check(r.take && r.command == .volumeUp, "holding volume repeats and stays with us")
    check(f.handle(data(up, down: false)) { false }.take, "its release is taken")
    r = f.handle(data(mute, down: true)) { true }
    check(r.take && r.command == .mute, "mute is redirected")
    r = f.handle(data(mute, down: true, isRepeat: true)) { true }
    check(r.take && r.command == nil, "holding mute does not reach macOS")
    check(!f.handle(data(3, down: true)) { true }.take, "other keys (brightness) pass")
}

// MARK: Auto mode
do {
    let order: [MusicApp] = [.spotify, .appleMusic, .youtube]
    func pick(_ playing: [MusicApp], _ running: [MusicApp], _ last: MusicApp?) -> MusicApp? {
        AutoPolicy.choose(playing: playing, running: running, last: last, priority: order)
    }
    check(pick([.appleMusic], [.spotify, .appleMusic], .spotify) == .appleMusic, "what plays wins over the last target")
    check(pick([], [.spotify, .appleMusic], .appleMusic) == .appleMusic, "play after pause resumes the same app")
    check(pick([], [.spotify, .appleMusic], nil) == .spotify, "nothing plays: the user's order")
    check(pick([.spotify, .appleMusic], [.spotify, .appleMusic], .appleMusic) == .appleMusic, "both play: the last target")
    check(pick([], [.appleMusic], .spotify) == .appleMusic, "the last target was closed or excluded")
    check(pick([], [], .spotify) == nil, "nothing open")
    check(pick([.vox], [.vox], nil) == .vox, "a player missing in the order")
}

// MARK: Shortcut to switch apps
do {
    let installed: Set<MusicApp> = [.auto, .appleMusic, .spotify, .youtube]
    var seen: [MusicApp] = [], app = MusicApp.auto
    for _ in 0..<4 { app = MusicApp.next(after: app) { installed.contains($0) }; seen.append(app) }
    check(seen == [.appleMusic, .spotify, .youtube, .auto], "only installed apps, and back to Auto: \(seen)")
    check(MusicApp.next(after: .vox) { installed.contains($0) } == .youtube, "from an app that was removed")
}

// MARK: Order in the settings
check(MusicApp.merge([.appleMusic, .spotify], into: [.vox, .spotify, .cider, .appleMusic]) == [.vox, .appleMusic, .cider, .spotify],
      "reordering the installed apps leaves the others in place")

// MARK: Sound of a browser (texts as macOS showed them with the real apps)
let chromeBrowser = Browser.all.first { $0.id == "com.google.Chrome" }!, safariBrowser = Browser.all.first { $0.id == "com.apple.Safari" }!
let searchBrowser = Browser.all.first { $0.id == "com.officecommun.search" }!
func asserts(_ pid: pid_t, _ name: String) -> [AudioActivity.Assertion] { [.init(pid: pid, name: name)] }
let safariPlays = "app<application.com.apple.Safari.208363.209029(501)>180-39804-1234869:WebKit Media Playback"
check(AudioActivity.isPlaying(chromeBrowser, pid: 7, in: asserts(7, "Playing audio")), "Chrome with sound")
check(!AudioActivity.isPlaying(chromeBrowser, pid: 7, in: asserts(7, "Video Wake Lock")), "Chrome with a silent video")
check(!AudioActivity.isPlaying(chromeBrowser, pid: 7, in: asserts(8, "Playing audio")), "another app with sound")
check(AudioActivity.isPlaying(safariBrowser, pid: 7, in: asserts(180, safariPlays)), "Safari with sound")
check(!AudioActivity.isPlaying(searchBrowser, pid: 7, in: asserts(180, safariPlays)), "Safari is not Search, though both use WebKit")
let elementPlays = "com.apple.WebCore: HTMLMediaElement playback"
check(AudioActivity.isPlaying(searchBrowser, pid: 7, in: asserts(7, elementPlays)), "Search with a playing video")
check(!AudioActivity.isPlaying(searchBrowser, pid: 7, in: asserts(8, elementPlays)), "a video in another app is not Search")
check(!AudioActivity.isPlaying(chromeBrowser, pid: 7, in: asserts(180, safariPlays)), "nor Chrome")

// MARK: Shortcut
check(ShortcutRecorder.format(kVK_LeftArrow, ShortcutRecorder.carbon([.command, .control])) == "⌃⌘←", "modifiers in Apple's order")

// MARK: Preferences (this test app has its own domain)
do {
    let p = Preferences.shared, d = UserDefaults.standard
    p.registerDefaults()
    d.set("keep", forKey: "SULastCheckTime")
    p.volumeStep = 11; p.selectedApp = .vox; p.autoPriority = ["com.apple.Music", "gone.app"]
    check(MusicApp.effectivePriority.first == .appleMusic, "saved order first")
    check(Set(MusicApp.effectivePriority) == Set(MusicApp.selectablePlayers), "order is complete")
    let before = p.resetToDefaults()
    check(p.volumeStep == 5 && p.selectedApp == .auto && p.autoPriority.isEmpty, "reset")
    check(d.string(forKey: "SULastCheckTime") == "keep", "reset leaves Sparkle's settings alone")
    p.restore(before)
    check(p.volumeStep == 11 && p.selectedApp == .vox, "a reset can be undone")
    p.resetToDefaults()
    d.removeObject(forKey: "SULastCheckTime")
}

// MARK: Scripts (compiled only)
func compiles(_ source: String, _ what: String) {
    var error: NSDictionary?
    let ok = NSAppleScript(source: source)?.compileAndReturnError(&error) ?? false
    check(ok, "\(what): \(error?[NSAppleScript.errorMessage] ?? "")\n\(source)")
}
for s in PlayerScript.all {
    let all = [s.toggle, s.play, s.next, s.previous, s.changeVolume(by: 5), s.changeVolume(by: -5), s.toggleMute(restoring: 20),
               "return (\(s.playing))", "if \(s.playing) then pause", "if not (\(s.playing)) then\n\(s.play)\nend if"]
    guard s.app.isInstalled else { print("not installed, scripts not checked: \(s.app.rawValue)"); continue }
    for body in all { compiles(s.source(body), s.app.rawValue) }
}
check(BrowserScripts.press("", isMusic: false, pid: 1).contains("mayEscape to true"), "Escape leaves a text field")
check(BrowserScripts.press("", isMusic: true, pid: 1).contains("mayEscape to false"), "Escape would open the queue of YouTube Music")
func video(_ address: String) -> YouTubeTab { YouTubeTab(window: "1", index: 1, isFront: true, address: address) }
check(video("https://www.youtube.com/watch?v=x").isSingleVideo && !video("https://www.youtube.com/watch?v=x&list=y").isSingleVideo
    && !video("https://www.youtube.com/").isSingleVideo, "single video or playlist")
check(BrowserScripts.key(.previous, isMusic: false, restarts: true).contains("\"0\""), "previous starts a single video again")
check(BrowserScripts.key(.previous, isMusic: false).contains("\"P\"") && BrowserScripts.key(.previous, isMusic: true, restarts: true).contains("\"P\""), "else the one before")
check(PlayerScript.quietVolume <= 20, "unmuting never jumps to a loud level")
for b in Browser.all where b.isInstalled {
    if let source = BrowserScripts.tabs(b) { compiles(source, "\(b.name) tabs") }
    let tab = YouTubeTab(window: "12", index: 3, isFront: true, address: "https://www.youtube.com/watch?v=x")
    if let source = BrowserScripts.reveal(tab, of: b) { compiles(source, "\(b.name) reveal") }
    if b.kind == .readOnly { compiles(BrowserScripts.titles([tab, tab], of: b), "\(b.name) titles") }
    if b.allowsJavaScript, let source = BrowserScripts.restore("2", window: "12", of: b) { compiles(source, "\(b.name) restore") }
    for event in [MediaKeyEvent.playPause, .next, .previous, .volumeUp, .volumeDown, .mute] {
        if let source = BrowserScripts.javaScript(YouTubeJavaScript.action(event, step: 5), in: tab, of: b) { compiles(source, "\(b.name) JavaScript") }
    }
    print("scripts checked: \(b.name)")
}
for event in [MediaKeyEvent.playPause, .next, .previous, .volumeUp, .volumeDown, .mute] {
    for music in [true, false] {
        compiles(BrowserScripts.press(BrowserScripts.key(event, isMusic: music), isMusic: music, pid: 1), "shortcut")
    }
}
compiles(BrowserScripts.frontTitle(pid: 1), "window title")

// MARK: YouTube's page (its JavaScript runs in a small copy of the page)
do {
    func page(_ setup: String) -> JSContext {
        let js = JSContext()!
        js.evaluateScript("""
        var v={paused:true,ended:false,currentTime:0,volume:0.5,muted:false,play:function(){this.paused=false},pause:function(){this.paused=true}};
        var clicked='',music=false,playlist=false,hasVideo=true;
        function b(n,shown){return {offsetParent:shown?{}:null,click:function(){clicked=n}}}
        var document={querySelector:function(q){
          if(q.indexOf('video')==0)return hasVideo?v:null;
          if(q=='ytmusic-player-bar .next-button')return music?b('music next',true):null;
          if(q=='ytmusic-player-bar .previous-button')return music?b('music previous',true):null;
          if(q=='.ytp-next-button')return hasVideo?b('next',true):null;
          if(q=='.ytp-prev-button')return hasVideo?b('previous',playlist):null;
          return null}};
        \(setup)
        """)
        return js
    }
    func run(_ js: JSContext, _ event: MediaKeyEvent) -> String { js.evaluateScript(YouTubeJavaScript.action(event, step: 5)).toString() }
    func state(_ js: JSContext) -> String { js.evaluateScript(YouTubeJavaScript.state).toString() }

    var js = page("")
    check(state(js) == "ready", "a fresh video")
    check(run(js, .playPause) == "ok" && state(js) == "playing", "play")
    js.evaluateScript("v.currentTime=40")
    check(run(js, .playPause) == "ok" && state(js) == "started", "pause")
    check(run(js, .next) == "ok" && js.evaluateScript("clicked").toString() == "next", "next")
    check(run(js, .previous) == "ok" && js.evaluateScript("clicked+v.currentTime").toString() == "next0", "previous without a playlist starts again")
    js = page("playlist=true")
    check(run(js, .previous) == "ok" && js.evaluateScript("clicked").toString() == "previous", "previous in a playlist")
    js = page("music=true")
    check(run(js, .next) == "ok" && js.evaluateScript("clicked").toString() == "music next", "next on YouTube Music")
    check(run(js, .previous) == "ok" && js.evaluateScript("clicked").toString() == "music previous", "previous on YouTube Music")
    js = page("v.volume=0.98")
    check(run(js, .volumeUp) == "ok" && js.evaluateScript("v.volume").toDouble() == 1, "volume stops at 100 %")
    js = page("v.volume=1;v.muted=true")
    check(run(js, .volumeUp) == "ok" && js.evaluateScript("v.volume").toDouble() == 0.2 && !js.evaluateScript("v.muted").toBool(), "from mute it starts quietly")
    js = page("hasVideo=false")
    check(state(js) == "none" && run(js, .playPause) == "missing" && run(js, .next) == "missing", "a page without a video")
    check(js.exception == nil, "no JavaScript error")
}

// MARK: Which tab
do {
    let text = "12\t1\tfalse\thttps://www.youtube.com/watch?v=a\n12\t4\ttrue\thttps://www.google.com/search?q=youtube.com\n9\t2\tfalse\thttps://music.youtube.com/\n"
    let tabs = YouTubeTab.parse(text)
    check(tabs.count == 2 && tabs[1].isMusic && tabs[0].window == "12", "only real YouTube addresses: \(tabs.count)")
    func tab(_ i: Int, _ s: YouTubeTab.State, front: Bool = false) -> YouTubeTab {
        YouTubeTab(window: "1", index: i, isFront: front, address: "https://www.youtube.com/", state: s)
    }
    check(YouTubeTab.choose([tab(1, .started, front: true), tab(2, .playing)], last: tab(1, .started))?.index == 2, "the tab that plays")
    check(YouTubeTab.choose([tab(1, .started), tab(2, .started)], last: tab(2, .playing))?.index == 2, "after a pause the same one")
    check(YouTubeTab.choose([tab(1, .ready), tab(2, .started)], last: nil)?.index == 2, "a started one before a fresh one")
    check(YouTubeTab.choose([tab(1, .ready), tab(2, .ready, front: true)], last: nil)?.index == 2, "the one in front")
    check(YouTubeTab.choose([tab(1, .none)], last: nil) == nil, "no video anywhere")
}

// MARK: Where a command goes (a simulated browser world, nothing leaves the test)
do {
    let chrome = chromeBrowser, safari = safariBrowser, search = searchBrowser
    let firefox = Browser.all.first { $0.id == "org.mozilla.firefox" }!
    final class Fake: BackgroundBrowser {
        /// Search: what floats, which tab is heard, whether its tab finder works, whether a text field has the
        /// cursor, how many keys the page loses
        var floating: FloatingVideo?, audibleTitle: String?, finds = true, inText = false, lost = 0
        var shown = false, button = 0, skipped = false
        var playButton: String? { "state \(button)" }
        func toggleFloatingVideo() -> Bool { log.append("float"); return true }
        /// macOS paused the browser, or gave the key to another player
        var silent = false, otherPlayer = false
        var speaker = false, player: String?, isInPictureInPicture = false
        func pressPictureInPicture(pause: Bool) -> Bool { log.append(pause ? "picture pause" : "picture play"); return true }
        func toggleSidebarPlayer(pausesOnly: Bool) -> String? { if player != nil { log.append("sidebar") }; return player }
        func toggleTabSound() -> Bool { if speaker { log.append("speaker") }; return speaker }
        func typeIntoFloat(_ character: String, arrived: (() -> Bool)?) -> Bool? {
            log.append("float \(character)")
            if lost > 0 { lost -= 1 } else if character == "N" { floating = FloatingVideo(address: "https://www.youtube.com/watch?v=next", isPlaying: true) }
            return arrived?() ?? true
        }
        var reallyInFront: String?
        var frontAddress: String? {
            if let other = reallyInFront { return other }
            guard shown || tabs["Search"]?.contains("\ttrue\t") == true else { return "https://mail.example/" }
            return (tabs["Search"] ?? "").components(separatedBy: "\n")[0].components(separatedBy: "\t")[3] + (skipped ? "-next" : "")
        }
        func select(window: String) { log.append("window \(window)") }
        func showTab(titled title: String, front: String, isShown: () -> Bool) -> Bool {
            log.append("find \(title)"); shown = finds; return isShown()
        }
        func type(_ character: String) -> Bool {
            if inText { return false }
            log.append("type \(character)")
            if lost > 0 { lost -= 1 } else { button += 1; skipped = character == "N" }
            return true
        }
        func goBack() { log.append("back"); shown = false }
        func restoreWindows() { log.append("windows"); skipped = false }
        var browsers: [Browser] = [], loud: [Browser] = [], tabs: [String: String] = [:], title = ""
        var states: [Int: String] = [:], javaScript = true, permission = Permissions.Automation.allowed, systemEvents = Permissions.Automation.allowed
        var log: [String] = []
        func text(_ s: String) -> Result<NSAppleEventDescriptor, ScriptError> { .success(NSAppleEventDescriptor(string: s)) }
        var world: YouTubeController.World {
            var w = YouTubeController.World()
            w.browsers = { self.browsers }; w.pid = { pid_t($0.name.count) }; w.step = { 5 }
            w.background = { _ in self }; w.sleep = { _ in }
            w.assertions = { (self.silent ? [] : self.loud).map { .init(pid: pid_t($0.name.count), name: $0.usesWebKit ? "app<application.\($0.id).1.2(501)>1:WebKit Media Playback" : "Playing audio") } }
            w.permission = { $0 == "com.apple.systemevents" ? self.systemEvents : self.permission }
            w.postKey = {
                guard SystemMediaKey.code(for: $0) != nil else { return false }
                self.log.append("macOS"); self.silent = $0 == .playPause && !self.otherPlayer
                return true
            }
            w.run = { source, label in
                if label.hasSuffix(" JavaScript") {
                    guard self.javaScript else { return .failure(ScriptError(code: 12, message: "off")) }
                    let index = Int(source.components(separatedBy: "tab ")[1].prefix { $0.isNumber })!
                    if source.contains("'none'") { return self.text(self.states[index] ?? "none") }
                    self.log.append("js \(index)"); return self.text("ok")
                }
                if source.contains("keystroke") || source.contains("key code") { self.log.append("shortcut"); return .success(NSAppleEventDescriptor(boolean: true)) }
                if source.contains("set oldTab") { self.log.append("show"); return self.text("4") }
                if source.contains("to 4") || source.contains("tab 4 of") { self.log.append("back"); return self.text("") }
                if source.contains("name of current tab") { // the title of each tab is "title <its place>"
                    let places = source.components(separatedBy: "(name of tab ").dropFirst().map { $0.prefix { $0.isNumber } }
                    return self.text(places.map { "title \($0)\thttps://mail.example/\tSome mail\n" }.joined())
                }
                if source.contains("name of window 1") { return self.text(self.title) }
                let tabs = self.tabs[label] ?? ""
                let now = self.shown ? tabs.replacingOccurrences(of: "\tfalse\t", with: "\ttrue\t") : tabs
                return self.text(now)
            }
            return w
        }
        func go(_ event: MediaKeyEvent = .playPause) -> DeliveryProblem? { log = []; silent = false; return YouTubeController(world: world).deliver(event) }
    }
    let two = "1\t1\ttrue\thttps://www.youtube.com/a\n1\t2\tfalse\thttps://www.youtube.com/b\n"
    let behind = "1\t2\tfalse\thttps://www.youtube.com/b\n"

    var f = Fake(); f.browsers = [chrome]; f.tabs = ["Google Chrome": two]; f.states = [1: "started", 2: "playing"]
    check(f.go() == nil && f.log == ["js 2"], "JavaScript goes to the tab that plays: \(f.log)")
    f.javaScript = false
    check(f.go() == nil && f.log == ["shortcut"], "no JavaScript, tab in front: the site's shortcut \(f.log)")
    f.tabs = ["Google Chrome": behind]
    check(f.go() == nil && f.log == ["show", "shortcut", "back"], "tab behind: shown for a moment \(f.log)")
    f.loud = [chrome]
    check(f.go(.next) == nil && !f.log.contains("macOS"), "Chrome never through macOS, an open Spotify would get the key")

    f = Fake(); f.browsers = [safari]; f.tabs = ["Safari": behind]; f.javaScript = false; f.loud = [safari]
    check(f.go() == nil && f.log == ["macOS"], "Safari while heard: macOS takes the key")
    check(f.go(.volumeUp) == nil && f.log == ["macOS"], "volume without JavaScript: the Mac's, the arrow keys would scroll")
    check(f.go(.mute) == nil && f.log == ["show", "shortcut", "back"], "mute has a shortcut")
    f.tabs = ["Safari": "1\t1\ttrue\thttps://music.youtube.com/watch\n"]
    check(f.go(.volumeUp) == nil && f.log == ["shortcut"], "YouTube Music has one for the volume too")
    f.tabs = ["Safari": behind]
    f.loud = []
    check(f.go() == nil && f.log == ["show", "shortcut", "back"], "Safari after a pause: not through macOS \(f.log)")

    f = Fake(); f.browsers = [search]; f.tabs = ["Search": behind]
    let found = ["window 1", "find title 2"], after = ["back", "windows"]
    check(f.go() == nil && f.log == found + ["type k"] + after, "Search, paused, in a tab behind: shown inside its window \(f.log)")
    f.lost = 1
    check(f.go() == nil && f.log == found + ["type k", "type k"] + after, "the page lost the key: once more \(f.log)")
    f.lost = 2
    check(f.go() == .failed("Search") && f.log.suffix(2) == after, "lost twice: says so, never claims it worked")
    f.lost = 1
    check(f.go(.next) == .failed("Search") && f.log == found + ["type N"] + after, "next is not tried twice, that could skip two \(f.log)")
    do { // the same controller, two presses in a row
        f.lost = 0; f.log = []
        let quick = YouTubeController(world: f.world)
        check(quick.deliver(.next) == nil, "next")
        f.lost = 2; f.log = []
        check(quick.deliver(.next) == nil && f.log == found + ["type N", "type N", "type N"] + after, "right after another next, YouTube ignores it while it loads: until it arrives \(f.log)")
    }
    f.lost = 0; f.finds = false
    check(f.go() == .bringToFront("Search") && f.log == found + ["windows"], "the tab does not appear: types nothing, says what helps \(f.log)")
    f.tabs = ["Search": "1\t2\ttrue\thttps://www.youtube.com/b\n"]; f.reallyInFront = "https://mail.example/"
    check(f.go() == .bringToFront("Search") && !f.log.contains { $0.hasPrefix("type") }, "another page is in front after all: types nothing into it \(f.log)")
    f.reallyInFront = nil; f.tabs = ["Search": behind]
    f.finds = true; f.inText = true
    check(f.go() == .failed("Search") && f.log.suffix(2) == after, "never types into a text field, the tab from before still comes back")
    f.inText = false; f.floating = FloatingVideo(address: "https://www.youtube.com/b", isPlaying: false)
    check(f.go() == nil && f.log == ["float"], "floating: its own button, also long after a pause")
    f.systemEvents = .denied
    check(f.go(.next) == nil && f.log == ["float N"], "floating: next goes straight into the video, without System Events \(f.log)")
    f.lost = 1; f.floating = FloatingVideo(address: "https://www.youtube.com/b", isPlaying: true)
    check(f.go(.next) == .failed("Search") && f.log == ["float N"], "floating: a lost next is reported and not repeated \(f.log)")
    f.tabs = ["Search": "1\t2\tfalse\thttps://www.youtube.com/watch?v=x\n"]; f.floating = FloatingVideo(address: "https://www.youtube.com/watch?v=x", isPlaying: true)
    check(f.go(.previous) == nil && f.log == ["float 0"], "a single video starts again")
    check(f.go(.mute) == nil && f.log == ["float m"], "mute: in the floating video")
    f.speaker = true
    check(f.go(.mute) == nil && f.log == ["speaker"], "mute: the speaker of the tab, if it is there")
    f.speaker = false
    f.floating = nil

    f.tabs = ["Search": behind]; f.loud = [search]
    check(f.go() == nil && f.log == ["macOS"], "heard: through macOS")
    check(f.go(.next) == nil && f.log == found + ["type N"] + after, "next: YouTube ignores it from macOS")
    f.tabs = ["Search": two]
    check(f.go(.next) == nil && f.log == ["window 1", "type N", "windows"], "next with YouTube in front: its shortcut, Search stays behind")
    f.audibleTitle = "title 2"
    check(f.go(.next) == nil && f.log == found + ["type N"] + after, "the tab that is heard, not the one in front \(f.log)")
    f.audibleTitle = "A song - YouTube"; f.loud = [search]; f.permission = .denied
    check(f.go() == nil && f.log == ["macOS"], "heard: pauses at once, without a look at the tabs")
    f.otherPlayer = true; f.permission = .allowed; f.audibleTitle = "title 2"
    check(f.go() == nil && f.log == ["macOS"] + found + ["type k"] + after, "macOS gave the key to another player: the site's shortcut, macOS not twice \(f.log)")
    f.otherPlayer = false; f.permission = .denied; f.audibleTitle = "A song - YouTube"
    f.isInPictureInPicture = true
    check(f.go() == nil && f.log == ["picture pause"], "in the picture in picture of macOS: its own button")
    f.audibleTitle = "A film - Another site"; f.permission = .allowed
    check(f.go() == nil && !f.log.contains("picture pause"), "never another site's video in there \(f.log)")
    f.isInPictureInPicture = false; f.audibleTitle = "A song - YouTube"; f.permission = .denied
    f.player = "title 2"
    check(f.go() == nil && f.log == ["sidebar"], "the player in the sidebar, before macOS could give the key to another app")
    f.loud = []
    check(f.go() == nil && f.log == ["sidebar"], "and it starts again, long after the pause")
    f.player = nil; f.loud = [search]; f.permission = .allowed; f.audibleTitle = "title 2"
    f.floating = FloatingVideo(address: "https://www.youtube.com/a", isPlaying: false)
    check(f.go() == nil && f.log == ["macOS"], "another tab is heard: a paused video that floats stays paused")
    f.floating = nil; f.audibleTitle = nil
    f.tabs = ["Search": "7\t2\ttrue\thttps://www.youtube.com/b\n"]
    check(f.go(.next) == nil && f.log == ["window 7", "type N", "windows"], "in the window that has YouTube")
    f.tabs = ["Search": "1\t2\tfalse\thttps://music.youtube.com/watch\n"]
    check(f.go(.next) == nil && f.log == ["macOS"], "YouTube Music takes next from macOS")
    check(f.go(.volumeUp) == nil && f.log == ["macOS"], "the volume never shows a tab")
    f.tabs = ["Search": "1\t2\ttrue\thttps://music.youtube.com/watch\n"]
    check(f.go(.volumeUp) == nil && f.log.contains("type ="), "its own volume, if it is in front")

    f = Fake(); f.browsers = [firefox]; f.title = "Some mail"
    check(f.go() == .noYouTube && f.log.isEmpty, "Firefox with another page in front: types nothing")
    f.title = "A song - YouTube"
    check(f.go() == nil && f.log == ["shortcut"], "Firefox with YouTube in front")

    f = Fake(); f.browsers = [chrome, safari]; f.tabs = ["Safari": two]; f.states = [1: "playing"]
    check(f.go() == nil && f.log == ["js 1"], "the browser that has YouTube, not the first one")
    f = Fake(); f.browsers = [chrome]; f.permission = .denied
    check(f.go() == .notAllowed("Google Chrome") && f.log.isEmpty, "missing permission is reported")
    f.permission = .notAsked
    check(f.go() == .notAllowed("Google Chrome") && f.log.isEmpty, "not yet allowed counts as not arrived")
    f = Fake(); f.browsers = [chrome]; f.tabs = ["Google Chrome": two]; f.javaScript = false; f.systemEvents = .notAsked
    check(f.go() == .notAllowed("System Events") && f.log.isEmpty, "no shortcut without System Events")
    f = Fake(); f.browsers = [chrome]
    check(f.go() == .noYouTube && f.log.isEmpty, "no YouTube tab: nothing is sent, so Music never opens")
}

// MARK: An open question of macOS must not hold up the keys
do {
    let answer = DispatchSemaphore(value: 0)
    var looks: [String] = []
    let gate = AutomationGate { id, mayPrompt in
        DispatchQueue.main.sync { looks.append("\(id) \(mayPrompt)") }
        if id == "blocked" { answer.wait() } // macOS shows a question about something else
        return mayPrompt || id == "known" ? .allowed : .notAsked
    }
    func timed(_ id: String) -> (Permissions.Automation, TimeInterval) {
        var state = Permissions.Automation.denied
        let start = Date(), done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { state = gate.state(of: id); done.signal() }
        while done.wait(timeout: .now()) != .success { RunLoop.main.run(until: Date() + 0.01) }
        return (state, Date().timeIntervalSince(start))
    }
    check(timed("known").0 == .allowed, "allowed")
    let first = timed("blocked"), second = timed("blocked")
    check(first.0 == .notAsked && first.1 < 1, "waits only a moment: \(first.1)")
    check(second.0 == .notAsked && second.1 < 0.2, "then not at all: \(second.1)")
    check(timed("known").1 < 0.2, "others are not affected")
    answer.signal(); RunLoop.main.run(until: Date() + 0.3)
    check(timed("new").0 == .notAsked, "never asked: macOS asks beside it")
    RunLoop.main.run(until: Date() + 0.3)
    check(timed("new").0 == .allowed && looks.filter { $0 == "new true" }.count == 1, "asked once, the answer counts at once")
}

// MARK: A key handed to macOS
if let event = SystemMediaKey.make(16, down: true), let back = NSEvent(cgEvent: event) {
    let press = MediaKeyPress(data1: back.data1)
    check(SystemMediaKey.isOurs(event) && press.event == .playPause && press.isDown, "is marked and reads as play")
} else { check(false, "media key event") }

// MARK: Key names
do {
    func layout(_ id: String) -> Data? {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource], let source = list.first,
              let p = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        return Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
    }
    if let de = layout("com.apple.keylayout.German"), let us = layout("com.apple.keylayout.US") {
        check(KeyName.name(6, layout: de) == "Y" && KeyName.name(6, layout: us) == "Z", "key 6 on German and US keyboards")
    } else { print("keyboard layouts not available, not checked") }
    check(KeyName.of(kVK_LeftArrow) == "←", "arrow keys have a name")
}

// MARK: Pictures of the windows
// Behind all other windows, without taking the keyboard.
if CommandLine.arguments.count > 1, let folder = CommandLine.arguments.last {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    func capture(_ window: NSWindow, _ name: String) {
        window.orderBack(nil)
        RunLoop.main.run(until: Date() + 0.8)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-o", "-x", "-l\(window.windowNumber)", "\(folder)/\(name).png"]
        try? p.run()
        p.waitUntilExit()
    }
    let bar = StatusBarController {}, menu = bar.menu
    for listening in [true, false] {
        AppStatus.shared.isListening = listening
        bar.menuNeedsUpdate(menu)
        print("menu:", menu.items.map { $0.isSeparatorItem ? "---" : ($0.state == .on ? "✓ " : "") + $0.title }.joined(separator: " | "))
    }
    bar.setVisible(false)
    for dark in [false, true] {
        app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let look = dark ? "dark" : "light"
        AppStatus.shared.isListening = !dark
        AppStatus.shared.autoTarget = .spotify
        let settings = SettingsWindowController.shared
        for page in SettingsPage.allCases {
            settings.show(page, front: false)
            settings.window?.setContentSize(NSSize(width: 740, height: 620))
            if let window = settings.window { capture(window, "settings-\(page.rawValue)-\(look)") }
        }
        let host = NSHostingController(rootView: WelcomeView(status: .shared) {})
        let welcome = NSWindow(contentViewController: host)
        welcome.styleMask = [.titled, .closable, .fullSizeContentView]
        welcome.titlebarAppearsTransparent = true
        welcome.titleVisibility = .hidden
        capture(welcome, "welcome-\(look)")
        welcome.orderOut(nil)
    }
}

print("\(checks) checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
