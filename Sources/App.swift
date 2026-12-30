import SwiftUI

@main @MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let timer = TimerController()
    private let desktop = DesktopAvailability()
    private lazy var menuBar = CountdownStatusItem(menuDelegate: self)
    private lazy var notifications = NotificationService()
    private let audio = ReminderAudio()
    private lazy var reminder = ReminderWindow { [weak self] in self?.timer.dismiss() }
    private let script = ExpiryScript()
    private var commandServer: CommandServer?
    private var awaitingFirstCommand = false
    private var settingsWindow: NSWindow?
    private lazy var window: NSWindow = {
        let content = TimerPanel(timer: timer, showSettings: showSettings) { [weak self] in
            self?.window.orderOut(nil)
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = Brand.name
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }()

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMenu()
        NSApp.setActivationPolicy(.regular)
        timer.onMenuBarChange = { [weak self] enabled, deadline in
            self?.menuBar.update(enabled: enabled, deadline: deadline)
        }
        timer.onRequestNotifications = { [weak self] in self?.notifications.prepare() }
        timer.onExpiry = { [weak self] session, kind in
            guard let self else { return }
            let preferences = self.timer.preferences
            if kind == .live && preferences.sound { self.audio.play(preferences) }
            self.script.runIfEnabled(preferences)
            if preferences.notifications { self.notifications.deliver(session) }
        }
        timer.onPresentation = { [weak self] session in
            guard let self else { return }
            if session == nil { self.audio.stop() }
            self.reminder.present(session, countdownCorner: self.timer.preferences.countdownCorner)
        }
        desktop.onChange = { [weak self] in self?.refreshDesktop() }
        NotificationCenter.default.addObserver(self, selector: #selector(clockChanged), name: .NSSystemClockDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(displayChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let launchedByCLI = CommandLine.arguments.contains(CommandSocket.launchArgument)
        do {
            commandServer = try CommandServer { [weak self] arguments in
                guard let self else { return CommandReply(code: 1, message: "BellPerch 正在退出。") }
                let reply = self.timer.handleCommand(arguments)
                if self.awaitingFirstCommand { self.refreshDesktop() }
                return reply
            }
        } catch {
            NSLog("BellPerch CLI unavailable: %@", error.localizedDescription)
        }
        if launchedByCLI && commandServer != nil {
            // Allow --stop or --f to clear a saved timer before restoring an overdue reminder.
            awaitingFirstCommand = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                if self?.awaitingFirstCommand == true { self?.refreshDesktop() }
            }
        } else {
            refreshDesktop()
            if desktop.isVisible && !launchedByCLI { showWindow() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func showWindow() {
        bringForward(window)
    }

    private func bringForward(_ window: NSWindow) {
        // Let menu tracking finish before requesting keyboard focus.
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated {
                window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
                if NSApp.isHidden { NSApp.unhideWithoutActivation() }
                if window.isMiniaturized { window.deminiaturize(nil) }
                self.activateForWindow()
                window.makeKeyAndOrderFront(nil)
                window.orderFrontRegardless()
            }
        }
    }

    private func activateForWindow() {
        guard !NSApp.isActive else { return }
        guard #available(macOS 14, *) else {
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        guard !NSRunningApplication.current.activate(options: []) else { return }

        // Request activation without a reopen event, which would select the main window over Settings.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.addsToRecentItems = false
        configuration.allowsRunningApplicationSubstitution = false
        configuration.appleEvent = NSAppleEventDescriptor(
            eventClass: AEEventClass(kAEMiscStandards), eventID: AEEventID(kAEActivate),
            targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
    }

    func applicationWillTerminate(_ notification: Notification) {
        commandServer?.stop()
        script.stopOnQuit()
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        addSettings(to: menu, shortcut: "")
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let session = timer.session
        if let session, session.stage == .counting {
            menu.addItem(withTitle: "将于 \(TimeLabel.clock(session.deadline)) 到点", action: nil, keyEquivalent: "")
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "打开 \(Brand.name)", action: #selector(showWindow), keyEquivalent: "").target = self
        if session?.stage == .counting {
            menu.addItem(withTitle: "取消计时", action: #selector(cancelTimer), keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        addSettings(to: menu, shortcut: "")
    }

    @objc private func cancelTimer() {
        guard let session = timer.session, session.stage == .counting, session.deadline > Date() else { return }
        timer.dismiss()
    }

    private func addSettings(to menu: NSMenu, shortcut: String) {
        menu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: shortcut).target = self
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let view = SettingsView(timer: timer, notifications: notifications, script: script, audio: audio)
            let settings = NSWindow(contentViewController: NSHostingController(rootView: view))
            settings.title = "\(Brand.name) 设置"
            settings.styleMask = [.titled, .closable, .miniaturizable]
            settings.isReleasedWhenClosed = false
            settings.center()
            settingsWindow = settings
        }
        if let settingsWindow { bringForward(settingsWindow) }
    }

    private func refreshDesktop() {
        awaitingFirstCommand = false
        if !desktop.isVisible {
            audio.stop()
        }
        timer.desktopChanged(visibleSince: desktop.isVisible ? desktop.visibleSince : nil)
    }

    @objc private func clockChanged() { timer.reconcile() }
    @objc private func displayChanged() { reminder.position() }

    private func configureMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem(title: Brand.name, action: nil, keyEquivalent: "")
        menu.addItem(appItem)
        let appMenu = NSMenu(title: Brand.name)
        addSettings(to: appMenu, shortcut: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 \(Brand.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem()
        menu.addItem(editItem)
        let edit = NSMenu(title: "编辑")
        for (name, action, key) in [("剪切", #selector(NSText.cut(_:)), "x"), ("复制", #selector(NSText.copy(_:)), "c"),
                                     ("粘贴", #selector(NSText.paste(_:)), "v"), ("全选", #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(withTitle: name, action: action, keyEquivalent: key)
        }
        editItem.submenu = edit
        let windowItem = NSMenuItem()
        menu.addItem(windowItem)
        let windows = NSMenu(title: "窗口")
        windows.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windows
        NSApp.mainMenu = menu
    }
}
