import Foundation

/// Logged work for exercises that train one muscle, including supporting work.
struct MuscleProgress: Sendable {
    struct Totals: Sendable {
        var sets = 0
        var reps = 0
        var load = 0.0
        var setSeconds: TimeInterval = 0

        mutating func add(reps: Int, load: Double, seconds: TimeInterval) {
            sets += 1
            self.reps += reps
            self.load += load
            setSeconds += seconds
        }
    }

    struct Day: Identifiable, Sendable {
        let date: Date
        var load = 0.0
        var setSeconds: TimeInterval = 0

        var id: Date { date }
        var loadPerMinute: Double { load / (setSeconds / 60) }
    }

    struct ExerciseSummary: Identifiable, Sendable {
        let exercise: Exercise
        var totals = Totals()

        var id: String { exercise.id }
    }

    private(set) var totals = Totals()
    private(set) var workoutCount = 0
    private(set) var days: [Day] = []
    private(set) var exercises: [ExerciseSummary] = []

    init(muscle: Muscle, workouts: [CompletedWorkout], weeks: Int, now: Date, units: UnitSystem,
         library: ExerciseLibrary = .bundled, calendar: Calendar = .current) {
        let start = MuscleBalance.windowStart(weeks: weeks, now: now)
        var byDate: [Date: Day] = [:]
        var byExercise: [String: ExerciseSummary] = [:]

        for workout in workouts where workout.date >= start && workout.date <= now {
            let day = calendar.startOfDay(for: workout.date)
            var hasMatchingSets = false
            for set in workout.log where !set.skipped {
                guard let result = set.result,
                      let exercise = library.exercise(id: set.exerciseID), exercise.kind != .mobility,
                      MuscleMap.muscles(for: exercise)[muscle] != nil else { continue }

                hasMatchingSets = true
                let reps = max(0, result.reps ?? 0)
                let weight = workout.weightForDisplay(result.weight ?? 0, in: units)
                let load = weight.isFinite && weight > 0 ? Double(reps) * weight : 0
                let seconds = max(0, set.endedAt.timeIntervalSince(set.startedAt))
                totals.add(reps: reps, load: load, seconds: seconds)
                byExercise[exercise.id, default: ExerciseSummary(exercise: exercise)]
                    .totals.add(reps: reps, load: load, seconds: seconds)
                if load > 0, seconds > 0 {
                    byDate[day, default: Day(date: day)].load += load
                    byDate[day, default: Day(date: day)].setSeconds += seconds
                }
            }
            if hasMatchingSets { workoutCount += 1 }
        }

        days = byDate.values.sorted { $0.date < $1.date }
        exercises = byExercise.values.sorted {
            $0.totals.sets == $1.totals.sets ? $0.id < $1.id : $0.totals.sets > $1.totals.sets
        }
    }
}
