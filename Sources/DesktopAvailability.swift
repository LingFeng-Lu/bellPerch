import AppKit

/// Combine the separate power, display and login-session events. A wake alone
/// does not mean the user can already see a reminder.
@MainActor final class DesktopAvailability: NSObject {
    private var sleeping = false
    private var screensOff = false
    private var switchedAway = false
    private var locked = false
    private(set) var visibleSince = Date()
    var onChange: (() -> Void)?

    var isVisible: Bool { !sleeping && !screensOff && !switchedAway && !locked }

    override init() {
        super.init()
        readSession()
        screensOff = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(changed(_:)), name: name, object: nil)
        }
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(changed(_:)), name: .init(name), object: nil)
        }
    }

    private func readSession() {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return }
        locked = session["CGSSessionScreenIsLocked"] as? Bool ?? false
        switchedAway = !(session[kCGSessionOnConsoleKey as String] as? Bool ?? true)
    }

    @objc private func changed(_ note: Notification) {
        let before = isVisible
        switch note.name {
        case NSWorkspace.willSleepNotification: sleeping = true
        case NSWorkspace.didWakeNotification:
            sleeping = false
            screensOff = CGDisplayIsAsleep(CGMainDisplayID()) != 0
            readSession()
        case NSWorkspace.screensDidSleepNotification: screensOff = true
        case NSWorkspace.screensDidWakeNotification:
            screensOff = false
            readSession()
        case NSWorkspace.sessionDidResignActiveNotification: switchedAway = true
        case NSWorkspace.sessionDidBecomeActiveNotification: readSession()
        case .init("com.apple.screenIsLocked"): locked = true
        case .init("com.apple.screenIsUnlocked"): locked = false
        default: return
        }
        if before != isVisible {
            if isVisible { visibleSince = Date() }
            onChange?()
        }
    }
}
