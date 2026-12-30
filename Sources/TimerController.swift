import SwiftUI

@MainActor final class TimerController: ObservableObject {
    @Published private(set) var session: Session? {
        didSet {
            if let session {
                defaults.set(try? JSONEncoder().encode(session), forKey: "session.v1")
            } else {
                defaults.removeObject(forKey: "session.v1")
            }
        }
    }
    @Published var preferences: ReminderPreferences {
        didSet {
            defaults.set(try? JSONEncoder().encode(preferences), forKey: "preferences.v1")
            if preferences.showInMenuBar != oldValue.showInMenuBar { updateMenuBar() }
            if preferences.notifications && !oldValue.notifications { onRequestNotifications?() }
            if let centerTimer, preferences.centerSeconds != oldValue.centerSeconds {
                let difference = preferences.centerSeconds - oldValue.centerSeconds
                centerTimer.fireDate = centerTimer.fireDate.addingTimeInterval(TimeInterval(difference))
            }
            if session?.stage == .counting,
               preferences.countdownDisplay != oldValue.countdownDisplay || preferences.leadMinutes != oldValue.leadMinutes {
                reconcile()
            }
            if preferences.countdownCorner != oldValue.countdownCorner && presented?.stage == .counting {
                onPresentation?(presented)
            }
            if !preferences.keepInCorner && session?.stage == .corner { dismiss() }
        }
    }

    var onPresentation: ((Session?) -> Void)?
    var onMenuBarChange: ((_ enabled: Bool, _ deadline: Date?) -> Void)?
    var onExpiry: ((Session, Expiry) -> Void)?
    var onRequestNotifications: (() -> Void)?

    private let defaults: UserDefaults
    private var visibleSince: Date?
    private var deadlineTimer: Timer?
    private var centerTimer: Timer?
    private var presented: Session?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.session = defaults.data(forKey: "session.v1").flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
        self.preferences = defaults.data(forKey: "preferences.v1").flatMap {
            try? JSONDecoder().decode(ReminderPreferences.self, from: $0)
        } ?? ReminderPreferences()
    }

    @discardableResult func start(deadline: Date, now: Date = Date()) -> Bool {
        guard session == nil, deadline > now else { return false }
        session = Session(deadline: deadline)
        if preferences.notifications { onRequestNotifications?() }
        reconcile(now: now)
        return true
    }

    func dismiss() {
        session = nil
        reconcile()
    }

    func handleCommand(_ arguments: [String], now: Date = Date()) -> CommandReply {
        do {
            switch try TimerCommand.parse(arguments, now: now) {
            case .stop:
                guard session != nil else { return CommandReply(code: 0, message: "当前没有计时。") }
                dismiss()
                return CommandReply(code: 0, message: "已停止计时。")
            case let .start(deadline, force):
                // Validate before replacing. Both operations run in one turn of the main actor.
                if force && session != nil { dismiss() }
                guard start(deadline: deadline, now: now) else {
                    let reason: String
                    if let session, session.stage == .counting, session.deadline > now {
                        reason = "已有计时，剩余 \(TimeLabel.remaining(until: session.deadline, now: now))。"
                    } else {
                        reason = "已有待关闭的提醒。"
                    }
                    return CommandReply(code: 3, message: reason + "如需替换，请使用 --start --f。")
                }
                return CommandReply(code: 0, message: "已开始计时，将于 \(deadline.formatted(date: .numeric, time: .standard)) 到点。")
            }
        } catch {
            return CommandReply(code: 2, message: error.localizedDescription)
        }
    }

    func desktopChanged(visibleSince: Date?, now: Date = Date()) {
        self.visibleSince = visibleSince
        reconcile(now: now)
    }

    func reconcile(now: Date = Date()) {
        defer { updateMenuBar() }
        deadlineTimer?.invalidate()
        deadlineTimer = nil
        guard let visibleSince, var active = session else {
            present(nil)
            return
        }
        if active.stage == .counting {
            guard let expiry = Expiry.classify(deadline: active.deadline, now: now, visibleSince: visibleSince) else {
                var next = active.deadline
                var showCountdown = false
                switch preferences.countdownDisplay {
                case .nearDeadline:
                    let threshold = active.deadline.addingTimeInterval(-TimeInterval(preferences.leadMinutes * 60))
                    showCountdown = now >= threshold
                    if !showCountdown { next = threshold }
                case .fromStart:
                    showCountdown = true
                case .off:
                    break
                }
                deadlineTimer = schedule(at: next) { [weak self] in self?.reconcile() }
                present(showCountdown ? active : nil)
                return
            }
            active.stage = .center
            session = active
            present(active)
            onExpiry?(active, expiry)
        } else {
            present(active)
        }
    }

    private func updateMenuBar() {
        let counting = visibleSince != nil && session?.stage == .counting
        onMenuBarChange?(preferences.showInMenuBar, counting ? session?.deadline : nil)
    }

    private func present(_ next: Session?) {
        guard presented != next else { return }
        centerTimer?.invalidate()
        centerTimer = nil
        presented = next
        onPresentation?(next)
        if let next, next.stage == .center {
            centerTimer = schedule(at: Date().addingTimeInterval(TimeInterval(preferences.centerSeconds))) { [weak self] in
                guard let self, var current = self.session, current == next else { return }
                if self.preferences.keepInCorner {
                    current.stage = .corner
                    self.session = current
                    self.present(current)
                } else {
                    self.dismiss()
                }
            }
        }
    }

    private func schedule(at date: Date, action: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(fire: date, interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { action() }
        }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}
