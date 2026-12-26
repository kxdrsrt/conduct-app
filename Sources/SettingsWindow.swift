import SwiftUI

/// The settings window: a sidebar like in System Settings. It is also what opens when the user
/// opens the app, because a menu bar icon alone is easily missed.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    let navigation = SettingsNavigation()
    private(set) var window: NSWindow?
    /// Also true while it is minimized or the app is hidden, the Dock icon leads back to it then.
    var isOpen: Bool { window != nil }

    /// - page: nil shows the page from last time
    func show(_ page: SettingsPage? = nil, front: Bool = true) {
        if let page = page { navigation.page = page }
        if window == nil { window = makeWindow() }
        guard front else { window?.orderBack(nil); return }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let host = NSHostingController(rootView: SettingsView(navigation: navigation, status: .shared))
        host.sceneBridgingOptions = [.title, .toolbars]
        let window = NSWindow(contentViewController: host)
        window.title = navigation.page.title
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 740, height: 540))
        window.contentMinSize = NSSize(width: 640, height: 420)
        window.center()
        window.setFrameAutosaveName("ConductSettings") // comes back where it was
        window.delegate = self
        return window
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        WindowPolicy.windowClosed()
    }
}

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, player, keys, access, about

    /// Groups in the sidebar, separated by a gap only.
    static let groups: [[SettingsPage]] = [[.general], [.player, .keys], [.access, .about]]

    var id: String { rawValue }
    var title: String { L("page.\(rawValue)") }
    var icon: String {
        switch self {
        case .general: return "gearshape.fill"
        case .player: return "music.note"
        case .keys: return "keyboard.fill"
        case .access: return "hand.raised.fill"
        case .about: return "info"
        }
    }
    var color: Color {
        switch self {
        case .general, .about: return .gray
        case .player: return .pink
        case .keys: return .purple
        case .access: return .blue
        }
    }
}

final class SettingsNavigation: ObservableObject {
    private static let key = "settingsPage"
    @Published var page = SettingsPage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .general {
        didSet { UserDefaults.standard.set(page.rawValue, forKey: Self.key) }
    }
}

struct SettingsView: View {
    @ObservedObject var navigation: SettingsNavigation
    @ObservedObject var status: AppStatus
    @AppStorage("selectedMusicApp") private var selectedApp = MusicApp.auto.rawValue

    private var selection: Binding<SettingsPage?> {
        Binding(get: { navigation.page }, set: { if let page = $0 { navigation.page = page } })
    }

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(selection: selection) {
                header
                ForEach(SettingsPage.groups, id: \.self) { group in
                    Section {
                        ForEach(group) { page in
                            Label { Text(page.title) } icon: { IconTile(page.icon, page.color, size: 20) }.tag(page)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .frame(minWidth: 205) // the column width alone is ignored at first
            .navigationSplitViewColumnWidth(min: 200, ideal: 215, max: 260)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
                .formStyle(.grouped)
                .navigationTitle(navigation.page.title)
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The app and what it does right now.
    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: AppInfo.icon).resizable().frame(width: 38, height: 38).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: AppInfo.name).font(.headline)
                HStack(spacing: 5) {
                    Circle().fill(status.isListening && status.problem == nil ? Color.green : .orange).frame(width: 6, height: 6)
                    Text(status.line(selected: MusicApp(rawValue: selectedApp) ?? .auto))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(4)
                }
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
        .selectionDisabled()
    }

    @ViewBuilder private var detail: some View {
        switch navigation.page {
        case .general: GeneralPage()
        case .player: PlayerPage()
        case .keys: KeysPage()
        case .access: AccessPage(status: status)
        case .about: AboutPage()
        }
    }
}

// MARK: - Parts

enum AppInfo {
    static let name = "Conduct"
    static let icon = Bundle.main.path(forResource: "AppIcon", ofType: "icns").flatMap(NSImage.init(contentsOfFile:))
        ?? NSApplication.shared.applicationIconImage ?? NSImage()
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
}

/// White symbol on a coloured tile, as in System Settings.
struct IconTile: View {
    let symbol: String, color: Color, size: CGFloat
    init(_ symbol: String, _ color: Color, size: CGFloat = 24) { self.symbol = symbol; self.color = color; self.size = size }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(color.gradient))
            .accessibilityHidden(true)
    }
}

/// Title of a row with its tile and one line of help.
struct RowLabel: View {
    let title: String, symbol: String, color: Color, help: String?
    init(_ key: String, _ symbol: String, _ color: Color, help: String? = nil) {
        title = L(key); self.symbol = symbol; self.color = color; self.help = help.map(L)
    }

    var body: some View {
        HStack(spacing: 10) {
            IconTile(symbol, color)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                if let help = help { Note(help) }
            }
        }
    }
}

struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct PlayerIcon: View {
    let app: MusicApp
    var size: CGFloat = 24
    var body: some View {
        if let icon = app.icon {
            Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                .accessibilityHidden(true)
        }
    }
}

/// A note below a section. Forms would put it on the right.
struct Footer: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Note(text).frame(maxWidth: .infinity, alignment: .leading) }
}

/// "Allowed" or "Not allowed", readable without the colour.
struct StateBadge: View {
    let ok: Bool, text: String
    var body: some View {
        Label {
            Text(text).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(ok ? .green : .orange)
        }
    }
}
