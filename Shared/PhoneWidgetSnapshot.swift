import Foundation

/// What the Home Screen and Lock Screen widgets show, written by the app into the shared App Group.
/// Compiled into the app and the widget extension.
struct PhoneWidgetSnapshot: Codable, Hashable, Sendable {
    static let appGroup = "group.com.danclayton.ArizonaFit"
    static let key = "phoneWidgetSnapshot"
    static let widgetKind = "ArizonaFitToday"

    var updatedAt: Date
    var streak: Int
    var minutesToday: Double
    var goalMinutes: Int
    /// Today's coaching recommendation, written by the phone app.
    var nextWorkout: String?
    var nextWorkoutDetail: String?
    var readinessScore: Int?
    /// "Train as planned".
    var readinessTitle: String?
    var recommendationExpiresAt: Date?

    func hasRecommendation(on date: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDate(updatedAt, inSameDayAs: date) && (recommendationExpiresAt.map { date < $0 } ?? true)
    }

    var goalProgress: Double { goalMinutes > 0 ? min(minutesToday / Double(goalMinutes), 1) : 0 }

    /// Minutes count only on the day they were saved.
    func minutes(on date: Date, calendar: Calendar = .current) -> Double {
        calendar.isDate(updatedAt, inSameDayAs: date) ? minutesToday : 0
    }

    static let placeholder = PhoneWidgetSnapshot(updatedAt: Date(), streak: 5, minutesToday: 18, goalMinutes: 30,
                                                 nextWorkout: "Strength A", nextWorkoutDetail: "25 min · 4 exercises",
                                                 readinessScore: 72, readinessTitle: "Ready to push")

    func save(defaults: UserDefaults? = UserDefaults(suiteName: PhoneWidgetSnapshot.appGroup)) {
        guard let defaults, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }

    static func load(defaults: UserDefaults? = UserDefaults(suiteName: PhoneWidgetSnapshot.appGroup)) -> PhoneWidgetSnapshot? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(PhoneWidgetSnapshot.self, from: data)
    }
}
