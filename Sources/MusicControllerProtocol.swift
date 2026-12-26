import Carbon
import Foundation

/// Serial queue for all AppleScript execution. Scripts never run on the main thread,
/// so a slow or hung player cannot freeze the menu or the media key tap.
let appleScriptQueue = DispatchQueue(label: "com.conduct.applescript")

/// What every player can do. Commands return at once and run on `appleScriptQueue`.
protocol MusicControllerProtocol: AnyObject {
    var app: MusicApp { get }
    var isRunning: Bool { get }

    /// Reports to `AppStatus` whether it arrived.
    func perform(_ event: MediaKeyEvent)
}

/// One long-lived controller per player, so it can remember things such as the volume before mute.
enum Players {
    static let scripted: [MusicApp: ScriptedPlayer] = Dictionary(
        uniqueKeysWithValues: PlayerScript.all.map { ($0.app, ScriptedPlayer($0)) }
    )
    static let youTube = YouTubeController()

    /// The controller for a player, nil for `.auto` (see `AutoController`).
    static func controller(for app: MusicApp) -> MusicControllerProtocol? {
        app == .youtube ? youTube : scripted[app]
    }
}

struct ScriptError: Error, Equatable {
    let code: Int, message: String

    func problem(_ app: String) -> DeliveryProblem {
        switch code {
        case Int(errAEEventNotPermitted): return .notAllowed(app)
        case Int(errAETimeout): return .notAnswering(app)
        default: return .failed(app)
        }
    }
}

/// Runs AppleScript. Call it on `appleScriptQueue`.
enum ScriptRunner {
    static func execute(_ source: String, label: String) -> Result<NSAppleEventDescriptor, ScriptError> {
        dispatchPrecondition(condition: .onQueue(appleScriptQueue))
        var info: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&info)
        if let info = info {
            let error = ScriptError(code: info[NSAppleScript.errorNumber] as? Int ?? 0,
                                    message: info[NSAppleScript.errorMessage] as? String ?? "")
            NSLog("Conduct: %@ failed (%d): %@", label, error.code, error.message)
            return .failure(error)
        }
        return .success(result ?? NSAppleEventDescriptor.null())
    }
}
