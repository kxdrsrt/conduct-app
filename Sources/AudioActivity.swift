import AppKit
import IOKit.pwr_mgt

/// Which browser can really be heard, from the reasons apps give macOS to stay awake. Anyone may read
/// that list (`pmset -g assertions` shows it), no permission needed.
///
/// Core Audio's list of running outputs is not good enough: WebKit and others keep an output open
/// long after the sound has ended.
enum AudioActivity {
    struct Assertion: Equatable { let pid: pid_t, name: String }

    static func assertions() -> [Assertion] {
        var ref: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&ref) == kIOReturnSuccess,
              let all = ref?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        return all.flatMap { pid, list in
            list.compactMap { ($0[kIOPMAssertionNameKey] as? String).map { Assertion(pid: pid.int32Value, name: $0) } }
        }
    }

    /// Chrome and its relatives say "Playing audio", Firefox "audio-playing". For apps with WebKit,
    /// macOS itself holds "app<application.com.apple.Safari...>...:WebKit Media Playback". Search never
    /// gets that one, there only the browser itself says that a media element plays, also while hidden.
    static func isPlaying(_ browser: Browser, pid: pid_t, in assertions: [Assertion]) -> Bool {
        assertions.contains { a in
            if browser.usesWebKit {
                return a.name.contains("application.\(browser.id).") && a.name.contains(":WebKit Media Pla")
                    || a.pid == pid && a.name == "com.apple.WebCore: HTMLMediaElement playback"
            }
            return a.pid == pid && (a.name == "Playing audio" || a.name == "audio-playing")
        }
    }
}
