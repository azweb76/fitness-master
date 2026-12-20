import Foundation

/// Progressive overload for weighted exercises, from what was logged last time.
enum Progression {
    /// Next suggested weight for `exerciseID`:
    /// - every planned set done at or above target reps with RPE ≤ 8 (or unrated) → add `increment`
    /// - any set 3+ reps short → drop by `increment` (never below `increment`)
    /// - every set hit and clearly easy (3+ reps in reserve on every rated set, or the watch saw
    ///   under 10% bar slowdown) → add two increments
    /// - the watch saw 40%+ slowdown on a set → hold (it was close to failure)
    /// - otherwise keep the heaviest weight used
    /// Returns nil when there is no weighted history.
    static func nextWeight(for exerciseID: String, lastSession: [LoggedSet], increment: Double = 5) -> Double? {
        guard let step = nextStep(for: exerciseID, lastSession: lastSession) else { return nil }
        let current = lastSession.filter { $0.exerciseID == exerciseID && !$0.skipped }
            .compactMap { $0.result?.weight }.max() ?? 0
        return max(current + Double(step) * increment, increment)
    }

    /// −1, 0, +1 or +2 increments; nil without weighted history.
    static func nextStep(for exerciseID: String, lastSession: [LoggedSet]) -> Int? {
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
        _ = current
        if badMiss { return -1 }
        let losses = done.compactMap { BarSpeed.velocityLoss($0.result?.repSpeeds ?? []) }
        if losses.contains(where: { $0 >= 0.40 }) { allHit = false }
        guard allHit else { return 0 }
        let rated = done.compactMap { $0.result?.rpe }
        let easyByFeel = rated.count == done.count && rated.allSatisfy { $0 <= 7 }
        let easyBySpeed = losses.count == done.count && losses.allSatisfy { $0 < 0.10 }
        return easyByFeel || easyBySpeed ? 2 : 1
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
                     readiness: Readiness.Level?, units: UnitSystem,
                     calibrated: Double? = nil, feedback: WorkoutFeedback? = nil) -> ProgressionSuggestion {
        let increment = units.weightIncrement
        let unit = units.weightUnit
        let done = lastSession.filter { !$0.skipped && $0.exerciseID == exercise.id }
        let discomfort = !done.isEmpty && feedback?.reportedDiscomfort(for: exercise) == true
        let highEffort = !done.isEmpty && feedback?.reportedHighEffort == true
        let reasonToHold: String? = discomfort
            ? String(localized: "You reported discomfort. Hold progression and review your sore spots.")
            : highEffort ? String(localized: "You reported high effort. Hold progression this time.") : nil

        if exercise.isWeighted {
            guard let current = done.compactMap({ $0.result?.weight }).max(),
                  let next = Progression.nextWeight(for: exercise.id, lastSession: lastSession, increment: increment) else {
                if let calibrated {
                    return ProgressionSuggestion(weight: calibrated, reason: "\(number(calibrated)) \(unit) from your weight finder")
                }
                return ProgressionSuggestion()
            }
            var weight = next
            var reason: String
            if next >= current + 2 * increment {
                reason = "+\(number(next - current)) \(unit): every set looked easy last time"
            } else if next > current {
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
            if let reasonToHold, weight >= current {
                return ProgressionSuggestion(weight: current, reason: reasonToHold)
            }
            if reasonToHold == nil, feedback?.reportedLowEffort == true, next > current, weight > current {
                reason = String(localized: "Your logged sets support an increase, and the workout felt easy.")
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
        if let reasonToHold { return ProgressionSuggestion(reason: reasonToHold) }
        if let least = beatBy.min(), least >= 2 {
            let reps = plannedReps + (readiness == .high ? 2 : 1)
            return ProgressionSuggestion(reps: reps, reason: "Try \(Plural.count(reps, "rep")): you beat the target on every set last time")
        }
        if feedback?.reportedLowEffort == true,
           done.count == lastSession.filter({ $0.exerciseID == exercise.id }).count,
           beatBy.allSatisfy({ $0 >= 0 }),
           done.allSatisfy({ ($0.result?.rpe ?? 0) <= 8 &&
               (BarSpeed.velocityLoss($0.result?.repSpeeds ?? []) ?? 0) < 0.40 }) {
            return ProgressionSuggestion(reps: plannedReps + 1,
                                         reason: String(localized: "Try one more rep: you met the targets and reported that it felt easy."))
        }
        return ProgressionSuggestion()
    }

    private static func number(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }
}
