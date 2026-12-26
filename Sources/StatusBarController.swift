import AppKit
import Combine

/// The menu bar icon and its menu. The menu is built anew each time it opens, so it always
/// shows the current state.
final class StatusBarController: NSObject, NSMenuDelegate {
    private var statusItem: NSStatusItem
    let menu = NSMenu()
    private let refresh: () -> Void
    private var statusLine: NSMenuItem?
    private var shownProblem: DeliveryProblem?
    private var statusObservation: AnyCancellable?

    /// Notices when the user drags the icon out of the menu bar with ⌘.
    private var visibilityObservation: NSKeyValueObservation?
    private var isSyncingVisibility = false
    /// AppKit cannot show an item again that the user dragged out, it has to be replaced.
    private var wasRemovedByUser = false

    /// - refresh: asks Auto mode to look which player is the target now
    init(refresh: @escaping () -> Void) {
        self.refresh = refresh
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        setUpItem()
        statusObservation = AppStatus.shared.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.showStatus()
        }
    }

    // MARK: Icon

    private static let icon: NSImage? = {
        let icon = NSImage(named: "MenuBarIcon") ?? NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)
        icon?.isTemplate = true
        icon?.size = NSSize(width: 18, height: 18)
        icon?.accessibilityDescription = AppInfo.name
        return icon
    }()

    private func setUpItem() {
        // No autosaveName: it makes AppKit remember a dragged out icon and a position off screen
        statusItem.behavior = .removalAllowed
        statusItem.menu = menu
        statusItem.button?.image = Self.icon
        visibilityObservation = statusItem.observe(\.isVisible, options: [.new]) { [weak self] item, _ in
            guard let self = self, !self.isSyncingVisibility else { return }
            if !item.isVisible { self.wasRemovedByUser = true }
            if Preferences.shared.hideMenuBarIcon == item.isVisible { Preferences.shared.hideMenuBarIcon = !item.isVisible }
        }
        showStatus()
    }

    /// The icon is faint while the media keys do not reach Conduct.
    private func showStatus() {
        let line = AppStatus.shared.line()
        let problem = AppStatus.shared.problem
        if problem != shownProblem {
            shownProblem = problem
            if problem != nil { flashWarning() }
        }
        statusItem.button?.appearsDisabled = !AppStatus.shared.isListening
        // No tooltip: macOS can leave it on the screen until the app quits
        statusItem.button?.setAccessibilityLabel("\(AppInfo.name), \(line)")
        statusLine?.title = line
    }

    /// A command did not arrive: a warning sign for a moment, the menu says why.
    private func flashWarning() {
        let warning = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: AppInfo.name)
        warning?.isTemplate = true
        statusItem.button?.image = warning
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.statusItem.button?.image = Self.icon }
    }

    func setVisible(_ visible: Bool) {
        isSyncingVisibility = true
        defer { isSyncingVisibility = false }
        if visible && wasRemovedByUser {
            wasRemovedByUser = false
            visibilityObservation = nil
            NSStatusBar.system.removeStatusItem(statusItem)
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            setUpItem()
        }
        statusItem.isVisible = visible
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if AppStatus.shared.isListening {
            let line = add(AppStatus.shared.line(), #selector(openAccess))
            // Only a problem leads somewhere
            line.isEnabled = AppStatus.shared.problem != nil
            statusLine = line
        } else {
            statusLine = nil
            add(L("menu.allowAccess"), #selector(openAccess)).image =
                NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
        }
        menu.addItem(.separator())

        let selected = Preferences.shared.selectedApp
        for app in [MusicApp.auto] + MusicApp.available {
            let item = add(app.displayName, #selector(select(_:)))
            item.representedObject = app
            item.state = app == selected ? .on : .off
            item.image = Self.menuIcon(app)
        }
        menu.addItem(.separator())

        add(L("menu.volumeKeys"), #selector(toggleVolumeKeys)).state = Preferences.shared.controlVolumeKeys ? .on : .off
        menu.addItem(.separator())

        add(L("menu.settings"), #selector(openSettings), key: ",")
        add(L("menu.checkForUpdates"), #selector(checkForUpdates))
        add(L("menu.about"), #selector(openAbout))
        menu.addItem(.separator())
        let quit = add(L("menu.quit"), #selector(NSApplication.terminate(_:)), key: "q")
        quit.target = NSApp
        if selected == .auto { refresh() }
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    private static func menuIcon(_ app: MusicApp) -> NSImage? {
        let icon = app.icon?.copy() as? NSImage
        icon?.size = NSSize(width: 16, height: 16)
        return icon
    }

    @objc private func select(_ sender: NSMenuItem) {
        if let app = sender.representedObject as? MusicApp { Preferences.shared.selectedApp = app }
    }
    @objc private func toggleVolumeKeys() { Preferences.shared.controlVolumeKeys.toggle() }
    @objc private func openSettings() { SettingsWindowController.shared.show() }
    @objc private func openAccess() { SettingsWindowController.shared.show(.access) }
    @objc private func openAbout() { SettingsWindowController.shared.show(.about) }
    @objc private func checkForUpdates() { UpdateController.shared.checkForUpdates() }
}
