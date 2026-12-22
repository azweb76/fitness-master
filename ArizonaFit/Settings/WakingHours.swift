import Foundation

struct WakingHours: RawRepresentable, Equatable {
    // Keep the existing defaults key so saved schedules carry over.
    static let storageKey = "nutrition.wakingHours"
    static let suggestedWakeMinute = 7 * 60
    static let suggestedBedMinute = 23 * 60
    private static let minutesPerDay = 24 * 60

    let wakeMinute: Int
    let bedMinute: Int

    init?(wakeMinute: Int, bedMinute: Int) {
        let valid = 0..<Self.minutesPerDay
        guard valid.contains(wakeMinute), valid.contains(bedMinute), wakeMinute != bedMinute else { return nil }
        self.wakeMinute = wakeMinute
        self.bedMinute = bedMinute
    }

    init?(rawValue: Int) {
        self.init(wakeMinute: rawValue / Self.minutesPerDay, bedMinute: rawValue % Self.minutesPerDay)
    }

    var rawValue: Int { wakeMinute * Self.minutesPerDay + bedMinute }

    func window(at now: Date, calendar: Calendar) -> DateInterval? {
        let today = calendar.startOfDay(for: now)
        guard let wakeToday = date(at: wakeMinute, on: today, calendar: calendar) else { return nil }
        let dayOffset = now < wakeToday ? -1 : 0
        let bedDayOffset = dayOffset + (bedMinute < wakeMinute ? 1 : 0)
        guard let wakeDay = calendar.date(byAdding: .day, value: dayOffset, to: today),
              let bedDay = calendar.date(byAdding: .day, value: bedDayOffset, to: today),
              let wake = date(at: wakeMinute, on: wakeDay, calendar: calendar),
              let bed = date(at: bedMinute, on: bedDay, calendar: calendar), bed > wake else { return nil }
        return DateInterval(start: wake, end: bed)
    }

    static func expectedProgress(at now: Date, in window: DateInterval) -> Double {
        min(1, max(0, now.timeIntervalSince(window.start) / window.duration))
    }

    private func date(at minute: Int, on day: Date, calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day)
    }
}
