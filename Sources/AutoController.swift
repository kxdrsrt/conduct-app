import Foundation

/// Which player Auto mode picks. Free of side effects, so it can be tested.
enum AutoPolicy {
    /// - playing: players that play right now
    /// - running: players that are open (contains `playing`)
    /// - last: the player that got the last command
    /// - priority: the user's order
    static func choose(playing: [MusicApp], running: [MusicApp], last: MusicApp?, priority: [MusicApp]) -> MusicApp? {
        // Something plays: that is what the user hears. Then the last target, so that
        // play after pause resumes the same app. Then the user's order.
        let candidates = playing.isEmpty ? running : playing
        if let last = last, candidates.contains(last) { return last }
        return priority.first(where: candidates.contains) ?? candidates.first
    }
}

/// Finds the player that should get the next command. It looks at every key press instead of
/// caching for minutes, so a player that was started in the meantime is noticed at once.
final class AutoController {
    /// The last answer, for the main thread.
    private(set) var target: MusicApp?
    private var targetDate = Date.distantPast
    /// The same for `appleScriptQueue`.
    private var last: MusicApp?

    /// Holding a volume key sends many events, those may reuse a fresh answer.
    private let volumeCache: TimeInterval = 1.5

    private var nativeCandidates: [MusicApp] {
        let ignored = Preferences.shared.ignoredApps
        return Players.scripted.values.filter { $0.isRunning && !ignored.contains($0.app.rawValue) }.map(\.app)
    }

    /// Whether a volume key has somewhere to go. Quick, for the event tap.
    var canControlVolume: Bool {
        !nativeCandidates.isEmpty || (target == .youtube && Players.youTube.isRunning)
    }

    /// Finds the target in the background and reports it on the main thread.
    func resolve(forVolume: Bool = false, permissionTimeout: Int = 3, _ done: @escaping (MusicApp?) -> Void) {
        if forVolume, let target = target, Date().timeIntervalSince(targetDate) < volumeCache,
           Players.controller(for: target)?.isRunning == true {
            targetDate = Date()
            return done(target)
        }
        appleScriptQueue.async { [self] in
            let found = detect(timeout: permissionTimeout)
            last = found ?? last
            DispatchQueue.main.async { [self] in
                target = found ?? target
                targetDate = Date()
                done(found)
            }
        }
    }

    /// Call it when a player was launched for the user, it is the target from then on.
    func setTarget(_ app: MusicApp) {
        target = app
        appleScriptQueue.async { [self] in last = app }
    }

    private func detect(timeout: Int) -> MusicApp? {
        let priority = MusicApp.effectivePriority
        let running = nativeCandidates
        let playing = running.filter { Players.scripted[$0]?.isPlaying(timeout: timeout) ?? false }

        // Looking through all browser tabs is slow, so only if the answer depends on it
        var open = running, audible = playing
        if !Preferences.shared.ignoredApps.contains(MusicApp.youtube.rawValue), playing.isEmpty || last == .youtube {
            let decided = last.map(running.contains) ?? false
            let sounds = Players.youTube.browserIsAudible
            if (sounds || !decided) && Players.youTube.hasOpenTab(onlyAudible: sounds) {
                open.append(.youtube)
                if sounds { audible.append(.youtube) }
            }
        }
        return AutoPolicy.choose(playing: audible, running: open, last: last, priority: priority)
    }
}
