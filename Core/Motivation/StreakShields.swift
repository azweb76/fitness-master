import Foundation

/// The streak with streak shields. Worked out from history alone, so it syncs and never needs saving.
///
/// - One rest day between workout days is always free.
/// - Each calendar week with 3 or more workout days earns a shield, up to 2 banked.
/// - Each missed day past the free rest day uses a shield. With no shield left, the streak ends.
struct StreakStatus: Hashable, Sendable {
    /// Workout days in the current streak.
    var days: Int
    /// Shields banked now.
    var shields: Int
    /// Longest streak ever.
    var best: Int
    /// Past days a shield covered, oldest first.
    var shieldDays: [Date]
    /// The first day each streak length was reached, for badges.
    var reachedOn: [Int: Date]

    static let empty = StreakStatus(days: 0, shields: 0, best: 0, shieldDays: [], reachedOn: [:])
}

enum StreakShields {
    /// Workout days in one calendar week that earn a shield.
    static let workoutDaysPerShield = 3
    /// Most shields that can be banked.
    static let maxBanked = 2
}

extension TrainingLog {
    func streakStatus(now: Date) -> StreakStatus {
        let days = workoutDays
        guard let first = days.first else { return .empty }
        let today = calendar.startOfDay(for: now)
        let trained = Set(days)
        var status = StreakStatus.empty
        var lastWorkout: Date?
        /// Missed days already covered by shields since the last workout.
        var covered = 0
        var daysThisWeek = 0
        var day = first
        while day <= today {
            if trained.contains(day) {
                status.days += 1
                lastWorkout = day
                covered = 0
                daysThisWeek += 1
                status.best = max(status.best, status.days)
                if status.reachedOn[status.days] == nil { status.reachedOn[status.days] = day }
            } else if day < today, status.days > 0, let last = lastWorkout,
                      dayGap(from: last, to: day) >= 2 + covered {
                // A whole day passed with no workout, past the free rest day.
                if status.shields > 0 {
                    status.shields -= 1
                    covered += 1
                    status.shieldDays.append(day)
                } else {
                    status.days = 0
                    lastWorkout = nil
                    covered = 0
                }
            }
            guard let after = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            let next = calendar.startOfDay(for: after)
            // A finished week earns a shield.
            if next <= today, weekStart(of: next) != weekStart(of: day) {
                if daysThisWeek >= StreakShields.workoutDaysPerShield {
                    status.shields = min(status.shields + 1, StreakShields.maxBanked)
                }
                daysThisWeek = 0
            }
            day = next
        }
        return status
    }

    private func weekStart(of day: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day
    }
}
