import AppKit

/// A browser and how it can be controlled.
struct Browser: Equatable {
    enum Kind {
        /// AppleScript words of Safari and of Chrome. Both run JavaScript if the user allows it.
        case safari, chromium
        /// Tabs like Safari's, but they can only be read. Controlled through `BackgroundBrowser`.
        case readOnly
        /// No AppleScript at all, only window titles are visible.
        case firefox
    }
    let id: String, name: String, kind: Kind
    /// Plays through WebKit's shared process instead of one of its own.
    var usesWebKit = false

    static let all: [Browser] = [
        Browser(id: "com.google.Chrome", name: "Google Chrome", kind: .chromium),
        Browser(id: "com.apple.Safari", name: "Safari", kind: .safari, usesWebKit: true),
        Browser(id: "com.microsoft.edgemac", name: "Microsoft Edge", kind: .chromium),
        Browser(id: "company.thebrowser.Browser", name: "Arc", kind: .chromium),
        Browser(id: "company.thebrowser.dia", name: "Dia", kind: .chromium),
        Browser(id: "com.brave.Browser", name: "Brave Browser", kind: .chromium),
        Browser(id: "com.vivaldi.Vivaldi", name: "Vivaldi", kind: .chromium),
        Browser(id: "com.operasoftware.Opera", name: "Opera", kind: .chromium),
        Browser(id: "org.chromium.Chromium", name: "Chromium", kind: .chromium),
        Browser(id: "com.kagi.kagimacOS", name: "Orion", kind: .safari, usesWebKit: true),
        Browser(id: "com.officecommun.search", name: "Search", kind: .readOnly, usesWebKit: true),
        Browser(id: "org.mozilla.firefox", name: "Firefox", kind: .firefox),
        Browser(id: "app.zen-browser.zen", name: "Zen", kind: .firefox),
        Browser(id: "org.waterfox.waterfox", name: "Waterfox", kind: .firefox),
    ]

    var runningApp: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).first { !$0.isTerminated }
    }
    var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil }
    var allowsJavaScript: Bool { kind == .safari || kind == .chromium }
}

/// A YouTube tab as the browser describes it.
struct YouTubeTab: Equatable {
    enum State: String { case playing, started, ready, none }
    let window: String, index: Int, isFront: Bool, address: String
    var state: State = .none
    var isMusic: Bool { address.contains("music.youtube.com") }
    /// A video on its own. False if the address is unknown.
    var isSingleVideo: Bool { address.contains("/watch?") && !address.contains("list=") }

    /// Reads the lines of `BrowserScripts.tabs`: window, tab, in front, address.
    static func parse(_ text: String) -> [YouTubeTab] {
        text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 4, let index = Int(parts[1]), isYouTube(parts[3]) else { return nil }
            return YouTubeTab(window: parts[0], index: index, isFront: parts[2] == "true", address: parts[3])
        }
    }

    /// youtube.com and its subdomains, not an address that only mentions it (a search, a login page).
    static func isYouTube(_ address: String) -> Bool {
        guard let host = URLComponents(string: address)?.host?.lowercased() else { return false }
        return host == "youtube.com" || host.hasSuffix(".youtube.com")
    }

    /// The tab that plays, else the one we controlled last, else one that was started, else the one in front.
    static func choose(_ tabs: [YouTubeTab], last: YouTubeTab?) -> YouTubeTab? {
        let withVideo = tabs.filter { $0.state != .none }
        return withVideo.first { $0.state == .playing }
            ?? withVideo.first { $0.window == last?.window && $0.index == last?.index && $0.state != .ready }
            ?? withVideo.first { $0.state == .started }
            ?? withVideo.first(where: \.isFront)
            ?? withVideo.first
    }
}

/// JavaScript for YouTube and YouTube Music. Every action answers "ok" or "missing". Only single
/// quotes, the code goes into an AppleScript text.
enum YouTubeJavaScript {
    private static func onVideo(_ body: String) -> String {
        "(function(){var v=document.querySelector('video.html5-main-video')||document.querySelector('video');"
            + "if(!v)return 'missing';\(body)return 'ok'})()"
    }

    static let state = "(function(){var v=document.querySelector('video.html5-main-video')||document.querySelector('video');"
        + "return !v?'none':(!v.paused&&!v.ended)?'playing':v.currentTime>0?'started':'ready'})()"

    static func action(_ event: MediaKeyEvent, step: Int) -> String {
        let change = Double(step) / 100
        switch event {
        case .playPause: return onVideo("if(v.paused||v.ended){v.play()}else{v.pause()}")
        case .volumeUp: return onVideo("if(v.muted){v.volume=Math.min(0.2,v.volume);v.muted=false}" // quiet, no sudden jump
                + "else{v.volume=Math.min(1,v.volume+\(change))}")
        case .volumeDown: return onVideo("v.volume=Math.max(0,v.volume-\(change));")
        case .mute: return onVideo("v.muted=!v.muted;")
        case .next:
            return "(function(){var b=document.querySelector('ytmusic-player-bar .next-button')||document.querySelector('.ytp-next-button');"
                + "if(!b)return 'missing';b.click();return 'ok'})()"
        case .previous:
            // YouTube shows its button only in playlists, otherwise start the video again
            return onVideo("var b=document.querySelector('ytmusic-player-bar .previous-button');"
                + "if(!b){b=document.querySelector('.ytp-prev-button');if(b&&!b.offsetParent)b=null}"
                + "if(b){b.click()}else{v.currentTime=0}")
        }
    }
}

enum BrowserScripts {
    /// One line per tab with YouTube in its address: window, tab, in front, address.
    /// nil for browsers without AppleScript. All addresses of a window in one question, asking tab
    /// by tab takes seconds with many tabs.
    static func tabs(_ browser: Browser) -> String? {
        let front: String
        switch browser.kind {
        case .firefox: return nil
        case .chromium: front = "(n is 1) and (i is (active tab index of w))"
        case .safari: front = "(n is 1) and (i is (index of current tab of w))"
        // In its own window, that is enough there
        case .readOnly: front = "(a is ((URL of current tab of w) as text))"
        }
        return """
        set found to ""
        with timeout of 2 seconds
            tell application id "\(browser.id)"
                set n to 0
                repeat with w in windows
                    set n to n + 1
                    set addresses to {}
                    try
                        set addresses to URL of tabs of w
                    end try
                    repeat with i from 1 to count of addresses
                        set a to (item i of addresses) as text
                        if a contains "youtube.com" then
                            set isFront to false
                            try
                                set isFront to \(front)
                            end try
                            set found to found & (id of w) & (character id 9) & i & (character id 9) & isFront & (character id 9) & a & linefeed
                        end if
                    end repeat
                end repeat
            end tell
        end timeout
        return found
        """
    }

    /// Brings a tab to the front of its browser. Returns the tab that was in front there, or "no".
    static func reveal(_ tab: YouTubeTab, of browser: Browser) -> String? {
        let get: String, set: String, address: String
        switch browser.kind {
        case .chromium:
            get = "active tab index of w"; set = "set active tab index of w to \(tab.index)"; address = "URL of active tab of window 1"
        case .safari:
            get = "index of current tab of w"; set = "set current tab of w to tab \(tab.index) of w"; address = "URL of current tab of window 1"
        case .readOnly, .firefox: return nil
        }
        return """
        with timeout of 3 seconds
            tell application id "\(browser.id)"
                set w to window id \(tab.window)
                set oldTab to \(get)
                \(set)
                set index of w to 1
                if ((\(address)) as text) does not contain "youtube.com" then return "no"
                return oldTab as text
            end tell
        end timeout
        """
    }

    /// Shows the tab again that was in front before `reveal`.
    static func restore(_ oldTab: String, window: String, of browser: Browser) -> String? {
        guard Int(oldTab) != nil else { return nil }
        let set = browser.kind == .chromium ? "set active tab index of w to \(oldTab)" : "set current tab of w to tab \(oldTab) of w"
        return """
        with timeout of 3 seconds
            tell application id "\(browser.id)"
                set w to window id \(window)
                \(set)
            end tell
        end timeout
        """
    }

    static func javaScript(_ js: String, in tab: YouTubeTab, of browser: Browser) -> String? {
        let target = "tab \(tab.index) of window id \(tab.window)"
        let run: String
        switch browser.kind {
        case .safari: run = "do JavaScript \"\(js)\" in \(target)"
        case .chromium: run = "execute \(target) javascript \"\(js)\""
        case .readOnly, .firefox: return nil
        }
        return """
        with timeout of 3 seconds
            tell application id "\(browser.id)"
                return (\(run)) as text
            end tell
        end timeout
        """
    }

    /// Presses the site's shortcut in the browser's front window and returns to the app in front.
    /// Only for YouTube in the front tab, otherwise it would be typed into another page.
    static func press(_ key: String, isMusic: Bool, pid: pid_t) -> String {
        // Escape leaves a text field on the page. Not in full screen, which it would end, and not on
        // YouTube Music, where it opens the queue.
        return """
        with timeout of 3 seconds
            tell application "System Events"
                set previousApp to first process whose frontmost is true
                set browserApp to first process whose unix id is \(pid)
                if previousApp is not browserApp then
                    set frontmost of browserApp to true
                    delay 0.15
                end if
                set mayEscape to \(!isMusic)
                try
                    if value of attribute "AXFullScreen" of window 1 of browserApp then set mayEscape to false
                end try
                if not (frontmost of browserApp) then return false
                if mayEscape then
                    key code 53
                    delay 0.05
                end if
                \(key)
                delay 0.08
                if previousApp is not browserApp then set frontmost of previousApp to true
            end tell
        end timeout
        return true
        """
    }

    /// Title of the front window, for browsers that tell nothing else.
    static func frontTitle(pid: pid_t) -> String {
        """
        with timeout of 3 seconds
            tell application "System Events"
                set p to first process whose unix id is \(pid)
                if (count of windows of p) is 0 then return ""
                return name of window 1 of p
            end tell
        end timeout
        """
    }

    /// - restarts: the video is in no playlist. YouTube knows no previous one then, "0" starts it again
    static func character(_ event: MediaKeyEvent, isMusic: Bool, restarts: Bool = false) -> String {
        switch event {
        case .playPause: return isMusic ? ";" : "k" // "k" is "previous" on YouTube Music
        case .next: return "N"
        case .previous: return restarts && !isMusic ? "0" : "P"
        case .mute: return "m"
        case .volumeUp: return "=" // only YouTube Music
        case .volumeDown: return "-"
        }
    }

    static func key(_ event: MediaKeyEvent, isMusic: Bool, restarts: Bool = false) -> String {
        "keystroke \"\(character(event, isMusic: isMusic, restarts: restarts))\""
    }

    /// One line per tab: its title, then address and title of the tab in front in its window.
    static func titles(_ tabs: [YouTubeTab], of browser: Browser) -> String {
        let lines = tabs.map { tab in
            """
                    set a to ""
                    set t to ""
                    try
                        set a to (URL of current tab of window id \(tab.window)) as text
                        set t to (name of current tab of window id \(tab.window)) as text
                    end try
                    set found to found & (name of tab \(tab.index) of window id \(tab.window)) & (character id 9) & a & (character id 9) & t & linefeed
            """
        }
        return """
        set found to ""
        with timeout of 2 seconds
            tell application id "\(browser.id)"
        \(lines.joined(separator: "\n"))
            end tell
        end timeout
        return found
        """
    }
}
