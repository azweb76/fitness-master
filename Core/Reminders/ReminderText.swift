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
        return schedule.entries.sorted { $0.day < $1.day }.compactMap { entry in
            guard entry.day >= today,
                  let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: entry.day.date(in: calendar)),
                  time > now, TrainingDay(time, calendar: calendar) == entry.day,
                  let next = data.scheduledSession(on: time, calendar: calendar), next.session.id == entry.id else { return nil }
            return Slot(sessionID: entry.id, day: entry.day, hour: calendar.component(.hour, from: time),
                        minute: calendar.component(.minute, from: time),
                        body: body(nextSession: next.session, week: next.week, streak: 0, goalMinutes: goalMinutes,
                                   lowImpact: data.profile.lowImpact))
        }
    }

    /// Notification body for the next scheduled reminder.
    static func body(nextSession: ProgramSession?, week: Int?, streak: Int, goalMinutes: Int, lowImpact: Bool = false) -> String {
        var text: String
        if let session = nextSession {
            text = session.kind == .benchmark
                ? "Your re-test is up next."
                : "Next up: \(session.kind.suggestedTitle(lowImpact: lowImpact))\(week.map { " · Week \($0)" } ?? "")."
        } else {
            text = "Get your \(goalMinutes) minutes in today."
        }
        if streak > 1 { text += " Keep your \(streak)-day streak going." }
        return text
    }
}
