import Foundation

enum ReminderText {
    static let title = "Time to train"

    struct Slot: Sendable {
        let sessionID: UUID
        let day: TrainingDay
        let hour: Int
        let minute: Int
        let body: String
    }

    static func slots(data: TrainingData, now: Date, hour: Int, minute: Int, goalMinutes: Int,
                      calendar: Calendar = .current) -> [Slot] {
        guard let schedule = data.activeSchedule else { return [] }
        let today = TrainingDay(now, calendar: calendar)
        let upcomingDays = Set(schedule.entries.map(\.day)).filter { $0 >= today }.sorted()
        return upcomingDays.compactMap { day in
            guard let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day.date(in: calendar)),
                  time > now, TrainingDay(time, calendar: calendar) == day else { return nil }
            let pending = data.scheduledSessions(on: time, calendar: calendar)
            guard let next = pending.first else { return nil }
            let message = pending.count > 1
                ? String(localized: "\(pending.count) workouts are on your training calendar today.")
                : body(nextSession: next.session, week: data.usesSavedPlans ? nil : next.week,
                       streak: 0, goalMinutes: goalMinutes, lowImpact: data.profile.lowImpact)
            return Slot(sessionID: next.session.id, day: day, hour: calendar.component(.hour, from: time),
                        minute: calendar.component(.minute, from: time), body: message)
        }
    }

    /// Notification body for the next scheduled reminder.
    static func body(nextSession: ProgramSession?, week: Int?, streak: Int, goalMinutes: Int, lowImpact: Bool = false) -> String {
        var text: String
        if let session = nextSession {
            text = session.kind == .benchmark
                ? "Your re-test is up next."
                : "Next up: \(session.displayTitle(lowImpact: lowImpact))\(week.map { " · Week \($0)" } ?? "")."
        } else {
            text = "Get your \(goalMinutes) minutes in today."
        }
        if streak > 1 { text += " Keep your \(streak)-day streak going." }
        return text
    }
}
