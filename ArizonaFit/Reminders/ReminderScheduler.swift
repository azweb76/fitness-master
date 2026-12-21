import Foundation
import UserNotifications

/// The daily training reminder and weekday desk-break nudges. Opt-in from Settings.
/// Scheduling runs one request at a time so overlapping refreshes can't leave stale slots behind.
enum ReminderScheduler {
    static let identifier = "daily-training-reminder"
    static let testIdentifier = "test-reminder"
    private static let scheduledPrefix = "scheduled-training-"
    static let deskBreakPrefix = "desk-break-"

    static func trainingRequest(for identifier: String, action: String) -> IntentRouter.Request? {
        guard action == UNNotificationDefaultActionIdentifier else { return nil }
        if identifier == Self.identifier { return .openTrainingReminder(sessionID: nil) }
        guard identifier.hasPrefix(scheduledPrefix),
              let id = UUID(uuidString: String(identifier.dropFirst(scheduledPrefix.count))) else { return nil }
        return .openTrainingReminder(sessionID: id)
    }

    /// Asks for permission; false when denied.
    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound, .badge])
            } catch {
                DiagnosticLog.shared.record("notifications: permission request failed: \(error.localizedDescription)")
                return false
            }
        }
    }

    /// True when the user has turned notifications off for the app.
    static func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// Replaces the pending reminder to match `settings`. The body is refreshed whenever the app is opened.
    static func apply(_ settings: ReminderSettings, body: String) async {
        await ReminderQueue.shared.run {
            let center = UNUserNotificationCenter.current()
            await clearTrainingReminders(in: center)
            guard settings.isEnabled else { return }
            let content = UNMutableNotificationContent()
            content.title = ReminderText.title
            content.body = body
            content.sound = .default
            var components = DateComponents()
            components.hour = settings.hour
            components.minute = settings.minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            await add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger), to: center)
        }
    }

    static func apply(_ settings: ReminderSettings, slots: [ReminderText.Slot]) async {
        await ReminderQueue.shared.run {
            let center = UNUserNotificationCenter.current()
            await clearTrainingReminders(in: center)
            guard settings.isEnabled else { return }
            for slot in slots.prefix(28) {
                let content = UNMutableNotificationContent()
                content.title = ReminderText.title
                content.body = slot.body
                content.sound = .default
                let components = DateComponents(calendar: Calendar(identifier: .gregorian),
                                               year: slot.day.year, month: slot.day.month, day: slot.day.day,
                                               hour: slot.hour, minute: slot.minute)
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                let id = scheduledPrefix + slot.sessionID.uuidString
                await add(UNNotificationRequest(identifier: id, content: content, trigger: trigger), to: center)
            }
        }
    }

    private static func clearTrainingReminders(in center: UNUserNotificationCenter) async {
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers:
            [identifier] + pending.map(\.identifier).filter { $0.hasPrefix(scheduledPrefix) })
    }

    /// Replaces the weekly desk-break nudges to match `settings`.
    static func applyDeskBreaks(_ settings: DeskBreakSettings) async {
        await ReminderQueue.shared.run {
            let center = UNUserNotificationCenter.current()
            let pending = await center.pendingNotificationRequests()
            center.removePendingNotificationRequests(withIdentifiers:
                pending.map(\.identifier).filter { $0.hasPrefix(deskBreakPrefix) })
            let today = Calendar.current.component(.weekday, from: Date())
            for slot in DeskBreakSchedule.slots(for: settings, startingFrom: today) {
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
                await add(UNNotificationRequest(identifier: id, content: content, trigger: trigger), to: center)
            }
        }
    }

    /// Sends one reminder in a few seconds, so the user can check that notifications reach them.
    static func sendTest(body: String) async -> Bool {
        guard await requestPermission() else { return false }
        let content = UNMutableNotificationContent()
        content.title = ReminderText.title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        await add(UNNotificationRequest(identifier: testIdentifier, content: content, trigger: trigger),
                  to: UNUserNotificationCenter.current())
        return true
    }

    /// One notification at `date` (replacing any earlier one with the same identifier). False when notifications are off.
    static func scheduleOnce(identifier: String, at date: Date, title: String, body: String) async -> Bool {
        guard await requestPermission() else { return false }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(date.timeIntervalSinceNow, 5), repeats: false)
        await add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger), to: center)
        return true
    }

    private static func add(_ request: UNNotificationRequest, to center: UNUserNotificationCenter) async {
        do {
            try await center.add(request)
        } catch {
            DiagnosticLog.shared.record("notifications: couldn't schedule \(request.identifier): \(error.localizedDescription)")
        }
    }
}

/// Runs scheduling jobs one after another.
actor ReminderQueue {
    static let shared = ReminderQueue()
    private var last: Task<Void, Never>?

    func run(_ job: @escaping @Sendable () async -> Void) async {
        let previous = last
        let task = Task {
            await previous?.value
            await job()
        }
        last = task
        await task.value
    }
}

/// Presents foreground banners and routes training reminder taps to the app.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NotificationPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let request = ReminderScheduler.trainingRequest(for: response.notification.request.identifier,
                                                              action: response.actionIdentifier) else { return }
        await MainActor.run { IntentRouter.shared.pending = request }
    }
}
