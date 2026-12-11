import AppKit

@MainActor final class CountdownStatusItem {
    private let menu = NSMenu()
    private var item: NSStatusItem?
    private var refreshTimer: Timer?

    init(menuDelegate: NSMenuDelegate) {
        menu.delegate = menuDelegate
    }

    func update(enabled: Bool, deadline: Date?) {
        refreshTimer?.invalidate()
        refreshTimer = nil
        guard enabled else {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }

        if item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.menu = menu
            item.button?.image = NSImage(systemSymbolName: "timer", accessibilityDescription: Brand.name)
            item.button?.imagePosition = .imageLeading
            item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            self.item = item
        }

        let now = Date()
        guard let deadline, deadline > now else {
            item?.button?.title = ""
            return
        }
        refreshTitle(until: deadline, now: now)
        let next = TimeLabel.tickStart(until: deadline, now: now).addingTimeInterval(1)
        let timer = Timer(fire: next, interval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshTitle(until: deadline, now: Date()) }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func refreshTitle(until deadline: Date, now: Date) {
        item?.button?.title = deadline > now ? " " + TimeLabel.remaining(until: deadline, now: now, compact: true) : ""
    }
}
