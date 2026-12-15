import Foundation

/// Estimated one-rep max, volume and plateaus per exercise, from Arizona Fit workouts.
enum OneRepMax {
    /// Epley estimate. Sets above 12 reps aren't used for an estimate (too far from a single).
    static func estimate(weight: Double, reps: Int) -> Double? {
        guard weight > 0, (1...12).contains(reps) else { return nil }
        return reps == 1 ? weight : weight * (1 + Double(reps) / 30)
    }
}

/// One exercise's best effort on one day.
struct StrengthPoint: Hashable, Identifiable, Sendable {
    var date: Date
    /// Estimated 1RM for weighted lifts, best set's reps for bodyweight ones.
    var best: Double
    /// Reps × weight (weighted) or total reps (bodyweight) that day.
    var volume: Double
    var id: Date { date }
}

struct ExerciseTrend: Hashable, Identifiable, Sendable {
    var exerciseID: String
    var isWeighted: Bool
    var points: [StrengthPoint]
    var id: String { exerciseID }

    var latest: StrengthPoint? { points.last }
    var allTimeBest: Double { points.map(\.best).max() ?? 0 }

    /// Change in best from the first to the last point, as a fraction (0.12 = +12%).
    var change: Double? {
        guard let first = points.first?.best, let last = points.last?.best, first > 0, points.count > 1 else { return nil }
        return last / first - 1
    }
}

struct Plateau: Hashable, Identifiable, Sendable {
    var exerciseID: String
    /// Sessions since the last new best.
    var sessions: Int
    var since: Date
    var id: String { exerciseID }
}

struct StrengthTrends: Sendable {
    let workouts: [CompletedWorkout]
    var library: ExerciseLibrary = .bundled
    var calendar: Calendar = .current

    /// Exercises with at least `minimumSessions` logged days, most trained first.
    func trends(minimumSessions: Int = 1) -> [ExerciseTrend] {
        var byExercise: [String: [Date: (best: Double, volume: Double)]] = [:]
        for workout in workouts {
            let day = calendar.startOfDay(for: workout.date)
            for set in workout.log where !set.skipped {
                guard let exercise = library.exercise(id: set.exerciseID), exercise.metric == .reps,
                      exercise.kind == .strength, let reps = set.result?.reps, reps > 0 else { continue }
                let weight = set.result?.weight ?? 0
                let best: Double?
                let volume: Double
                if exercise.isWeighted {
                    best = OneRepMax.estimate(weight: weight, reps: reps)
                    volume = weight * Double(reps)
                } else {
                    best = Double(reps)
                    volume = Double(reps)
                }
                var entry = byExercise[exercise.id, default: [:]][day] ?? (0, 0)
                entry.best = max(entry.best, best ?? 0)
                entry.volume += volume
                byExercise[exercise.id, default: [:]][day] = entry
            }
        }
        return byExercise.compactMap { id, days -> ExerciseTrend? in
            guard days.count >= minimumSessions, let exercise = library.exercise(id: id) else { return nil }
            let points = days.map { StrengthPoint(date: $0.key, best: $0.value.best, volume: $0.value.volume) }
                .filter { $0.best > 0 }
                .sorted { $0.date < $1.date }
            guard !points.isEmpty else { return nil }
            return ExerciseTrend(exerciseID: id, isWeighted: exercise.isWeighted, points: points)
        }
        .sorted { $0.points.count != $1.points.count ? $0.points.count > $1.points.count : $0.exerciseID < $1.exerciseID }
    }

    /// Lifts with no new best in the last `sessions` sessions (at least 3 weeks apart from the best).
    func plateaus(sessions: Int = 4, now: Date) -> [Plateau] {
        trends(minimumSessions: sessions + 1).compactMap { trend in
            guard let bestIndex = trend.points.indices.max(by: { trend.points[$0].best <= trend.points[$1].best }) else { return nil }
            let since = trend.points.count - 1 - bestIndex
            let bestDate = trend.points[bestIndex].date
            guard since >= sessions, now.timeIntervalSince(bestDate) >= 21 * 86_400 else { return nil }
            return Plateau(exerciseID: trend.exerciseID, sessions: since, since: bestDate)
        }
    }

    /// New all-time bests set in [start, end): exercise and value.
    func personalRecords(from start: Date, to end: Date) -> [(exerciseID: String, best: Double)] {
        trends().compactMap { trend in
            let before = trend.points.filter { $0.date < start }.map(\.best).max() ?? 0
            let during = trend.points.filter { $0.date >= start && $0.date < end }.map(\.best).max() ?? 0
            return during > before && before > 0 ? (trend.exerciseID, during) : nil
        }
    }

    struct WeeklyVolume: Hashable, Identifiable, Sendable {
        var weekStart: Date
        var muscle: Muscle
        var sets: Double
        var id: String { "\(weekStart.timeIntervalSince1970)-\(muscle.rawValue)" }
    }

    /// Weighted sets per muscle per week (primary 1, secondary ½) for the last `weeks` weeks.
    func weeklyVolume(weeks: Int, now: Date) -> [WeeklyVolume] {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        var result: [WeeklyVolume] = []
        for offset in stride(from: weeks - 1, through: 0, by: -1) {
            guard let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: thisWeek),
                  let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) else { continue }
            let sets = MuscleBalance(workouts: workouts, library: library).sets(from: start, to: end)
            for (muscle, value) in sets where value > 0 {
                result.append(WeeklyVolume(weekStart: start, muscle: muscle, sets: value))
            }
        }
        return result
    }
}
