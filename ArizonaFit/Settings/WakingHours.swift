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

    func expectedProgressToday(at now: Date, calendar: Calendar) -> Double? {
        guard let day = calendar.dateInterval(of: .day, for: now),
              let yesterday = calendar.date(byAdding: .day, value: -1, to: day.start) else { return nil }
        // An overnight schedule can contribute awake time on both sides of today's sleep.
        let awake = [yesterday, day.start].compactMap { wakeDay in
            window(startingOn: wakeDay, calendar: calendar)?.intersection(with: day)
        }
        let total = awake.reduce(0) { $0 + $1.duration }
        guard total > 0 else { return nil }
        let elapsed = awake.reduce(0) { sum, interval in
            sum + max(0, min(now, interval.end).timeIntervalSince(interval.start))
        }
        return elapsed / total
    }

    private func window(startingOn wakeDay: Date, calendar: Calendar) -> DateInterval? {
        let bedDayOffset = bedMinute < wakeMinute ? 1 : 0
        guard let bedDay = calendar.date(byAdding: .day, value: bedDayOffset, to: wakeDay),
              let wake = date(at: wakeMinute, on: wakeDay, calendar: calendar),
              let bed = date(at: bedMinute, on: bedDay, calendar: calendar), bed > wake else { return nil }
        return DateInterval(start: wake, end: bed)
    }

    private func date(at minute: Int, on day: Date, calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day)
    }
}
