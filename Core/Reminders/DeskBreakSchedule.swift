import Foundation

/// When desk-break nudges fire: every `intervalMinutes` after the start of the workday,
/// Monday to Friday, never at or after the end hour.
enum DeskBreakSchedule {
    struct Slot: Hashable, Sendable {
        /// Calendar weekday: 1 = Sunday … 7 = Saturday.
        var weekday: Int
        var hour: Int
        var minute: Int
    }

    static let workdays = 2...6
    /// iOS allows 64 pending notifications; leave room for the daily reminder.
    static let maxSlots = 50

    /// The weekly slots. When they don't all fit under `maxSlots`, the days starting at `today`
    /// (a calendar weekday) come first, so the next few workdays are always covered; the app
    /// reschedules each time it opens.
    static func slots(for settings: DeskBreakSettings, startingFrom today: Int = 2) -> [Slot] {
        guard settings.isEnabled, settings.intervalMinutes >= 15 else { return [] }
        let start = max(0, min(settings.startHour, 23)) * 60
        let end = max(0, min(settings.endHour, 24)) * 60
        var times: [Int] = []
        var minute = start + settings.intervalMinutes
        while minute < end {
            times.append(minute)
            minute += settings.intervalMinutes
        }
        let days = (0..<7).map { (today - 1 + $0) % 7 + 1 }.filter { workdays.contains($0) }
        let slots = days.flatMap { day in times.map { Slot(weekday: day, hour: $0 / 60, minute: $0 % 60) } }
        return Array(slots.prefix(maxSlots))
    }

    static let title = "Time for a desk break"
    static let bodies = [
        "Stand up and try the 5-minute desk reset.",
        "Roll your shoulders, tuck your chin, stretch your hips.",
        "A quick walk and a stretch will help your back.",
    ]

    static func body(for slot: Slot) -> String { bodies[(slot.hour + slot.weekday) % bodies.count] }
}
