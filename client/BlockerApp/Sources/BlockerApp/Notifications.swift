import BlockerCore
import Foundation
import UserNotifications

enum DesktopNotificationStyle: Equatable {
    case unavailable, notRequested, off, centerOnly, temporary, persistent

    var label: String {
        switch self {
        case .unavailable: "Unavailable"
        case .notRequested: "Permission needed"
        case .off: "Off"
        case .centerOnly: "Notification Center only"
        case .temporary: "Temporary"
        case .persistent: "Persistent"
        }
    }
}

final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    private let center: UNUserNotificationCenter?
    private let acknowledge: @MainActor (NotificationDestination) async -> Void
    private let open: @MainActor (NotificationDestination) -> Void
    private static let category = "blocker.request"
    private static let action = "blocker.acknowledge"

    init(acknowledge: @escaping @MainActor (NotificationDestination) async -> Void,
         open: @escaping @MainActor (NotificationDestination) -> Void) {
        self.acknowledge = acknowledge
        self.open = open
        center = Bundle.main.bundleURL.pathExtension == "app" ? .current() : nil
        super.init()
    }

    func install() {
        guard let center else { return }
        center.delegate = self
        let action = UNNotificationAction(
            identifier: Self.action, title: "Acknowledge", options: [.authenticationRequired]
        )
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [action], intentIdentifiers: [], options: [])
        ])
    }

    func requestPermission() async -> String {
        guard let center else { return "Open the packaged Blocker.app to enable notifications." }
        do {
            let allowed = try await center.requestAuthorization(options: [.alert, .sound])
            return allowed ? "Notifications enabled." : "Allow Blocker in System Settings → Notifications."
        } catch {
            return "macOS could not enable notifications."
        }
    }

    func presentationStyle() async -> DesktopNotificationStyle {
        guard let center else { return .unavailable }
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined { return .notRequested }
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return .off }
        guard settings.alertSetting == .enabled else { return .centerOnly }
        switch settings.alertStyle {
        case .none: return .centerOnly
        case .banner: return .temporary
        case .alert: return .persistent
        @unknown default: return .centerOnly
        }
    }

    func deliver(_ alerts: [Alert], snapshot: Snapshot) async -> Bool {
        guard !alerts.isEmpty, let center else { return false }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return false
        }
        do {
            for alert in alerts {
                guard !Task.isCancelled else { return false }
                let id: String
                let content = UNMutableNotificationContent()
                content.sound = .default
                switch alert {
                case .newRequest(let item), .poke(let item):
                    let poke: Bool
                    if case .poke = alert { poke = true } else { poke = false }
                    id = item.id.uuidString
                    clear(item.id)
                    let name = snapshot.name(item.requesterId)
                    content.title = poke ? "Reminder from \(name)" : "New blocker from \(name)"
                    content.body = item.description
                    content.userInfo = NotificationDestination(
                        workspaceID: snapshot.workspaceId, recipientID: snapshot.viewerId, blockerID: item.id
                    ).userInfo
                    if item.acknowledgedAt == nil { content.categoryIdentifier = Self.category }
                case .hourly(let count):
                    id = "hourly"
                    clearHourly()
                    content.title = "Blockers waiting on you"
                    content.body = "\(count) open \(count == 1 ? "request" : "requests"). Open your inbox to review."
                    content.userInfo = NotificationDestination(workspaceID: snapshot.workspaceId, recipientID: snapshot.viewerId).userInfo
                }
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
            }
            return true
        } catch {
            return false
        }
    }

    func clear(_ id: UUID) {
        let ids = [id.uuidString, id.uuidString + ".new", id.uuidString + ".poke"]
        center?.removeDeliveredNotifications(withIdentifiers: ids)
        center?.removePendingNotificationRequests(withIdentifiers: ids)
    }

    func clearHourly() {
        center?.removeDeliveredNotifications(withIdentifiers: ["hourly"])
        center?.removePendingNotificationRequests(withIdentifiers: ["hourly"])
    }

    func clearAll() {
        center?.removeAllDeliveredNotifications()
        center?.removeAllPendingNotificationRequests()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        guard let destination = NotificationDestination(userInfo: response.notification.request.content.userInfo),
              action == UNNotificationDefaultActionIdentifier || action == Self.action else {
            completionHandler()
            return
        }
        Task { @MainActor in
            if action == Self.action {
                await acknowledge(destination)
            } else {
                open(destination)
            }
            completionHandler()
        }
    }
}
