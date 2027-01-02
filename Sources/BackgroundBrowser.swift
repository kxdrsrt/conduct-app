import AppKit

/// Controls YouTube in a browser that lets scripts only read its tabs, from behind: no app and no
/// window comes to the front. Replaced in tests.
protocol BackgroundBrowser: AnyObject {
    /// The YouTube video in the browser's own floating window.
    var floating: FloatingVideo? { get }
    /// The title of the tab that is heard, if the browser shows its list of tabs.
    var audibleTitle: String? { get }
    /// Presses play or pause in the floating window.
    func toggleFloatingVideo() -> Bool
    /// Whether a video of this browser is in the picture in picture of macOS.
    var isInPictureInPicture: Bool { get }
    /// Presses pause, or play, in the picture in picture of macOS.
    func pressPictureInPicture(pause: Bool) -> Bool
    /// Presses play or pause of the small player in the sidebar, which Search shows while a hidden tab does not float.
    /// - pausesOnly: something is heard, so a player that is silent is not meant
    /// - Returns: the title of its tab, nil if there is none with YouTube
    func toggleSidebarPlayer(pausesOnly: Bool) -> String?
    /// Types a shortcut straight into the floating video. Nothing else moves, also while the window is
    /// minimized. Keeps the keyboard there until `arrived`, or for a moment without it.
    /// nil if it could not be typed, false if it did not arrive.
    func typeIntoFloat(_ character: String, arrived: (() -> Bool)?) -> Bool?
    /// Presses the speaker beside the YouTube tab, which silences that tab. False if there is none.
    func toggleTabSound() -> Bool
    /// The address of the page in front in the main window.
    var frontAddress: String? { get }
    /// Makes the window with this ID the one that takes keys and menus, among the browser's own windows.
    /// Opens it if it is minimized, it takes neither then.
    func select(window: String)
    /// Picks an open tab by its title. `front` is the title of the tab in front, to leave again.
    func showTab(titled title: String, front: String, isShown: () -> Bool) -> Bool
    /// What the play button of the page in front says, in whatever language. nil if there is none.
    var playButton: String? { get }
    /// Types one of the site's shortcuts. False while a text field has the cursor.
    func type(_ character: String) -> Bool
    /// Shows the tab again that was in front before.
    func goBack()
    /// Undoes `select`, and minimizes again what was minimized.
    func restoreWindows()
}

struct FloatingVideo: Equatable { let address: String, isPlaying: Bool }

/// Search, through Accessibility, which Conduct has anyway. Everything was tried with Search 1.0.31,
/// see ROADMAP.md. Its menus are only in English. If a later version changes them, each step answers
/// false and the user is told.
final class SearchInBackground: BackgroundBrowser {
    private let app: AXUIElement, pid: pid_t
    private var target: AXUIElement?, mainBefore: AXUIElement?, minimizedBefore: [AXUIElement] = []

    init(pid: pid_t) {
        self.pid = pid
        app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
    }

    var floating: FloatingVideo? {
        guard let (_, address, buttons) = float else { return nil }
        return FloatingVideo(address: address, isPlaying: buttons["pause"] != nil)
    }

    var audibleTitle: String? {
        for window in windows {
            // The speaker stands right before the title of its tab
            var afterSpeaker = false
            let title = first(in: window) {
                if text($0, kAXIdentifierAttribute).hasPrefix("speaker.wave") { afterSpeaker = true; return false }
                return afterSpeaker && role($0) == "AXStaticText"
            }
            if let title = title { return text(title, kAXValueAttribute) }
        }
        return nil
    }

    func toggleFloatingVideo() -> Bool { (float?.buttons).flatMap { $0["pause"] ?? $0["play"] }.map(press) ?? false }

    func typeIntoFloat(_ character: String, arrived: (() -> Bool)?) -> Bool? {
        guard let float = float else { return nil }
        let before = element(app, kAXFocusedWindowAttribute)
        func hasKeyboard() -> Bool { element(app, kAXFocusedWindowAttribute).map { CFEqual($0, float.window) } ?? false }
        if !hasKeyboard() { AXUIElementPerformAction(float.window, kAXRaiseAction as CFString) }
        defer { if let before = before, !CFEqual(before, float.window), !isMinimized(before) { set(before, kAXMainAttribute, true) } }
        guard wait(0.3, until: hasKeyboard), type(character) else { return nil }
        if let arrived = arrived { return wait(1, until: arrived) }
        usleep(80_000)
        return true
    }

    /// The window belongs to macOS. Search keeps an empty one of its own for as long as its video is in there.
    private var picture: AXUIElement? {
        guard windows.contains(where: { text($0, kAXSubroleAttribute) == "AXSystemDialog" && children($0).isEmpty }),
              let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.PIPAgent").first else { return nil }
        let element = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 1)
        return (value(element, kAXWindowsAttribute) as? [AXUIElement])?.first { text($0, kAXIdentifierAttribute) == "picture-in-picture" }
    }
    var isInPictureInPicture: Bool { picture != nil }
    func pressPictureInPicture(pause: Bool) -> Bool {
        picture.flatMap { children($0).first { text($0, kAXIdentifierAttribute) == (pause ? "pause" : "play") } }.map(press) ?? false
    }

    func toggleSidebarPlayer(pausesOnly: Bool) -> String? {
        let wanted = pausesOnly ? ["pause.fill"] : ["play.fill", "pause.fill"]
        for window in windows {
            var title = "" // the title stands right before the button
            let button = first(in: window) {
                if role($0) == "AXStaticText" { title = text($0, kAXValueAttribute) }
                return title.contains("YouTube") && role($0) == "AXButton" && wanted.contains(text($0, kAXIdentifierAttribute))
            }
            if let button = button { return press(button) ? title : nil }
        }
        return nil
    }

    func toggleTabSound() -> Bool {
        for window in windows {
            var speaker: AXUIElement?, button: AXUIElement?
            _ = first(in: window) {
                if text($0, kAXIdentifierAttribute).hasPrefix("speaker.") { speaker = $0; return false }
                guard let found = speaker, role($0) == "AXStaticText" else { return false }
                // The speaker stands right before the title of its tab
                if text($0, kAXValueAttribute).contains("YouTube") { button = found; return true }
                speaker = nil
                return false
            }
            if let button = button { return press(button) }
        }
        return false
    }

    var frontAddress: String? {
        guard let window = element(app, kAXMainWindowAttribute), let page = first(in: window, where: { role($0) == "AXWebArea" }) else { return nil }
        return (value(page, "AXURL") as? URL)?.absoluteString
    }

    func select(window: String) {
        let own = windows.filter { text($0, kAXSubroleAttribute) != "AXSystemDialog" }
        minimizedBefore = own.filter(isMinimized)
        mainBefore = own.first { flag($0, kAXMainAttribute) }
        // Scripts and Accessibility share no name for a window, only its place on the screen
        let place = CGWindowID(window).flatMap(Self.frame(of:))
        let fitting = own.filter { place != nil && frame($0) == place }
        target = fitting.count == 1 ? fitting[0] : own.first { text($0, kAXIdentifierAttribute) == "search" }
        if let target = target, isMinimized(target) {
            set(target, kAXMinimizedAttribute, false)
            _ = wait(1) { !isMinimized(target) }
        }
        makeMain(target)
    }

    func restoreWindows() {
        for window in minimizedBefore where !isMinimized(window) { set(window, kAXMinimizedAttribute, true) }
        if let before = mainBefore, !isMinimized(before) { makeMain(before) }
    }

    func showTab(titled title: String, front: String, isShown: () -> Bool) -> Bool {
        guard !title.isEmpty, tabFinder != nil || pressMenu("Search Tabs…"), wait(1, until: { tabFinder != nil }) else { return false }
        if choose(title, at: { $0.contains("youtube.com") }), wait(1, until: isShown) { return true }
        // The finder stays open otherwise. Escape does not reach it from behind
        if tabFinder != nil { _ = choose(front) { _ in true } }
        return false
    }

    var playButton: String? {
        guard let window = element(app, kAXMainWindowAttribute) else { return nil }
        let end = Date() + 0.4 // a page can have thousands of elements
        func look(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            if text(e, "AXDOMIdentifier") == "play-pause-button" || (value(e, "AXDOMClassList") as? [String] ?? []).contains("ytp-play-button") { return e }
            guard depth < 40, Date() < end else { return nil }
            for child in children(e) { if let found = look(child, depth + 1) { return found } }
            return nil
        }
        return look(window, 0).map { text($0, kAXDescriptionAttribute) + text($0, kAXTitleAttribute) }
    }

    func type(_ character: String) -> Bool {
        if let focus = element(app, kAXFocusedUIElementAttribute), ["AXTextField", "AXTextArea", "AXComboBox"].contains(role(focus)) { return false }
        guard let code = Self.keyCodes[character.lowercased()] else { return false }
        return post(code, character)
    }

    func goBack() { _ = pressMenu("Previous Visited Tab") }

    // MARK: Parts of Search

    /// The address and the buttons of the floating window, if YouTube is in it.
    private var float: (window: AXUIElement, address: String, buttons: [String: AXUIElement])? {
        for window in windows where text(window, kAXSubroleAttribute) == "AXSystemDialog" {
            guard let page = first(in: window, where: { role($0) == "AXWebArea" }),
                  let address = (value(page, "AXURL") as? URL)?.absoluteString, YouTubeTab.isYouTube(address) else { continue }
            let buttons = children(window).filter { role($0) == "AXButton" }.map { (text($0, kAXDescriptionAttribute), $0) }
            return (window, address, Dictionary(buttons, uniquingKeysWith: { first, _ in first }))
        }
        return nil
    }

    private func makeMain(_ window: AXUIElement?) {
        guard let window = window, !isMinimized(window), !flag(window, kAXMainAttribute) else { return }
        set(window, kAXMainAttribute, true)
        _ = wait(0.3) { flag(window, kAXMainAttribute) }
    }

    private static func frame(of window: CGWindowID) -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], window) as? [[String: Any]],
              let bounds = list.first?[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds)
    }

    private var tabFinder: AXUIElement? {
        for window in windows {
            if let field = first(in: window, where: { role($0) == "AXTextField" && text($0, kAXPlaceholderValueAttribute) == "Switch to an open tab" }) { return field }
        }
        return nil
    }

    /// - at: whether the address in the first line of results fits
    private func choose(_ title: String, at fits: (String) -> Bool) -> Bool {
        guard let field = tabFinder, AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, title as CFString) == .success else { return false }
        usleep(120_000) // it looks for the tabs while you type
        // Return only into this field, never into a page
        guard let now = tabFinder, text(now, kAXValueAttribute) == title, value(now, kAXFocusedAttribute) as? Bool == true else { return false }
        // Without such a tab, Return would search the web for it in a new one
        let all = element(now, kAXParentAttribute).map(children) ?? []
        guard let place = all.firstIndex(where: { CFEqual($0, now) }) else { return false }
        let results = all[(place + 1)...].filter { role($0) == "AXStaticText" }.map { text($0, kAXValueAttribute) }
        guard results.count >= 2, results[1] != "Search in a new tab", fits(results[1]) else { return false }
        return post(36, "\r")
    }

    private func pressMenu(_ title: String) -> Bool {
        guard let bar = element(app, kAXMenuBarAttribute),
              let menu = children(bar).first(where: { text($0, kAXTitleAttribute) == "Tabs" }).flatMap({ children($0).first }),
              let item = children(menu).first(where: { text($0, kAXTitleAttribute) == title }) else { return false }
        return press(item)
    }

    // MARK: Accessibility

    /// Positions on the US keyboard. The character goes along, so other layouts work as well.
    private static let keyCodes: [String: CGKeyCode] = ["k": 40, "n": 45, "p": 35, "m": 46, "0": 29, ";": 41, "=": 24, "-": 27]

    /// Only to this process: the app in front never sees it.
    private func post(_ code: CGKeyCode, _ character: String) -> Bool {
        let units = Array(character.utf16)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { return false }
            event.flags = character != character.lowercased() ? .maskShift : []
            event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            event.postToPid(pid)
            usleep(20_000)
        }
        return true
    }

    private func wait(_ seconds: TimeInterval, until done: () -> Bool) -> Bool {
        let end = Date() + seconds
        while !done() {
            if Date() > end { return false }
            usleep(8_000)
        }
        return true
    }

    private func value(_ e: AXUIElement, _ name: String) -> Any? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &result) == .success ? result : nil
    }
    private func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
        guard let found = value(e, name), CFGetTypeID(found as CFTypeRef) == AXUIElementGetTypeID() else { return nil }
        return (found as! AXUIElement)
    }
    private func text(_ e: AXUIElement, _ name: String) -> String { value(e, name) as? String ?? "" }
    private func flag(_ e: AXUIElement, _ name: String) -> Bool { value(e, name) as? Bool ?? false }
    private func isMinimized(_ e: AXUIElement) -> Bool { flag(e, kAXMinimizedAttribute) }
    private func set(_ e: AXUIElement, _ name: String, _ on: Bool) { AXUIElementSetAttributeValue(e, name as CFString, on as CFBoolean) }
    private func frame(_ e: AXUIElement) -> CGRect? {
        guard let found = value(e, "AXFrame"), CFGetTypeID(found as CFTypeRef) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        return AXValueGetValue(found as! AXValue, .cgRect, &rect) ? rect : nil
    }
    private func role(_ e: AXUIElement) -> String { text(e, kAXRoleAttribute) }
    private func children(_ e: AXUIElement) -> [AXUIElement] { value(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    /// On another desktop only the main window is known.
    private var windows: [AXUIElement] {
        let here = value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        guard let main = element(app, kAXMainWindowAttribute), !here.contains(where: { CFEqual($0, main) }) else { return here }
        return here + [main]
    }
    private func press(_ e: AXUIElement) -> Bool { AXUIElementPerformAction(e, kAXPressAction as CFString) == .success }

    /// Looks through the browser's own controls. Never into a page, those have thousands.
    private func first(in e: AXUIElement, depth: Int = 0, where fits: (AXUIElement) -> Bool) -> AXUIElement? {
        if fits(e) { return e }
        guard depth < 10, role(e) != "AXWebArea" else { return nil }
        for child in children(e) {
            if let found = first(in: child, depth: depth + 1, where: fits) { return found }
        }
        return nil
    }
}
