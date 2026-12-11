import AppKit
import UserNotifications

@MainActor final class NotificationService: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var message: String?
    private let center = UNUserNotificationCenter.current()
    private var authorization: Task<Bool, Never>?

    override init() {
        super.init()
        center.delegate = self
    }

    func prepare() {
        guard authorization == nil else { return }
        authorization = Task {
            defer { authorization = nil }
            do {
                let granted = try await center.requestAuthorization(options: [.alert])
                message = granted ? nil : "系统通知未获允许，可在「系统设置 → 通知」中开启。"
                return granted
            } catch {
                message = "暂时无法使用系统通知。"
                return false
            }
        }
    }

    func deliver(_ session: Session) {
        prepare()
        let permission = authorization
        Task {
            guard await permission?.value == true else { return }
            let content = UNMutableNotificationContent()
            content.title = "\(Brand.name) · 时间到了"
            content.body = "原定 \(TimeLabel.clock(session.deadline)) 到点"
            // Sound belongs to the live desktop event. Delayed system delivery stays quiet.
            do {
                try await center.add(UNNotificationRequest(identifier: session.id.uuidString, content: content, trigger: nil))
            } catch {
                message = "系统通知发送失败。"
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        completion([.banner, .list])
    }
}
