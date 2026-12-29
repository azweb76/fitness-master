import Foundation

enum ExerciseHistoryScore {
    struct Record: Identifiable {
        let id: UUID
        let total: Double
        let date: Date
    }

    static func weightedTime(weight: Double, seconds: TimeInterval) -> Double? {
        guard weight.isFinite, weight > 0, seconds.isFinite, seconds > 0 else { return nil }
        let value = weight * seconds
        return value.isFinite ? value : nil
    }

    static func strengthDisplayValue(_ value: Double, units: UnitSystem) -> String {
        String(localized: "\(value, format: .number.precision(.fractionLength(0...1))) \(units.weightUnit)·s")
    }

    static func strength(sets: [LoggedSet], workout: CompletedWorkout, units: UnitSystem) -> Double? {
        // Quick logs have no timed workout or replay and can estimate duration from reps.
        guard workout.kind != nil || workout.replay != nil else { return nil }
        let scores = sets.compactMap { set -> Double? in
            guard !set.skipped, let result = set.result, result.reps != 0, let weight = result.weight else { return nil }
            return weightedTime(weight: workout.weightForDisplay(weight, in: units), seconds: set.endedAt.timeIntervalSince(set.startedAt))
        }
        return scores.isEmpty ? nil : scores.reduce(0, +)
    }

    static func strengthScores(for exerciseID: String, workouts: [CompletedWorkout], units: UnitSystem) -> [Record] {
        workouts.compactMap { workout in
            let sets = workout.log.filter { $0.exerciseID == exerciseID }
            guard !sets.isEmpty, let total = strength(sets: sets, workout: workout, units: units) else { return nil }
            return Record(id: workout.id, total: total, date: workout.date)
        }.sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }
    }

    static func bestStrength(in scores: [Record], since reset: Date?) -> Record? {
        scores.lazy.filter { score in reset.map { score.date >= $0 } ?? true }.max {
            $0.total == $1.total ? $0.date < $1.date : $0.total < $1.total
        }
    }
}
