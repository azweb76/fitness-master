import Foundation

/// Simple, honest patterns between training performance and sleep, time of day and readiness.
struct Correlations: Sendable {
    let workouts: [CompletedWorkout]
    /// Recovery data by day (start of day).
    var recovery: [Date: RecoveryDay] = [:]
    var library: ExerciseLibrary = .bundled
    var calendar: Calendar = .current

    struct Finding: Hashable, Identifiable, Sendable {
        var title: String
        var detail: String
        /// Performance difference between the two groups (0.08 = 8% better).
        var difference: Double
        var sampleSize: Int
        var id: String { title }
    }

    /// Performance of each workout against your usual for the same exercises (1.0 = usual, 1.08 = 8% better).
    func performance() -> [(workout: CompletedWorkout, score: Double)] {
        let trends = StrengthTrends(workouts: workouts, library: library, calendar: calendar).trends(minimumSessions: 3)
        var usual: [String: Double] = [:]
        for trend in trends { usual[trend.exerciseID] = Readiness.median(trend.points.map(\.best)) }
        return workouts.compactMap { workout in
            var ratios: [Double] = []
            var best: [String: Double] = [:]
            for set in workout.log where !set.skipped {
                guard let normal = usual[set.exerciseID], normal > 0,
                      let exercise = library.exercise(id: set.exerciseID), let reps = set.result?.reps else { continue }
                let value = exercise.isWeighted ? OneRepMax.estimate(weight: set.result?.weight ?? 0, reps: reps) : Double(reps)
                if let value { best[set.exerciseID] = max(best[set.exerciseID] ?? 0, value / normal) }
            }
            ratios = Array(best.values)
            guard !ratios.isEmpty else { return nil }
            return (workout, ratios.reduce(0, +) / Double(ratios.count))
        }
    }

    /// Findings with at least `minimum` workouts in each group and a difference of 3% or more, biggest first.
    func findings(minimum: Int = 3) -> [Finding] {
        let scored = performance()
        var results: [Finding] = []

        func compare(_ title: String, _ detail: (Double) -> String, _ split: (CompletedWorkout) -> Bool?) {
            var yes: [Double] = [], no: [Double] = []
            for (workout, score) in scored {
                guard let inGroup = split(workout) else { continue }
                if inGroup { yes.append(score) } else { no.append(score) }
            }
            guard yes.count >= minimum, no.count >= minimum else { return }
            let a = yes.reduce(0, +) / Double(yes.count), b = no.reduce(0, +) / Double(no.count)
            guard b > 0 else { return }
            let difference = a / b - 1
            guard abs(difference) >= 0.03 else { return }
            results.append(Finding(title: title, detail: detail(difference), difference: difference, sampleSize: yes.count + no.count))
        }

        compare("Sleep", { d in
            "Average performance was \(Self.percent(d)) \(d > 0 ? "higher" : "lower") in workouts logged after at least 7 hours of sleep."
        }) { workout in
            recovery[calendar.startOfDay(for: workout.date)]?.sleepHours.map { $0 >= 7 }
        }
        compare("Time of day", { d in
            "Average performance in morning workouts was \(Self.percent(d)) \(d > 0 ? "higher" : "lower") than in workouts at noon or later."
        }) { workout in
            calendar.component(.hour, from: workout.date) < 12
        }
        compare("HRV", { d in
            "Average performance was \(Self.percent(d)) \(d > 0 ? "higher" : "lower") in workouts logged on days with above-usual HRV."
        }) { workout in
            let day = calendar.startOfDay(for: workout.date)
            guard let hrv = recovery[day]?.hrv,
                  let normal = Readiness.median(recovery.values.compactMap(\.hrv)) else { return nil }
            return hrv > normal
        }
        compare("Rest days", { d in
            "Average performance was \(Self.percent(d)) \(d > 0 ? "higher" : "lower") in workouts logged after a rest day compared with back-to-back training days."
        }) { workout in
            guard let previous = workouts.filter({ $0.date < calendar.startOfDay(for: workout.date) })
                .max(by: { $0.date < $1.date }) else { return nil }
            let gap = calendar.dateComponents([.day], from: calendar.startOfDay(for: previous.date),
                                              to: calendar.startOfDay(for: workout.date)).day ?? 0
            return gap >= 2
        }
        return results.sorted { abs($0.difference) > abs($1.difference) }
    }

    private static func percent(_ value: Double) -> String { "\(Int((abs(value) * 100).rounded()))%" }
}
