import Foundation

/// Merges two copies of TrainingData (this device and iCloud) without losing work:
/// workouts and benchmarks are unioned by id (deletions win), the newer program / profile /
/// challenge list wins. Deterministic and idempotent: merge(a, merge(a, b)) == merge(a, b).
enum TrainingMerge {
    static func merge(local: TrainingData, remote: TrainingData) -> TrainingData {
        var merged = local
        merged.hasCompletedOnboarding = local.hasCompletedOnboarding || remote.hasCompletedOnboarding

        if newer(remote.profileUpdatedAt, than: local.profileUpdatedAt) {
            merged.profile = remote.profile
            merged.profileUpdatedAt = remote.profileUpdatedAt
        }

        merged.benchmarks = union(local.benchmarks, remote.benchmarks, id: \.id).sorted { $0.date < $1.date }

        if newer(remote.benchmarkEstimate?.date, than: local.benchmarkEstimate?.date) {
            merged.benchmarkEstimate = remote.benchmarkEstimate
        }

        merged.deletedWorkoutIDs = local.deletedWorkoutIDs.union(remote.deletedWorkoutIDs)
        let remoteWorkouts = Dictionary(remote.workouts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        merged.workouts = union(local.workouts, remote.workouts, id: \.id)
            .map { workout in
                var updated = workout
                let peer = remoteWorkouts[workout.id]
                updated.mergeWeightReview(from: peer)
                guard let remoteWorkout = peer,
                      workout.programSessionID == remoteWorkout.programSessionID,
                      let marked = remoteWorkout.programCredit?.markedCompleteAt,
                      var credit = workout.programCredit else { return updated }
                credit.markedCompleteAt = min(credit.markedCompleteAt ?? marked, marked)
                updated.programCredit = credit
                return updated
            }
            .filter { !merged.deletedWorkoutIDs.contains($0.id) }
            .sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }

        let savedWorkouts = Set(merged.workouts.map(\.id))
        merged.workoutFeedback = local.workoutFeedback
            .merging(remote.workoutFeedback, uniquingKeysWith: WorkoutFeedbackEdit.newest)
            .filter { savedWorkouts.contains($0.key) }

        if newer(remote.programStartedAt, than: local.programStartedAt) {
            merged.program = remote.program
            merged.programStartedAt = remote.programStartedAt
        }
        // Goal changes replace the block. A newer edit to another profile setting must
        // not roll back the goal that will be used to rebuild or advance that block.
        if let program = merged.program {
            merged.profile.goal = program.resolvedGoal
        }

        if let schedule = remote.trainingSchedule {
            merged.trainingSchedule = local.trainingSchedule.map {
                TrainingSchedule.merge($0, schedule, programID: merged.program?.id)
            } ?? schedule
        }
        merged.importedSessionCredits = local.importedSessionCredits.merging(
            remote.importedSessionCredits, uniquingKeysWith: ImportedSessionCredit.preferred)

        if newer(remote.challengesUpdatedAt, than: local.challengesUpdatedAt) {
            merged.challenges = remote.challenges
            merged.challengesUpdatedAt = remote.challengesUpdatedAt
        }

        // Custom workouts: the newer edit of each wins; deletions win over edits.
        merged.deletedCustomWorkoutIDs = local.deletedCustomWorkoutIDs.union(remote.deletedCustomWorkoutIDs)
        merged.workoutFavorites = WorkoutFavorite.merge(local.workoutFavorites, remote.workoutFavorites,
                                                        deletedCustoms: merged.deletedCustomWorkoutIDs)
        var customs = Dictionary(local.customWorkouts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for workout in remote.customWorkouts {
            if let mine = customs[workout.id], mine.updatedAt >= workout.updatedAt { continue }
            customs[workout.id] = workout
        }
        merged.customWorkouts = customs.values
            .filter { !merged.deletedCustomWorkoutIDs.contains($0.id) }
            .sorted { $0.name == $1.name ? $0.id.uuidString < $1.id.uuidString
                                         : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return merged
    }

    /// True when `a` is strictly later than `b` (nil is the oldest).
    private static func newer(_ a: Date?, than b: Date?) -> Bool {
        switch (a, b) {
        case (nil, _): return false
        case (.some, nil): return true
        case let (a?, b?): return a > b
        }
    }

    /// Local first, then remote items with new ids.
    private static func union<T, ID: Hashable>(_ local: [T], _ remote: [T], id: KeyPath<T, ID>) -> [T] {
        var seen = Set(local.map { $0[keyPath: id] })
        var result = local
        for item in remote where !seen.contains(item[keyPath: id]) {
            seen.insert(item[keyPath: id])
            result.append(item)
        }
        return result
    }
}

private extension CompletedWorkout {
    mutating func mergeWeightReview(from peer: CompletedWorkout?) {
        guard let peer, let time = peer.weightUnitsReviewedAt, let units = peer.loggedWeightUnits else { return }
        let localTime = weightUnitsReviewedAt ?? .distantPast
        guard time > localTime || (time == localTime && units.rawValue > (loggedWeightUnits?.rawValue ?? "")) else { return }
        loggedWeightUnits = units
        weightUnitsReviewedAt = time
    }
}
