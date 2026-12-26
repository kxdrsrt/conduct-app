import Foundation

/// Knows which apps Conduct may control, without ever holding up a key press.
///
/// While macOS shows its question to the user, every call about permissions waits for the answer,
/// even the one that only looks, and so does every script. So the looking happens on queues of its
/// own, and whoever asks here gets an answer at once: allowed, or not yet.
final class AutomationGate {
    static let shared = AutomationGate { Permissions.automation(for: $0, mayPrompt: $1) }

    /// App and whether macOS may ask the user. Can block for as long as the user thinks.
    private let look: (String, Bool) -> Permissions.Automation
    /// How long a caller waits for a first look.
    private let patience: TimeInterval

    private let lock = NSLock()
    private var allowed: Set<String> = []
    private var checking: Set<String> = []
    private var asked: Set<String> = []

    init(patience: TimeInterval = 0.3, look: @escaping (String, Bool) -> Permissions.Automation) {
        self.patience = patience
        self.look = look
    }

    /// The state now. Has macOS ask the user if it never did.
    func state(of id: String) -> Permissions.Automation {
        lock.lock()
        if allowed.contains(id) { lock.unlock(); return .allowed }
        guard checking.insert(id).inserted else { lock.unlock(); return .notAsked } // the question is open
        lock.unlock()

        var result: Permissions.Automation?
        let looked = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var state = look(id, false)
            remember(id, state)
            lock.lock(); result = state; lock.unlock()
            looked.signal()
            lock.lock(); let ask = state == .notAsked && asked.insert(id).inserted; lock.unlock()
            if ask { state = look(id, true); remember(id, state) }
            lock.lock(); checking.remove(id); lock.unlock()
        }
        _ = looked.wait(timeout: .now() + patience)
        lock.lock(); defer { lock.unlock() }
        return result ?? .notAsked
    }

    func isAllowed(_ id: String) -> Bool { state(of: id) == .allowed }

    /// A script was refused, so look again next time.
    func forget(_ id: String) { lock.lock(); allowed.remove(id); lock.unlock() }

    private func remember(_ id: String, _ state: Permissions.Automation) {
        lock.lock(); if state == .allowed { allowed.insert(id) }; lock.unlock()
    }
}
