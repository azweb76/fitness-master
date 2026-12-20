import Foundation

struct TodayWeekProgress: Equatable {
    let days: Int
    let goal: Int

    init(log: TrainingLog, now: Date, goal: Int) {
        self.goal = max(1, goal)
        if let week = log.calendar.dateInterval(of: .weekOfYear, for: now) {
            days = log.workoutDays.count { week.start <= $0 && $0 < week.end && $0 <= now }
        } else {
            days = 0
        }
    }
}
