import Foundation

struct WeeklyProgress: Sendable {
    let report: WeeklyReport?
    let goalDays: Int
    let targetDays: Int
    let targetMinutes: Int
    let strength: ExerciseTrend?
    let balanceFocus: Muscle?

    init(data: TrainingData, external: [ExternalWorkout], dailyGoalMinutes: Int, now: Date,
         calendar: Calendar = .current) {
        var recorded = data
        recorded.workouts = data.workouts.filter { $0.date <= now }
        let external = external.filter { $0.startDate <= now }
        report = WeeklyReport.make(weekOf: now, data: recorded, external: external, calendar: calendar)
        let plannedWeekdays = data.customTrainingPlans.reduce(into: Set<Int>()) { weekdays, plan in
            if data.isPlanRunning(plan, on: now, calendar: calendar) { weekdays.formUnion(plan.trainingDays) }
        }
        targetDays = plannedWeekdays.isEmpty ? (data.activeCustomPlan?.trainingDays.count ?? data.profile.daysPerWeek) : plannedWeekdays.count
        targetMinutes = targetDays * dailyGoalMinutes

        let log = TrainingLog(workouts: recorded.workouts, external: external, calendar: calendar)
        goalDays = log.goalDays(goalMinutes: dailyGoalMinutes).count {
            calendar.isDate($0, equalTo: now, toGranularity: .weekOfYear)
        }

        let cutoff = calendar.date(byAdding: .day, value: -28, to: now) ?? now
        let recent = recorded.workouts.filter { $0.date >= cutoff }
        strength = StrengthTrends(workouts: recent, calendar: calendar).trends(minimumSessions: 3).first {
            $0.points.count >= 3 && abs($0.change ?? 0) >= 0.05
        }
        let balance = MuscleBalance(workouts: recent)
        let sets = balance.sets(from: cutoff, to: now)
        let activeDays = Set(recent.lazy.filter { $0.summary.completedSets > 0 }.map { calendar.startOfDay(for: $0.date) })
        // Compare muscle groups only after repeated training shows a spread in credited sets.
        if activeDays.count >= 3, sets.values.max() ?? 0 >= 8 {
            balanceFocus = balance.underTrained(now: now).first
        } else {
            balanceFocus = nil
        }
    }
}
