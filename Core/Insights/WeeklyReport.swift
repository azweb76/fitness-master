import Foundation

/// The Monday summary of last week: volume, records, consistency and next week's focus.
struct WeeklyReport: Hashable, Sendable {
    var weekStart: Date
    var workouts: Int
    var minutes: Double
    var sets: Int
    /// Reps × weight across weighted sets.
    var volume: Double
    /// Same numbers for the week before, for comparison.
    var previousSets: Int
    var previousVolume: Double
    var targetDays: Int
    var workoutDays: Int
    var programSessionsCompleted: Int
    var partialProgramWorkouts: Int
    var records: [String]
    /// The least-trained muscles to focus on next week.
    var focus: [Muscle]

    var consistency: Double { targetDays > 0 ? min(Double(workoutDays) / Double(targetDays), 1) : 0 }

    var volumeChange: Double? { previousVolume > 0 ? volume / previousVolume - 1 : nil }
    var setsChange: Int { sets - previousSets }

    /// The report for the week that contains `weekOf` (usually last week).
    static func make(weekOf: Date, data: TrainingData, external: [ExternalWorkout] = [],
                     library: ExerciseLibrary = .bundled, calendar: Calendar = .current) -> WeeklyReport? {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: weekOf),
              let previousStart = calendar.date(byAdding: .weekOfYear, value: -1, to: week.start) else { return nil }
        func inWeek(_ date: Date, _ start: Date, _ end: Date) -> Bool { date >= start && date < end }

        let mine = data.workouts.filter { inWeek($0.date, week.start, week.end) }
        let theirs = external.filter { inWeek($0.startDate, week.start, week.end) }
        let previous = data.workouts.filter { inWeek($0.date, previousStart, week.start) }
        let log = TrainingLog(workouts: data.workouts, calendar: calendar)
        let newCompletions = log.completedSessionIDs(before: week.end).subtracting(log.completedSessionIDs(before: week.start))
        guard !mine.isEmpty || !theirs.isEmpty || !newCompletions.isEmpty else { return nil }

        func totals(_ workouts: [CompletedWorkout]) -> (sets: Int, volume: Double) {
            (workouts.reduce(0) { $0 + $1.summary.completedSets }, workouts.reduce(0) { $0 + $1.summary.volume })
        }
        let now = totals(mine), before = totals(previous)
        let days = Set(mine.map { calendar.startOfDay(for: $0.date) } + theirs.map { calendar.startOfDay(for: $0.startDate) })
        let trends = StrengthTrends(workouts: data.workouts, library: library, calendar: calendar)
        let records = trends.personalRecords(from: week.start, to: week.end).compactMap { record -> String? in
            guard let exercise = library.exercise(id: record.exerciseID) else { return nil }
            return exercise.isWeighted
                ? String(format: "%@: est. 1RM %.0f %@", exercise.name, record.best, data.profile.units.weightUnit)
                : "\(exercise.name): \(Plural.count(Int(record.best), "rep")) in a set"
        }
        let focus = Array(MuscleBalance(workouts: data.workouts, library: library).underTrained(weeks: 4, now: week.end).prefix(3))
        return WeeklyReport(weekStart: week.start,
                            workouts: mine.count + theirs.count,
                            minutes: mine.reduce(0) { $0 + $1.minutes } + theirs.reduce(0) { $0 + $1.minutes },
                            sets: now.sets, volume: now.volume,
                            previousSets: before.sets, previousVolume: before.volume,
                            targetDays: data.profile.daysPerWeek, workoutDays: days.count,
                            programSessionsCompleted: newCompletions.count,
                            partialProgramWorkouts: mine.count { $0.programCredit?.attemptWasPartial == true },
                            records: records, focus: focus)
    }
}
