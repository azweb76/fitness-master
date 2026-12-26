import Foundation

/// What the watch complication shows, written by the watch app into the shared App Group.
struct WatchWidgetSnapshot: Codable, Hashable, Sendable {
    var today: WatchToday?
    var nextTitle: String?

    static let appGroup = "group.com.danclayton.ArizonaFit"
    static let complicationKind = "ArizonaFitGoal"
    static let key = "watchWidgetSnapshot"

    static let placeholder = WatchWidgetSnapshot(
        today: WatchToday(day: Date(), minutes: 18, goalMinutes: 30, streak: 5), nextTitle: "Strength A")

    /// Numbers for `now`: on a new day the minutes start again from zero (the streak is kept until the app updates it).
    func resolved(now: Date, calendar: Calendar = .current) -> WatchWidgetSnapshot {
        guard let today, !calendar.isDate(today.day, inSameDayAs: now) else { return self }
        var copy = self
        copy.today = WatchToday(day: calendar.startOfDay(for: now), minutes: 0,
                                goalMinutes: today.goalMinutes, streak: today.streak)
        return copy
    }

    func save(to defaults: UserDefaults?) {
        guard let defaults, let data = try? JSONFileStore<WatchWidgetSnapshot>.encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }

    static func load(from defaults: UserDefaults?) -> WatchWidgetSnapshot? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONFileStore<WatchWidgetSnapshot>.decode(data)
    }
}
