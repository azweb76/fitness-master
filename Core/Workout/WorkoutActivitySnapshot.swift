import Foundation

/// What the Live Activity shows for the engine's current moment. Pure, so it's unit-tested.
struct WorkoutActivitySnapshot: Hashable, Sendable {
    var exerciseName: String
    var symbol: String
    var detail: String
    var isResting: Bool
    var isPaused: Bool
    var timerEnd: Date?
    var pausedRemaining: TimeInterval?
    var setsDone: Int
    var setsTotal: Int
    var targetZone: Int?
    var zoneStatus: HeartRateRange.Status?
    var openRound: Int?

    /// Nil before the workout starts and after it finishes.
    init?(engine: WorkoutEngine, library: ExerciseLibrary = .bundled, now: Date,
          heartRate: HeartRateSample? = nil, targetRange: HeartRateRange? = nil) {
        let position: WorkoutPosition
        let resting: Bool
        var kind: Recovery.Kind = .rest
        switch engine.phase {
        case .working(let current, _):
            position = current
            resting = false
        case .resting(let next, _, let recoveryKind):
            position = next
            resting = true
            kind = recoveryKind
        case .notStarted, .finished:
            return nil
        }
        let block = engine.plan.blocks[position.block]
        let planned = block.sets[position.set]
        let exercise = library.exercise(id: block.exerciseID)
        let name = exercise?.name ?? block.exerciseID

        let remaining = engine.remainingSeconds(at: now)
        isPaused = engine.isPaused
        pausedRemaining = engine.isPaused ? remaining : nil
        timerEnd = engine.isPaused ? nil : remaining.flatMap { $0 > 0 ? now.addingTimeInterval($0) : nil }
        isResting = resting
        setsDone = engine.finishedSetCount
        setsTotal = engine.plan.totalSets
        openRound = engine.isInUnlimitedRounds ? position.set + 1 : nil
        if (remaining ?? 1) > 0, (engine.capRemainingSeconds(at: now) ?? 1) > 0 {
            targetZone = engine.activeHeartRateZone
        }
        if targetZone != nil, let targetRange, let heartRate,
           HeartRateStats.plausible.contains(heartRate.bpm), now.timeIntervalSince(heartRate.date) < HeartRateRelay.patience {
            zoneStatus = targetRange.status(heartRate.bpm)
        }
        if resting {
            exerciseName = kind == .walk ? "Walk" : "Rest"
            symbol = kind == .walk ? "figure.walk" : "pause.circle"
            if let openRound {
                detail = String(localized: "Next: \(name) · round \(openRound)")
            } else {
                detail = "Next: \(name) · set \(position.set + 1) of \(block.sets.count)"
            }
        } else {
            exerciseName = name
            symbol = exercise?.symbol ?? "figure.mixed.cardio"
            if let openRound {
                detail = String(localized: "Round \(openRound) · \(Self.describe(planned.target))")
            } else {
                detail = "Set \(position.set + 1) of \(block.sets.count) · \(Self.describe(planned.target))"
            }
        }
    }

    static func describe(_ target: SetTarget) -> String {
        switch target {
        case .reps(let count): return Plural.count(count, "rep")
        case .duration(let seconds): return String(format: "%d:%02d", seconds / 60, seconds % 60)
        case .maxReps: return "max reps"
        case .maxDuration: return "max hold"
        case .repsInTime(let seconds): return "reps in \(seconds) s"
        }
    }
}
