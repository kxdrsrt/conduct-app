import AppKit

/// Why a command did not reach its player.
enum DeliveryProblem: Equatable {
    /// macOS does not let Conduct control this app.
    case notAllowed(String)
    case notAnswering(String)
    /// No open browser has a YouTube tab.
    case noYouTube
    /// The tab is in the background and the browser accepts no JavaScript.
    case needsJavaScript(String)
    /// The browser lets others only read its tabs.
    case bringToFront(String)
    case failed(String)

    var text: String {
        switch self {
        case .notAllowed(let app): return String(format: L("problem.notAllowed"), app)
        case .notAnswering(let app): return String(format: L("problem.notAnswering"), app)
        case .noYouTube: return L("problem.noYouTube")
        case .needsJavaScript(let app): return String(format: L("problem.needsJavaScript"), app)
        case .bringToFront(let app): return String(format: L("problem.bringToFront"), app)
        case .failed(let app): return String(format: L("problem.failed"), app)
        }
    }
}

/// Hands a media key on to macOS, which gives it to the app that is "Now Playing". Browsers register
/// there, also with tabs in the background, so this needs no permission in the browser.
///
/// Careful: if no app is registered, macOS opens Music. Only use it when a browser is known to play.
enum SystemMediaKey {
    /// Marks our own events, so that the event tap lets them pass.
    private static let mark: Int64 = 0x434F4E44 // "COND"

    static func isOurs(_ event: CGEvent) -> Bool { event.getIntegerValueField(.eventSourceUserData) == mark }

    static func code(for event: MediaKeyEvent) -> Int? {
        switch event {
        case .playPause: return 16
        case .next: return 17
        case .previous: return 18
        // These change the Mac's volume, not the browser's
        case .volumeUp: return 0
        case .volumeDown: return 1
        case .mute: return nil
        }
    }

    static func make(_ code: Int, down: Bool) -> CGEvent? {
        let state = down ? 0xA00 : 0xB00
        let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state)),
                                       timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                       data1: code << 16 | state, data2: -1)?.cgEvent
        event?.setIntegerValueField(.eventSourceUserData, value: mark)
        return event
    }

    static func post(_ event: MediaKeyEvent) -> Bool {
        guard let code = code(for: event), let down = make(code, down: true), let up = make(code, down: false) else { return false }
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
        return true
    }
}
