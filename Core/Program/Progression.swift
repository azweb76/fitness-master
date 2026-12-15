import Foundation

/// Progressive overload for weighted exercises, from what was logged last time.
enum Progression {
    /// Next suggested weight for `exerciseID`:
    /// - every planned set done at or above target reps with RPE ≤ 8 (or unrated) → add `increment`
    /// - any set 3+ reps short → drop by `increment` (never below `increment`)
    /// - otherwise keep the heaviest weight used
    /// Returns nil when there is no weighted history.
    static func nextWeight(for exerciseID: String, lastSession: [LoggedSet], increment: Double = 5) -> Double? {
        let sets = lastSession.filter { $0.exerciseID == exerciseID }
        let done = sets.filter { !$0.skipped }
        let weights = done.compactMap { $0.result?.weight }
        guard let current = weights.max() else { return nil }

        var allHit = !sets.isEmpty && done.count == sets.count
        var badMiss = false
        for entry in done {
            guard case .reps(let target) = entry.target else { continue }
            let reps = entry.result?.reps ?? 0
            if reps < target { allHit = false }
            if reps <= target - 3 { badMiss = true }
            if let rpe = entry.result?.rpe, rpe > 8 { allHit = false }
        }
        if badMiss { return max(current - increment, increment) }
        if allHit { return current + increment }
        return current
    }
}

/// Smart progression: last session's performance, adjusted for today's readiness, with a reason to show.
struct ProgressionSuggestion: Hashable, Sendable {
    /// Suggested weight (weighted lifts), nil for bodyweight.
    var weight: Double?
    /// Suggested reps for this set (bodyweight rep targets), nil to keep the plan's.
    var reps: Int?
    /// "+5 lb: you hit every set last time", shown under the inputs.
    var reason: String?

    /// - `lastSession`: the exercise's sets from its latest workout.
    /// - `plannedReps`: this set's rep target, if it has one.
    /// - `readiness`: today's level, when Apple Health has the data.
    static func make(exercise: Exercise, lastSession: [LoggedSet], plannedReps: Int?,
                     readiness: Readiness.Level?, units: UnitSystem) -> ProgressionSuggestion {
        let increment = units.weightIncrement
        let unit = units.weightUnit
        let done = lastSession.filter { !$0.skipped && $0.exerciseID == exercise.id }

        if exercise.isWeighted {
            guard let current = done.compactMap({ $0.result?.weight }).max(),
                  let next = Progression.nextWeight(for: exercise.id, lastSession: lastSession, increment: increment) else {
                return ProgressionSuggestion()
            }
            var weight = next
            var reason: String
            if next > current {
                reason = "+\(number(increment)) \(unit): you hit every set last time"
            } else if next < current {
                reason = "−\(number(increment)) \(unit): last time's sets fell short, so build back up"
            } else {
                reason = "Same weight: finish every set at the target to move up"
            }
            switch readiness {
            case .low?:
                if weight >= current {
                    weight = max(current - increment, increment)
                    reason = "−\(number(increment)) \(unit) today: your readiness is low, so take it lighter"
                }
            case .high?:
                if next == current, done.allSatisfy({ ($0.result?.rpe ?? 7) <= 8 }) {
                    weight = current + increment
                    reason = "+\(number(increment)) \(unit): you're well recovered today"
                }
            default:
                break
            }
            return ProgressionSuggestion(weight: weight, reason: reason)
        }

        // Bodyweight: add a rep when every set beat the target by 2 or more last time.
        guard let plannedReps, !done.isEmpty else { return ProgressionSuggestion() }
        let beatBy = done.compactMap { entry -> Int? in
            guard case .reps(let target) = entry.target, let reps = entry.result?.reps else { return nil }
            return reps - target
        }
        guard beatBy.count == done.count else { return ProgressionSuggestion() }
        if readiness == .low {
            return ProgressionSuggestion(reason: "Readiness is low today: stick to \(Plural.count(plannedReps, "rep")) with good form")
        }
        if let least = beatBy.min(), least >= 2 {
            let reps = plannedReps + (readiness == .high ? 2 : 1)
            return ProgressionSuggestion(reps: reps, reason: "Try \(Plural.count(reps, "rep")): you beat the target on every set last time")
        }
        return ProgressionSuggestion()
    }

    private static func number(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }
}
