import Cocoa

/// The AppleScript a player understands. Players differ only in a few words, so those are the data
/// and everything else (launch guard, timeout, volume limits, mute) is written once.
struct PlayerScript {
    let app: MusicApp
    var next = "next track"
    var previous = "previous track"
    var toggle = "playpause"
    var play = "play"
    /// An expression that is true while the player plays.
    var playing = "player state is playing"
    var volume = "sound volume"

    static let all: [PlayerScript] = [
        PlayerScript(app: .appleMusic, toggle: """
            if player state is playing then
                pause
            else if player state is stopped then
                play library playlist 1
            else
                play
            end if
            """, play: """
            if player state is stopped then
                play library playlist 1
            else
                play
            end if
            """),
        PlayerScript(app: .spotify),
        PlayerScript(app: .doppler, toggle: """
            if player state is playing then
                pause
            else
                play
            end if
            """),
        // VOX reports its state as a number, 1 means playing
        PlayerScript(app: .vox, next: "next", previous: "previous",
                     playing: "player state is 1", volume: "playerVolume"),
        PlayerScript(app: .swinsian),
        PlayerScript(app: .cider),
        PlayerScript(app: .daftCloud),
    ]

    /// Volume after unmuting when the level before is unknown. Rather too quiet than a sudden jump.
    static let quietVolume = 20

    /// Wraps commands so that they never launch the player and never wait long for one that hangs.
    func source(_ body: String, timeout: Int = 3) -> String {
        """
        if application id "\(app.rawValue)" is running then
            with timeout of \(timeout) seconds
                tell application id "\(app.rawValue)"
                    \(body)
                end tell
            end timeout
        end if
        """
    }

    /// Spotify rounds down, the last line evens that out. Otherwise up is a smaller step than down.
    func changeVolume(by step: Int) -> String {
        """
        set newLevel to (\(volume)) + (\(step))
        if newLevel > 100 then set newLevel to 100
        if newLevel < 0 then set newLevel to 0
        set \(volume) to newLevel
        if (\(volume)) < newLevel and newLevel < 100 then set \(volume) to newLevel + 1
        """
    }

    /// Returns the level before muting, or 0 after unmuting. The `mute` of Apple Music is no help:
    /// it sets the volume to 0, always reads false and does not bring the volume back.
    func toggleMute(restoring level: Int) -> String {
        """
        set oldLevel to (\(volume)) as integer
        if oldLevel > 0 then
            set \(volume) to 0
        else
            set \(volume) to \(level)
        end if
        return oldLevel
        """
    }
}

/// Controls a native music app via AppleScript.
final class ScriptedPlayer: MusicControllerProtocol {
    let script: PlayerScript
    var app: MusicApp { script.app }

    /// Only touched on `appleScriptQueue`.
    private var volumeBeforeMute: Int?

    init(_ script: PlayerScript) { self.script = script }

    private var runningApp: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: app.rawValue).first { !$0.isTerminated }
    }
    var isRunning: Bool { runningApp != nil }
    /// Running and ready for commands, not still starting.
    var isReady: Bool { runningApp?.isFinishedLaunching ?? false }

    func perform(_ event: MediaKeyEvent) {
        let step = Preferences.shared.volumeStep
        switch event {
        case .playPause: send(script.toggle)
        case .next: send(script.next)
        case .previous: send(script.previous)
        case .volumeUp: send(script.changeVolume(by: step))
        case .volumeDown: send(script.changeVolume(by: -step))
        case .mute: mute()
        }
    }

    /// Starts playback, does nothing if the player already plays (unlike `playPause`).
    func play() { send(startSource, timeout: 15) }

    private var startSource: String { "if not (\(script.playing)) then\n\(script.play)\nend if" }

    /// Starts playback in a player that was just launched. Apple Music says it is ready, but only loads the
    /// track and stays paused if play comes too early. So look a moment later and try again.
    func playAfterLaunch(tries: Int = 6, done: @escaping () -> Void) {
        appleScriptQueue.async { [self] in
            let finish = { (result: Result<NSAppleEventDescriptor, ScriptError>?) in
                if let result = result { self.report(result) }
                DispatchQueue.main.async(execute: done)
            }
            guard isRunning, mayControl(reports: true) else { return finish(nil) }
            let result = ScriptRunner.execute(script.source(startSource, timeout: 15), label: app.rawValue)
            appleScriptQueue.asyncAfter(deadline: .now() + 1) { [self] in
                if isPlaying() { return finish(.success(.null())) }
                if tries > 1 && isRunning { return playAfterLaunch(tries: tries - 1, done: done) }
                if case .success = result { return finish(.failure(ScriptError(code: 0, message: "does not play"))) }
                finish(result)
            }
        }
    }

    /// Side effect of a command to another player, so a failure is not reported.
    func pause() { send("if \(script.playing) then pause", reports: false) }

    private func mute() {
        appleScriptQueue.async { [self] in
            guard mayControl(reports: true) else { return }
            let source = script.source(script.toggleMute(restoring: volumeBeforeMute ?? PlayerScript.quietVolume))
            let result = ScriptRunner.execute(source, label: app.rawValue)
            if let old = try? result.get().int32Value, old > 0 { volumeBeforeMute = Int(old) }
            report(result)
        }
    }

    /// Asks the player. Call it on `appleScriptQueue`.
    func isPlaying(timeout: Int = 3) -> Bool {
        guard isRunning, AutomationGate.shared.isAllowed(app.rawValue) else { return false }
        let answer = ScriptRunner.execute(script.source("return (\(script.playing))", timeout: timeout), label: app.rawValue)
        return (try? answer.get().booleanValue) ?? false
    }

    private func send(_ body: String, timeout: Int = 3, reports: Bool = true) {
        appleScriptQueue.async { [self] in
            guard isRunning, mayControl(reports: reports) else { return }
            let result = ScriptRunner.execute(script.source(body, timeout: timeout), label: app.rawValue)
            if reports { report(result) }
        }
    }

    private func mayControl(reports: Bool) -> Bool {
        let allowed = AutomationGate.shared.isAllowed(app.rawValue)
        if !allowed && reports {
            DispatchQueue.main.async { [self] in AppStatus.shared.report(.notAllowed(app.displayName)) }
        }
        return allowed
    }

    private func report(_ result: Result<NSAppleEventDescriptor, ScriptError>) {
        var problem: DeliveryProblem?
        if case .failure(let error) = result {
            problem = error.problem(app.displayName)
            if case .notAllowed = problem { AutomationGate.shared.forget(app.rawValue) }
        }
        DispatchQueue.main.async { AppStatus.shared.report(problem) }
    }
}
