import SwiftUI

/// Shown at the first start: what Conduct does and the one permission it needs, on one page.
struct WelcomeView: View {
    @ObservedObject var status: AppStatus
    let done: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: AppInfo.icon).resizable().frame(width: 88, height: 88).accessibilityHidden(true)
            Text(L("welcome.title")).font(.title.bold()).padding(.top, 10)
            Text(L("welcome.body")).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 6)

            VStack(alignment: .leading, spacing: 14) {
                RowLabel("welcome.auto", "wand.and.stars", .purple, help: "welcome.autoHelp")
                RowLabel("welcome.menu", "menubar.rectangle", .indigo, help: "welcome.menuHelp")
                Divider()
                HStack {
                    RowLabel("access.accessibility", "accessibility", .blue, help: "access.accessibilityHelp")
                    Spacer(minLength: 12)
                    if status.isListening {
                        StateBadge(ok: true, text: L("access.allowed")).fixedSize()
                    } else {
                        Button(L("access.allow")) { Permissions.askForAccessibility() }.fixedSize()
                    }
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quaternary.opacity(0.5)))
            .padding(.vertical, 22)

            Button(action: done) { Text(L("welcome.done")).frame(minWidth: 120) }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 32)
        .padding(.vertical, 28)
        .frame(width: 460)
    }
}

final class WelcomeWindowController: NSObject, NSWindowDelegate {
    static let shared = WelcomeWindowController()

    private var window: NSWindow?
    /// Also true while it is minimized or the app is hidden, the Dock icon leads back to it then.
    var isOpen: Bool { window != nil }

    /// The marker file of version 1.0, so nobody is welcomed twice.
    private var marker: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Conduct/.onboarding_complete")
    }
    var wasSeen: Bool { FileManager.default.fileExists(atPath: marker.path) }

    func show() {
        if window == nil {
            let view = WelcomeView(status: .shared) { [weak self] in self?.window?.close() }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = L("welcome.title")
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        try? FileManager.default.createDirectory(at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: marker.path, contents: nil)
        WindowPolicy.windowClosed()
    }
}
