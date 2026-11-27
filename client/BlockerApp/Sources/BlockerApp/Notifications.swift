import BlockerCore
import Foundation
import UserNotifications

final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    private let center: UNUserNotificationCenter?
    private let acknowledge: @MainActor (UUID, UUID) async -> Void
    private static let category = "blocker.request"
    private static let action = "blocker.acknowledge"

    init(acknowledge: @escaping @MainActor (UUID, UUID) async -> Void) {
        self.acknowledge = acknowledge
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
                    id = notificationID(item.id, poke: poke)
                    let name = snapshot.name(item.requesterId)
                    content.title = poke ? "Reminder from \(name)" : "New blocker from \(name)"
                    content.body = item.description
                    if item.acknowledgedAt == nil {
                        content.categoryIdentifier = Self.category
                        content.userInfo = ["id": item.id.uuidString, "workspace": snapshot.workspaceId.uuidString]
                    }
                case .hourly(let count):
                    id = "hourly"
                    content.title = "Blockers waiting on you"
                    content.body = "\(count) open \(count == 1 ? "request" : "requests"). See the Blocker menu."
                }
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
            }
            return true
        } catch {
            return false
        }
    }

    func clear(_ id: UUID) {
        let ids = [notificationID(id, poke: false), notificationID(id, poke: true)]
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

    private func notificationID(_ id: UUID, poke: Bool) -> String {
        id.uuidString + (poke ? ".poke" : ".new")
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        guard response.actionIdentifier == Self.action,
              let id = (info["id"] as? String).flatMap(UUID.init(uuidString:)),
              let workspace = (info["workspace"] as? String).flatMap(UUID.init(uuidString:))
        else {
            completionHandler()
            return
        }
        Task { @MainActor in
            await acknowledge(id, workspace)
            completionHandler()
        }
    }
}
