import SwiftUI

// MARK: - General

struct GeneralPage: View {
    @AppStorage("showSplashOnLaunch") private var showWindow = true
    @AppStorage("hideMenuBarIcon") private var hideIcon = false
    @AppStorage("notifyOnSwitch") private var notify = false
    @State private var launchAtLogin = LaunchAtLoginManager.isEnabled
    @State private var notificationsDenied = false
    /// The values from before a reset, while they can be brought back.
    @State private var undo: [String: Any]?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { launchAtLogin }, set: { launchAtLogin = LaunchAtLoginManager.setEnabled($0) })) {
                    RowLabel("general.login", "power", .green, help: "general.loginHelp")
                }
                Toggle(isOn: $showWindow) {
                    RowLabel("general.window", "macwindow", .blue, help: "general.windowHelp")
                }
            }
            Section {
                Toggle(isOn: Binding(get: { !hideIcon }, set: { hideIcon = !$0 })) {
                    RowLabel("general.icon", "menubar.rectangle", .indigo, help: "general.iconHelp")
                }
                Toggle(isOn: $notify) {
                    RowLabel("general.notify", "bell.badge.fill", .red,
                             help: notificationsDenied ? "general.notifyDenied" : "general.notifyHelp")
                }
            }
            Section {
                LabeledContent {
                    if undo == nil {
                        Button(L("general.reset")) { undo = Preferences.shared.resetToDefaults() }
                    } else {
                        Button(L("general.undo")) { Preferences.shared.restore(undo ?? [:]); undo = nil }
                    }
                } label: {
                    RowLabel("general.resetTitle", "arrow.counterclockwise", .gray, help: undo == nil ? "general.resetHelp" : "general.resetDone")
                }
            }
        }
        // the login item can also be changed in System Settings
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            launchAtLogin = LaunchAtLoginManager.isEnabled
        }
        .onChange(of: notify) { _, isOn in
            guard isOn, undo == nil else { return }
            SwitchNotifier.requestPermission { granted in
                notificationsDenied = !granted
                if !granted { notify = false }
            }
        }
    }
}

// MARK: - Player

struct PlayerPage: View {
    @AppStorage("selectedMusicApp") private var selectedApp = MusicApp.auto.rawValue
    @State private var order = MusicApp.effectivePriority.filter(\.isInstalled)
    @State private var ignored = Set(Preferences.shared.ignoredApps)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var missing: String {
        MusicApp.selectablePlayers.filter { !$0.isInstalled }.map(\.displayName).joined(separator: ", ")
    }

    var body: some View {
        Form {
            Section {
                Picker(selection: $selectedApp) {
                    ForEach([MusicApp.auto] + MusicApp.available, id: \.rawValue) { app in
                        HStack(spacing: 10) {
                            PlayerIcon(app: app)
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(app.displayName)
                                if app == .auto { Note(L("player.autoHelp")) }
                                if !app.isScriptable { Note(L("player.notScriptable")) }
                            }
                        }
                        .padding(.vertical, 2)
                        .tag(app.rawValue)
                    }
                } label: { EmptyView() }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .accessibilityLabel(L("player.choose"))
            } header: { Text(L("player.choose")) }

            if selectedApp == MusicApp.auto.rawValue {
                Section {
                    ForEach(Array(order.enumerated()), id: \.element) { index, app in row(app, index) }
                } header: {
                    Text(L("player.order"))
                } footer: {
                    Footer(L("player.orderHelp"))
                }
            }
            if !missing.isEmpty {
                Section { Note(String(format: L("player.missing"), missing)) }
            }
        }
    }

    private func row(_ app: MusicApp, _ index: Int) -> some View {
        let included = !ignored.contains(app.rawValue)
        return HStack(spacing: 10) {
            PlayerIcon(app: app).opacity(included ? 1 : 0.4)
            Text(app.displayName).foregroundStyle(included ? .primary : .secondary)
            Spacer()
            ControlGroup {
                Button { move(app, by: -1) } label: { Label(L("player.up"), systemImage: "chevron.up") }
                    .disabled(index == 0)
                Button { move(app, by: 1) } label: { Label(L("player.down"), systemImage: "chevron.down") }
                    .disabled(index == order.count - 1)
            }
            .labelStyle(.iconOnly)
            .fixedSize()
            Toggle(app.displayName, isOn: Binding(get: { included }, set: { isOn in
                if isOn { ignored.remove(app.rawValue) } else { ignored.insert(app.rawValue) }
                Preferences.shared.ignoredApps = ignored.sorted()
            }))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .contentShape(Rectangle())
        .draggable(app.rawValue)
        .dropDestination(for: String.self) { items, _ in
            guard let dragged = items.first.flatMap(MusicApp.init(rawValue:)), let from = order.firstIndex(of: dragged) else { return false }
            move(dragged, by: index - from)
            return true
        }
    }

    private func move(_ app: MusicApp, by offset: Int) {
        guard let from = order.firstIndex(of: app), order.indices.contains(from + offset) else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { order.insert(order.remove(at: from), at: from + offset) }
        Preferences.shared.autoPriority = MusicApp.merge(order, into: MusicApp.effectivePriority).map(\.rawValue)
    }
}

// MARK: - Keys

struct KeysPage: View {
    @AppStorage("controlVolumeKeys") private var redirectVolume = false
    @AppStorage("volumeStep") private var step = 5
    @AppStorage("pauseOthersOnPlay") private var pauseOthers = true
    @AppStorage("playOnWake") private var playOnWake = false
    @AppStorage("globalHotkeyEnabled") private var shortcutOn = false
    @AppStorage("globalHotkeyKeyCode") private var keyCode = 46
    @AppStorage("globalHotkeyModifiers") private var modifiers = 6144

    var body: some View {
        Form {
            Section(L("keys.playback")) {
                Toggle(isOn: $pauseOthers) {
                    RowLabel("keys.pauseOthers", "pause.fill", .orange, help: "keys.pauseOthersHelp")
                }
                Toggle(isOn: $playOnWake) {
                    RowLabel("keys.wake", "sunrise.fill", .yellow, help: "keys.wakeHelp")
                }
            }
            Section(L("keys.volume")) {
                Toggle(isOn: $redirectVolume) {
                    RowLabel("keys.redirect", "speaker.wave.2.fill", .pink, help: "keys.redirectHelp")
                }
                if redirectVolume {
                    LabeledContent(L("keys.step")) {
                        HStack {
                            Slider(value: Binding(get: { Double(step) }, set: { step = Int($0) }), in: 2...20, step: 1) { Text(L("keys.step")) }
                                .labelsHidden()
                                .frame(width: 180)
                                .accessibilityValue("\(step) %")
                            Text(verbatim: "\(step) %").monospacedDigit().frame(width: 44, alignment: .trailing)
                        }
                    }
                }
            }
            Section(L("keys.shortcut")) {
                Toggle(isOn: $shortcutOn) {
                    RowLabel("keys.switch", "command", .gray, help: "keys.switchHelp")
                }
                if shortcutOn {
                    LabeledContent(L("keys.combination")) { ShortcutRecorder(keyCode: $keyCode, modifiers: $modifiers) }
                }
            }
        }
    }
}

/// Shows the shortcut and records a new one when clicked.
struct ShortcutRecorder: View {
    @Binding var keyCode: Int
    @Binding var modifiers: Int
    @State private var monitor: Any?

    var body: some View {
        Button { monitor == nil ? start() : stop() } label: {
            Text(monitor == nil ? Self.format(keyCode, modifiers) : L("keys.press")).frame(minWidth: 90)
        }
        .help(L("keys.recordHelp"))
        .accessibilityLabel(L("keys.combination"))
        .accessibilityValue(Self.format(keyCode, modifiers))
        // Leaving the page while recording would keep swallowing every key in the app
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stop() }
    }

    private func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if event.keyCode == 53 && flags.isEmpty { stop(); return nil } // Escape
            // Shift alone would take a normal capital letter away from every app
            guard !flags.subtracting(.shift).isEmpty else { return nil }
            modifiers = Self.carbon(flags)
            keyCode = Int(event.keyCode)
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor = monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private static let symbols: [(NSEvent.ModifierFlags, Int, String)] =
        [(.control, 4096, "⌃"), (.option, 2048, "⌥"), (.shift, 512, "⇧"), (.command, 256, "⌘")]

    static func carbon(_ flags: NSEvent.ModifierFlags) -> Int {
        symbols.reduce(0) { flags.contains($1.0) ? $0 | $1.1 : $0 }
    }

    static func format(_ keyCode: Int, _ modifiers: Int) -> String {
        symbols.reduce("") { modifiers & $1.1 != 0 ? $0 + $1.2 : $0 } + KeyName.of(keyCode)
    }
}

// MARK: - Access

struct AccessPage: View {
    @ObservedObject var status: AppStatus
    @State private var automation: [MusicApp: Permissions.Automation] = [:]

    private var players: [MusicApp] { MusicApp.available.filter { !$0.isBrowserBased } }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if status.isListening {
                        StateBadge(ok: true, text: L("access.allowed"))
                    } else {
                        Button(L("access.allow")) { Permissions.askForAccessibility() }.buttonStyle(.borderedProminent)
                    }
                } label: {
                    RowLabel("access.accessibility", "accessibility", .blue, help: "access.accessibilityHelp")
                }
                if !status.isListening { Note(L("access.stale")) }
            }
            Section {
                ForEach(players, id: \.self) { app in
                    LabeledContent { state(of: app) } label: {
                        HStack(spacing: 10) { PlayerIcon(app: app); Text(app.displayName) }
                    }
                }
            } header: {
                Text(L("access.automation"))
            } footer: {
                Footer(L("access.automationHelp"))
            }
            Section {
                ForEach(Browser.all.filter(\.isInstalled), id: \.id) { browser in
                    LabeledContent {
                        EmptyView()
                    } label: {
                        Text(browser.name)
                        Text(help(for: browser))
                    }
                }
            } header: {
                Text(L("browser.title"))
            } footer: {
                Footer(L("browser.help"))
            }
            Section(L("access.privacy")) { Note(L("access.privacyText")) }
        }
        .task { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refresh() }
        }
    }

    @ViewBuilder private func state(of app: MusicApp) -> some View {
        switch automation[app] {
        case .allowed: StateBadge(ok: true, text: L("access.allowed"))
        case .denied:
            HStack {
                StateBadge(ok: false, text: L("access.denied"))
                Button(L("access.open")) { Permissions.openAutomationSettings() }
            }
        case .notAsked: Text(L("access.notAsked")).foregroundStyle(.secondary)
        case .appClosed: Text(L("access.appClosed")).foregroundStyle(.secondary)
        case nil: ProgressView().controlSize(.small)
        }
    }

    private func help(for browser: Browser) -> String {
        switch browser.kind {
        case .safari: return L("browser.safari")
        case .chromium: return L("browser.chromium")
        case .readOnly: return L("browser.limited")
        case .firefox: return L("browser.front")
        }
    }

    private func refresh() async {
        let players = self.players
        automation = await Task.detached {
            Dictionary(uniqueKeysWithValues: players.map { ($0, Permissions.automation(for: $0.rawValue)) })
        }.value
    }
}

// MARK: - About

struct AboutPage: View {
    @State private var autoUpdates = UpdateController.shared.automaticallyChecksForUpdates

    private static let repository = "https://github.com/kxdrsrt/conduct-app"
    private static let support = [("Ko-fi", "https://ko-fi.com/kadirsert"), ("GitHub Sponsors", "https://github.com/sponsors/kxdrsrt"),
                                  ("Open Collective", "https://opencollective.com/kxdrsrt"), ("Patreon", "https://www.patreon.com/cw/kxdrsrt"),
                                  ("Liberapay", "https://liberapay.com/kxdrsrt/")]

    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    Image(nsImage: AppInfo.icon).resizable().frame(width: 104, height: 104).accessibilityHidden(true)
                    Text(verbatim: AppInfo.name).font(.system(.title, design: .rounded).bold())
                    Text(String(format: L("about.version"), AppInfo.version)).foregroundStyle(.secondary).textSelection(.enabled)
                    Text(L("about.tagline")).multilineTextAlignment(.center).padding(.top, 6)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            Section(L("about.updates")) {
                Toggle(L("about.autoUpdates"), isOn: $autoUpdates)
                    .onChange(of: autoUpdates) { _, isOn in UpdateController.shared.automaticallyChecksForUpdates = isOn }
                LabeledContent {
                    Button(L("about.check")) { UpdateController.shared.checkForUpdates() }
                } label: {
                    Text(L("about.lastCheck"))
                    Text(UpdateController.shared.lastCheck?.formatted(date: .abbreviated, time: .shortened) ?? L("about.never"))
                }
            }
            Section(L("about.help")) {
                LabeledContent(L("about.welcome")) { Button(L("about.show")) { WelcomeWindowController.shared.show() } }
                link(L("about.website"), "kxdrsrt.github.io/conduct-app", "https://kxdrsrt.github.io/conduct-app")
                link(L("about.source"), "GitHub", Self.repository)
                link(L("about.report"), "GitHub Issues", Self.repository + "/issues")
            }
            Section {
                ForEach(Self.support, id: \.0) { name, address in link(name, L("about.donate"), address) }
            } header: { Text(L("about.support")) } footer: { Footer(L("about.supportHelp")) }
            Section(L("about.thanks")) {
                link("Reflex, Stunt Software", "stuntsoftware.com", "https://stuntsoftware.com/reflex/")
                link("Sparkle", "sparkle-project.org", "https://sparkle-project.org")
                link(L("about.license"), "MIT", Self.repository + "/blob/main/LICENSE")
            }
        }
    }

    @ViewBuilder private func link(_ title: String, _ label: String, _ address: String) -> some View {
        if let url = URL(string: address) {
            LabeledContent(title) { Link(label, destination: url).accessibilityLabel("\(title), \(label)") }
        }
    }
}
