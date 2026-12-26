import Cocoa
import Carbon
import Combine

class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusBarController: StatusBarController!
    private var mediaKeyTap: MediaKeyTap!
    private let autoController = AutoController()
    /// Player that is being launched for a press of play, further presses wait for it.
    private var launching: MusicApp?
    private var permissionTimer: Timer?
    private var playingBeforeSleep: MusicApp?
    private var settingsObservation: AnyCancellable?
    /// The shortcut that is registered now, nil for none.
    private var hotkey: [Int]?
    private var hotkeyRef: EventHotKeyRef?
    private var hotkeyHandlerRef: EventHandlerRef?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let launchEvent = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = launchEvent?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == OSType(keyAELaunchedAsLogInItem)

        setupMainMenu()
        Preferences.shared.registerDefaults()
        LaunchAtLoginManager.removeLegacyAgent()
        UpdateController.shared.start()

        statusBarController = StatusBarController { [weak self] in
            self?.autoController.resolve { AppStatus.shared.autoTarget = $0 }
        }
        mediaKeyTap = MediaKeyTap(delegate: self)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(applySettings), name: .settingsChanged, object: nil)
        // Whoever changes a setting (menu, window, shortcut) only stores it, this applies it
        settingsObservation = center.publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .milliseconds(50), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.applySettings() }
        center.addObserver(self, selector: #selector(cycleTargetApp), name: .cycleTargetApp, object: nil)

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(systemWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(systemDidWake), name: NSWorkspace.didWakeNotification, object: nil)

        // A second instance (opened from Spotlight, for example) asks us to show ourselves and quits
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(showMainWindow),
            name: Notification.Name("com.conduct.app.showSplash"), object: nil)

        applySettings()
        syncEventTap()

        if !WelcomeWindowController.shared.wasSeen {
            WelcomeWindowController.shared.show()
        } else if !Permissions.accessibility {
            // Nothing works without it, for example after an update. Say so, also at login
            SettingsWindowController.shared.show(.access)
        } else if !atLogin && Preferences.shared.showSplashOnLaunch {
            SettingsWindowController.shared.show()
        }
    }

    /// Applies everything that is stored. Cheap and safe to call at any time.
    @objc private func applySettings() {
        mediaKeyTap.setInterceptVolumeKeys(Preferences.shared.controlVolumeKeys)
        registerGlobalHotkey()
        WindowPolicy.update()
        statusBarController.setVisible(!Preferences.shared.hideMenuBarIcon)
        AppStatus.shared.objectWillChange.send()
    }

    @objc private func showMainWindow() {
        SettingsWindowController.shared.show()
    }

    /// The user opened the app again while it runs.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { showMainWindow() }
        return true
    }

    // MARK: - Main Menu

    /// Builds a minimal application main menu. AppKit routes the standard ⌘Q key
    /// equivalent through the main menu, so without this the shortcut does nothing
    /// when one of the app's windows (Settings, splash) is focused.
    private func setupMainMenu() {
        let main = NSMenu()
        func addMenu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title)
            menu.items = items
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
            return menu
        }
        func item(_ key: String, _ action: Selector, _ shortcut: String = "", target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: L(key), action: action, keyEquivalent: shortcut)
            item.target = target
            return item
        }
        _ = addMenu(AppInfo.name, [
            item("menu.about", #selector(showAbout), target: self),
            .separator(),
            item("menu.settings", #selector(showMainWindow), ",", target: self),
            .separator(),
            item("menu.hide", #selector(NSApplication.hide(_:)), "h"),
            item("menu.quit", #selector(NSApplication.terminate(_:)), "q"),
        ])
        NSApp.windowsMenu = addMenu(L("menu.window"), [
            item("menu.minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("menu.close", #selector(NSWindow.performClose(_:)), "w"),
        ])
        NSApp.mainMenu = main
    }

    @objc private func showAbout() { SettingsWindowController.shared.show(.about) }

    // MARK: - Play on Wake

    @objc private func systemWillSleep(_ notification: Notification) {
        playingBeforeSleep = nil
        guard Preferences.shared.playOnWake else { return }
        // macOS waits for this method, so ask now but never for long
        var found: MusicApp?
        let done = DispatchSemaphore(value: 0)
        appleScriptQueue.async {
            found = MusicApp.effectivePriority.first { Players.scripted[$0]?.isPlaying(timeout: 1) ?? false }
            done.signal()
        }
        if done.wait(timeout: .now() + 3) == .success { playingBeforeSleep = found }
    }

    @objc private func systemDidWake(_ notification: Notification) {
        syncEventTap()
        // Only what played before, and only if that player is still open. Otherwise stay silent.
        guard Preferences.shared.playOnWake, let app = playingBeforeSleep else { return }
        playingBeforeSleep = nil
        // Small delay for audio system to initialize
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            Players.scripted[app]?.play()
        }
    }

    // MARK: - Global Hotkey

    private func registerGlobalHotkey() {
        let p = Preferences.shared
        let wanted = p.globalHotkeyEnabled ? [p.globalHotkeyKeyCode, p.globalHotkeyModifiers] : nil
        guard wanted != hotkey else { return }
        hotkey = wanted

        // Unregister existing hotkey and handler
        if let ref = hotkeyRef {
            UnregisterEventHotKey(ref)
            hotkeyRef = nil
        }
        if let handler = hotkeyHandlerRef {
            RemoveEventHandler(handler)
            hotkeyHandlerRef = nil
        }

        guard Preferences.shared.globalHotkeyEnabled else { return }

        let keyCode = UInt32(Preferences.shared.globalHotkeyKeyCode)
        let modifiers = UInt32(Preferences.shared.globalHotkeyModifiers)

        var hotKeyID = EventHotKeyID()
        hotKeyID.signature = OSType(0x434F4E44) // "COND"
        hotKeyID.id = 1

        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr else { return }
        hotkeyRef = ref

        // Install handler (tracked so we can remove it later)
        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        var handlerRef: EventHandlerRef?
        InstallEventHandler(GetApplicationEventTarget(), { (_, event, _) -> OSStatus in
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .cycleTargetApp, object: nil)
            }
            return noErr
        }, 1, &eventSpec, nil, &handlerRef)
        hotkeyHandlerRef = handlerRef
    }

    @objc private func cycleTargetApp() {
        let app = MusicApp.next(after: Preferences.shared.selectedApp)
        Preferences.shared.selectedApp = app
        SwitchNotifier.show("notify.routing", app)
    }

    // MARK: - Pause Others

    /// Pauses the other native players. A target in the browser is independent and pauses nobody.
    private func pauseOtherApps(except target: MusicApp) {
        guard Preferences.shared.pauseOthersOnPlay, !target.isBrowserBased else { return }
        for (app, player) in Players.scripted where app != target && player.isRunning { player.pause() }
    }

    // MARK: - Accessibility

    /// Keeps the event tap in step with the permission, for as long as the app runs: it may be
    /// granted at any time, or taken away while the tap is active.
    private func syncEventTap() {
        let wasActive = mediaKeyTap.isActive
        if Permissions.accessibility {
            if mediaKeyTap.start() && !wasActive { triggerAutomationPermission() }
        } else {
            mediaKeyTap.stop()
        }
        if AppStatus.shared.isListening != mediaKeyTap.isActive { AppStatus.shared.isListening = mediaKeyTap.isActive }
        // Often while waiting for the user, rarely once it works
        permissionTimer?.invalidate()
        let interval: TimeInterval = mediaKeyTap.isActive ? 15 : 2
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in self?.syncEventTap() }
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    private var askedForAutomation = false

    /// Asks the open players a harmless question, so that macOS shows its Automation prompt
    /// now and not at the first key press.
    private func triggerAutomationPermission() {
        guard !askedForAutomation else { return }
        askedForAutomation = true
        // Also the players that a press of play may have to pause
        appleScriptQueue.async {
            for player in Players.scripted.values where player.isRunning { _ = AutomationGate.shared.isAllowed(player.app.rawValue) }
        }
        let selected = Preferences.shared.selectedApp
        if selected == .auto {
            autoController.resolve { AppStatus.shared.autoTarget = $0 }
        } else if let player = Players.scripted[selected] {
            appleScriptQueue.async { _ = player.isPlaying() }
        }
    }
}

// MARK: - MediaKeyTapDelegate

extension AppDelegate: MediaKeyTapDelegate {
    func mediaKeyTapCanControlVolume(_ tap: MediaKeyTap) -> Bool {
        let selected = Preferences.shared.selectedApp
        return Players.controller(for: selected)?.isRunning ?? autoController.canControlVolume
    }

    func mediaKeyTap(_ tap: MediaKeyTap, receivedEvent event: MediaKeyEvent) {
        let selected = Preferences.shared.selectedApp
        guard selected == .auto else { return perform(event, on: selected) }

        let previous = autoController.target
        autoController.resolve(forVolume: event.isVolume) { [weak self] app in
            if AppStatus.shared.autoTarget != app { AppStatus.shared.autoTarget = app }
            if let app = app, let previous = previous, app != previous { SwitchNotifier.show("notify.autoSwitched", app) }
            self?.perform(event, on: app)
        }
    }

    /// - app: the target, nil if Auto mode found no open player
    private func perform(_ event: MediaKeyEvent, on app: MusicApp?) {
        guard let app = app, let player = Players.controller(for: app), player.isRunning else {
            if case .playPause = event { launchAndPlay(app ?? preferredInstalledApp) }
            return
        }
        // A player that is being launched plays by itself as soon as it is ready
        if event == .playPause && launching == app { return }
        player.perform(event)
        if event == .playPause { pauseOtherApps(except: app) }
    }

    /// The first installed player in the user's order that Auto mode may use.
    private var preferredInstalledApp: MusicApp {
        let ignored = Preferences.shared.ignoredApps
        return MusicApp.effectivePriority.first {
            !$0.isBrowserBased && !ignored.contains($0.rawValue) && $0.isInstalled
        } ?? .appleMusic
    }

    /// Opens a player and starts playback once it is ready (waits up to 15 s).
    private func launchAndPlay(_ app: MusicApp) {
        guard launching == nil, let player = Players.scripted[app],
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.rawValue) else { return }
        launching = app
        autoController.setTarget(app)
        AppStatus.shared.autoTarget = app
        pauseOtherApps(except: app)
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())

        var attempts = 0
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            attempts += 1
            guard player.isReady || attempts >= 30 else { return }
            timer.invalidate()
            guard player.isReady else { self?.launching = nil; return }
            // Not play/pause: a player that starts to play by itself must not be stopped again
            player.playAfterLaunch { self?.launching = nil }
        }
    }
}

// MARK: - Notifications

extension Notification.Name {
    static let cycleTargetApp = Notification.Name("ConductCycleTargetApp")
}
