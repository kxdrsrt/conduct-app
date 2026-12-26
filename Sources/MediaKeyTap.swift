import Cocoa
import CoreGraphics

/// Media key event types
enum MediaKeyEvent {
    case playPause
    case next
    case previous
    case volumeUp
    case volumeDown
    case mute

    var isVolume: Bool {
        switch self {
        case .volumeUp, .volumeDown, .mute: return true
        case .playPause, .next, .previous: return false
        }
    }
}

/// A press or release of a media key, read from the `data1` of a system-defined event.
struct MediaKeyPress {
    let keyCode: Int
    let isDown: Bool
    let isRepeat: Bool

    init(data1: Int) {
        keyCode = (data1 >> 16) & 0xFFFF
        isDown = (data1 >> 8) & 0xFF == 0x0A // 0x0B = key up
        isRepeat = data1 & 1 == 1
    }

    /// Key codes from IOKit/hidsystem/ev_keymap.h, nil for keys that are none of our business.
    var event: MediaKeyEvent? {
        switch keyCode {
        case 16: return .playPause
        case 17, 19: return .next        // NEXT, FAST
        case 18, 20: return .previous    // PREVIOUS, REWIND
        case 0: return .volumeUp
        case 1: return .volumeDown
        case 7: return .mute
        default: return nil
        }
    }
}

/// Decides per key press what Conduct takes and what goes on to macOS.
struct MediaKeyFilter {
    var redirectsVolume = false
    /// Keys whose press we took. Their repeats and release belong to us too.
    private var held: Set<Int> = []

    /// - volumeHasTarget: whether a volume key can reach a player right now
    /// - Returns: whether to take the event away from macOS, and the command to run, if any
    mutating func handle(_ press: MediaKeyPress, volumeHasTarget: () -> Bool) -> (take: Bool, command: MediaKeyEvent?) {
        guard let event = press.event else { return (false, nil) }
        if !press.isDown {
            return (held.remove(press.keyCode) != nil || !event.isVolume, nil)
        }
        if press.isRepeat && held.contains(press.keyCode) {
            // Holding a key repeats only the volume steps
            return (true, event == .volumeUp || event == .volumeDown ? event : nil)
        }
        // Without a player to control, the volume keys keep working for the Mac
        if event.isVolume && !(redirectsVolume && volumeHasTarget()) { return (false, nil) }
        held.insert(press.keyCode)
        return (true, press.isRepeat && !event.isVolume ? nil : event)
    }
}

/// Delegate protocol for media key events, called on the main thread
protocol MediaKeyTapDelegate: AnyObject {
    func mediaKeyTap(_ tap: MediaKeyTap, receivedEvent event: MediaKeyEvent)
    /// Quick answer needed, macOS waits for it.
    func mediaKeyTapCanControlVolume(_ tap: MediaKeyTap) -> Bool
}

/// Intercepts system media key events using a CGEvent tap. Main thread only.
final class MediaKeyTap {

    weak var delegate: MediaKeyTapDelegate?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var filter = MediaKeyFilter()

    init(delegate: MediaKeyTapDelegate) {
        self.delegate = delegate
    }

    deinit {
        stop()
    }

    func setInterceptVolumeKeys(_ intercept: Bool) {
        filter.redirectsVolume = intercept
    }

    /// Whether macOS really delivers events to us.
    var isActive: Bool {
        guard let tap = eventTap else { return false }
        return CGEvent.tapIsEnabled(tap: tap)
    }

    @discardableResult
    func start() -> Bool {
        if isActive { return true }
        stop()

        // System-defined events (media keys are NX_SYSDEFINED = 14)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: 1 << 14,
            callback: MediaKeyTap.eventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque() // stop() in deinit ends the callbacks
        ) else {
            NSLog("Conduct: no event tap, is the Accessibility permission granted?")
            return false
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
        return true
    }

    func stop() {
        guard let tap = eventTap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source = runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        eventTap = nil
        runLoopSource = nil
    }

    // MARK: - Event Tap Callback

    private static let eventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        let pass = Unmanaged.passUnretained(event)
        guard let userInfo = userInfo else { return pass }
        let tap = Unmanaged<MediaKeyTap>.fromOpaque(userInfo).takeUnretainedValue()

        // macOS switches a tap off when it was too slow or lost its permission.
        // Without the permission, insisting on it could block the keyboard.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if AXIsProcessTrusted(), let port = tap.eventTap {
                CGEvent.tapEnable(tap: port, enable: true)
            }
            return pass
        }

        // subtype 8 = media keys
        guard type.rawValue == 14, !SystemMediaKey.isOurs(event), let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == 8 else {
            return pass
        }
        let (take, command) = tap.filter.handle(MediaKeyPress(data1: nsEvent.data1)) {
            tap.delegate?.mediaKeyTapCanControlVolume(tap) ?? false
        }
        if let command = command {
            DispatchQueue.main.async { tap.delegate?.mediaKeyTap(tap, receivedEvent: command) }
        }
        return take ? nil : pass
    }
}
