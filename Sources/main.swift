import AppKit

// Only one instance: two would both react to every key press. This process itself may or may not
// be in the list yet, so look for others instead of counting.
let bundleID = Bundle.main.bundleIdentifier ?? "com.conductapp.Conduct"
let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    .filter { $0.processIdentifier != getpid() && !$0.isTerminated }
if let existing = others.first {
    existing.activate()
    // Ask the already-running instance to show its window. Relaunching
    // an accessory (menu-bar-only) app via Spotlight does not reliably trigger
    // applicationShouldHandleReopen, so signal it explicitly across processes.
    DistributedNotificationCenter.default().postNotificationName(
        Notification.Name("com.conduct.app.showSplash"),
        object: nil,
        userInfo: nil,
        deliverImmediately: true
    )
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
