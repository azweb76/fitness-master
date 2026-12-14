import Foundation

enum ReminderText {
    static let title = "Time to train"

    /// Notification body for the next scheduled reminder.
    static func body(nextSession: ProgramSession?, week: Int?, streak: Int, goalMinutes: Int) -> String {
        var text: String
        if let session = nextSession {
            text = session.kind == .benchmark
                ? "Your re-test is up next."
                : "Next up: \(session.kind.title)\(week.map { " · Week \($0)" } ?? "")."
        } else {
            text = "Get your \(goalMinutes) minutes in today."
        }
        if streak > 1 { text += " Keep your \(streak)-day streak going." }
        return text
    }
}
