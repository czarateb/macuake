import Foundation
import UserNotifications
import os.log

/// Posts macOS notifications for terminal activity (long commands finishing,
/// OSC 9 notifications) and routes clicks back to the tab that produced them.
final class ActivityNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ActivityNotifier()

    private static let tabIDKey = "tabID"
    private let log = OSLog(subsystem: Bundle.main.bundleIdentifier ?? "macuake", category: "Notifications")

    /// Called on the main actor with the tab ID when the user clicks a notification.
    @MainActor var onOpenTab: ((String) -> Void)?

    /// UNUserNotificationCenter needs a real app bundle; unit tests run without one.
    private var isAvailable: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    /// Install as the notification center delegate. Call at launch.
    func activate() {
        guard isAvailable else { return }
        UNUserNotificationCenter.current().delegate = self
    }

    /// Ask for permission ahead of time (e.g. when the user enables the setting).
    func requestAuthorization() {
        guard isAvailable else { return }
        Task {
            do {
                _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            } catch {
                os_log(.error, log: log, "Notification authorization failed: %{public}s", error.localizedDescription)
            }
        }
    }

    func post(title: String, body: String, tabID: String) {
        guard isAvailable else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = [Self.tabIDKey: tabID]
        // One notification per tab: a newer one replaces the previous.
        let request = UNNotificationRequest(identifier: "macuake.tab.\(tabID)", content: content, trigger: nil)
        let center = UNUserNotificationCenter.current()
        Task {
            do {
                let settings = await center.notificationSettings()
                if settings.authorizationStatus == .notDetermined {
                    _ = try await center.requestAuthorization(options: [.alert, .sound])
                }
                try await center.add(request)
            } catch {
                os_log(.error, log: log, "Posting notification failed: %{public}s", error.localizedDescription)
            }
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// macuake counts as "foreground" whenever it's active, even with the panel
    /// hidden or another tab in front — show the banner anyway.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let tabID = response.notification.request.content.userInfo[Self.tabIDKey] as? String
        else { return }
        await MainActor.run { onOpenTab?(tabID) }
    }
}
