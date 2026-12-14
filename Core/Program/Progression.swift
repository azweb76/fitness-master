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
