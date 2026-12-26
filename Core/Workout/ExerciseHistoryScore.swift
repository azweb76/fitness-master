import Foundation

enum ExerciseHistoryScore {
    static func strength(sets: [LoggedSet], workout: CompletedWorkout, units: UnitSystem) -> Double? {
        // Quick logs have no timed workout or replay and can estimate duration from reps.
        guard workout.kind != nil || workout.replay != nil else { return nil }
        var totalWeight = 0.0
        var totalMinutes = 0.0
        for set in sets where !set.skipped {
            guard let loggedWeight = set.result?.weight else { continue }
            let weight = workout.weightForDisplay(loggedWeight, in: units)
            let score = LiveWorkoutScore.strength(weight: weight, units: units, startedAt: set.startedAt)
            guard score.value(at: set.endedAt) != nil else { continue }
            totalWeight += weight
            totalMinutes += set.endedAt.timeIntervalSince(set.startedAt) / 60
        }
        return totalMinutes > 0 ? totalWeight / totalMinutes : nil
    }

    static func cardio(workout: CompletedWorkout, healthSamples: [HeartRateSample]) -> [String: Double] {
        guard let trace = workout.echoTrace, !trace.power.isEmpty else { return [:] }
        let sets = workout.log.filter { !$0.skipped }
        let setsByPosition = Dictionary(grouping: sets, by: \.position)
        let heartRates = (healthSamples + trace.heartRate)
            .filter { HeartRateStats.plausible.contains($0.bpm) }
            .sorted { $0.date < $1.date }
        var nextHeartRate = 0
        var scores: [String: (total: Double, count: Int)] = [:]

        for power in trace.power.sorted(by: { $0.date < $1.date }) {
            while nextHeartRate < heartRates.count, heartRates[nextHeartRate].date <= power.date {
                nextHeartRate += 1
            }
            guard nextHeartRate > 0,
                  let score = LiveWorkoutScore.cardio(watts: power.watts, powerDate: power.date,
                                                      heartRate: heartRates[nextHeartRate - 1])?.value(at: power.date) else { continue }
            let set: LoggedSet?
            if let position = power.position {
                set = setsByPosition[position]?.first
            } else {
                // Older traces have no set position. Use the machine and the logged work window.
                set = sets.first {
                    ($0.exerciseID == power.machine.exerciseID || $0.exerciseID == power.machine.genericExerciseID)
                        && power.date >= $0.startedAt && power.date < $0.endedAt
                }
            }
            guard let set, power.date < set.endedAt else { continue }
            scores[set.exerciseID, default: (0, 0)].total += score
            scores[set.exerciseID, default: (0, 0)].count += 1
        }
        return scores.mapValues { $0.total / Double($0.count) }
    }
}
