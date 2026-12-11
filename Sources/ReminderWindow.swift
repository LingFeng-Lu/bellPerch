import SwiftUI

private final class ReminderContent: NSHostingView<ReminderView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class ReminderWindow {
    private let panel: NSPanel
    private var countdownCorner = CountdownCorner.bottomRight
    private var current: Session?
    private weak var display: NSScreen?
    private let close: () -> Void

    init(close: @escaping () -> Void) {
        self.close = close
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.title = "\(Brand.name) 提醒"
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovable = false
        panel.animationBehavior = .none
    }

    func present(_ session: Session?, countdownCorner: CountdownCorner) {
        self.countdownCorner = countdownCorner
        let previous = current
        current = session
        guard let session else {
            panel.orderOut(nil)
            panel.contentView = nil
            return
        }
        panel.ignoresMouseEvents = session.stage == .counting
        if previous?.id != session.id { display = NSScreen.main }
        let content = ReminderContent(rootView: ReminderView(session: session, close: close))
        content.sizingOptions = []
        panel.contentView = content
        let animate = previous?.stage == .center && session.stage == .corner && panel.isVisible
        position(animate: animate)
        panel.orderFrontRegardless()
    }

    func position(animate: Bool = false) {
        guard let current, let screen = NSScreen.screens.first(where: { $0 == display }) ?? NSScreen.main else { return }
        display = screen
        let area = screen.visibleFrame
        let size: NSSize
        let corner: CountdownCorner?
        switch current.stage {
        case .counting: (size, corner) = (NSSize(width: 160, height: 48), countdownCorner)
        case .center: (size, corner) = (ReminderView.centerSize(fitting: area.insetBy(dx: 12, dy: 12).size), nil)
        case .corner: (size, corner) = (NSSize(width: 245, height: 72), .bottomRight)
        }
        let origin: NSPoint
        if let corner {
            let left = corner == .topLeft || corner == .bottomLeft
            let top = corner == .topRight || corner == .topLeft
            origin = NSPoint(x: left ? area.minX + 18 : area.maxX - size.width - 18,
                             y: top ? area.maxY - size.height - 18 : area.minY + 33)
        } else {
            origin = NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2)
        }
        let target = NSRect(origin: NSPoint(x: origin.x.rounded(), y: origin.y.rounded()), size: size)
        if animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.36
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(target, display: true)
            }
        } else {
            panel.setFrame(target, display: true)
        }
    }
}
