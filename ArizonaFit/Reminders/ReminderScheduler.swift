import Foundation
import UserNotifications

/// One repeating local notification at the chosen time. Opt-in from Settings.
enum ReminderScheduler {
    static let identifier = "daily-training-reminder"

    /// Asks for permission; false when denied.
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Replaces the pending reminder to match `settings`. The body is refreshed whenever the app is opened.
    static func apply(_ settings: ReminderSettings, body: String) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard settings.isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = ReminderText.title
        content.body = body
        content.sound = .default
        var components = DateComponents()
        components.hour = settings.hour
        components.minute = settings.minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
    }

    static let deskBreakPrefix = "desk-break-"

    /// Replaces the weekly desk-break nudges to match `settings`.
    static func applyDeskBreaks(_ settings: DeskBreakSettings) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers:
            pending.map(\.identifier).filter { $0.hasPrefix(deskBreakPrefix) })
        for slot in DeskBreakSchedule.slots(for: settings) {
            let content = UNMutableNotificationContent()
            content.title = DeskBreakSchedule.title
            content.body = DeskBreakSchedule.body(for: slot)
            content.sound = .default
            var components = DateComponents()
            components.weekday = slot.weekday
            components.hour = slot.hour
            components.minute = slot.minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            let id = "\(deskBreakPrefix)\(slot.weekday)-\(slot.hour)-\(slot.minute)"
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}
