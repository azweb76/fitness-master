import Foundation

/// Merges two copies of TrainingData (this device and iCloud) without losing work:
/// workouts and benchmarks are unioned by id (deletions win), the newer program / profile /
/// challenge list wins. Deterministic and idempotent: merge(a, merge(a, b)) == merge(a, b).
enum TrainingMerge {
    static func merge(local: TrainingData, remote: TrainingData) -> TrainingData {
        var merged = local
        merged.hasCompletedOnboarding = local.hasCompletedOnboarding || remote.hasCompletedOnboarding
        merged.xpDecayStartedAt = [local.xpDecayStartedAt, remote.xpDecayStartedAt].compactMap { $0 }.min()

        if newer(remote.profileUpdatedAt, than: local.profileUpdatedAt) {
            merged.profile = remote.profile
            merged.profileUpdatedAt = remote.profileUpdatedAt
        }

        merged.benchmarks = union(local.benchmarks, remote.benchmarks, id: \.id).sorted { $0.date < $1.date }

        if newer(remote.benchmarkEstimate?.date, than: local.benchmarkEstimate?.date) {
            merged.benchmarkEstimate = remote.benchmarkEstimate
        }

        merged.deletedWorkoutIDs = local.deletedWorkoutIDs.union(remote.deletedWorkoutIDs)
        merged.strengthScoreResetDates = local.strengthScoreResetDates.merging(remote.strengthScoreResetDates, uniquingKeysWith: max)
        let localWorkoutIDs = Set(local.workouts.map(\.id))
        let remoteWorkouts = Dictionary(remote.workouts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        merged.workouts = union(local.workouts, remote.workouts, id: \.id)
            .map { workout in
                var updated = workout
                if workout.replay?.units == nil, workout.loggedWeightUnits == nil,
                   workout.log.contains(where: { $0.result?.weight != nil }) {
                    let peer = remoteWorkouts[workout.id]
                    let originalUnits = localWorkoutIDs.contains(workout.id) ? local.profile.units : remote.profile.units
                    updated.loggedWeightUnits = peer?.replay?.units ?? peer?.loggedWeightUnits
                    if updated.loggedWeightUnits == nil, merged.profile.units != originalUnits {
                        updated.loggedWeightUnits = originalUnits
                    }
                }
                updated.mergeWeightReview(from: remoteWorkouts[workout.id])
                updated.mergeSetCorrections(from: remoteWorkouts[workout.id])
                if let remoteWorkout = remoteWorkouts[workout.id],
                   workout.programSessionID == remoteWorkout.programSessionID,
                   let marked = remoteWorkout.programCredit?.markedCompleteAt,
                   var credit = workout.programCredit {
                    credit.markedCompleteAt = min(credit.markedCompleteAt ?? marked, marked)
                    updated.programCredit = credit
                }
                return updated
            }
            .filter { !merged.deletedWorkoutIDs.contains($0.id) }
            .sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }

        var plans = Dictionary(local.customTrainingPlans.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for plan in remote.customTrainingPlans where newer(plan.updatedAt, than: plans[plan.id]?.updatedAt) {
            plans[plan.id] = plan
        }
        merged.deletedCustomPlanIDs = local.deletedCustomPlanIDs.union(remote.deletedCustomPlanIDs)
        for id in merged.deletedCustomPlanIDs { plans[id] = nil }
        if local.usesSavedPlans || remote.usesSavedPlans {
            let removed = (local.removedBuiltInPlanIDs ?? []).union(remote.removedBuiltInPlanIDs ?? [])
            merged.removedBuiltInPlanIDs = removed
            var runs = local.savedPlanRuns ?? [:]
            for (id, run) in remote.savedPlanRuns ?? [:] where newer(run.updatedAt, than: runs[id]?.updatedAt) {
                runs[id] = run
            }
            merged.savedPlanRuns = runs.filter { !removed.contains($0.key) && !merged.deletedCustomPlanIDs.contains($0.key) }
            merged.savedPlanCalendarThrough = [local.savedPlanCalendarThrough, remote.savedPlanCalendarThrough].compactMap { $0 }.max()
            for id in removed { plans[id] = nil }
        }
        merged.customTrainingPlans = plans.values.sorted { $0.id.uuidString < $1.id.uuidString }

        let savedWorkouts = Set(merged.workouts.map(\.id))
        merged.workoutFeedback = local.workoutFeedback
            .merging(remote.workoutFeedback, uniquingKeysWith: WorkoutFeedbackEdit.newest)
            .filter { savedWorkouts.contains($0.key) }
        merged.savedRoutes = local.savedRoutes
            .merging(remote.savedRoutes, uniquingKeysWith: SavedRoute.newest)
            .filter { savedWorkouts.contains($0.key) }

        let sameRotation = local.program?.id == remote.program?.id && local.program?.customRotation != nil
        let useRemoteProgram: Bool
        if local.usesSavedPlans || remote.usesSavedPlans {
            useRemoteProgram = remote.usesSavedPlans &&
                (!local.usesSavedPlans || newer(remote.trainingSchedule?.updatedAt, than: local.trainingSchedule?.updatedAt))
        } else {
            useRemoteProgram = newer(remote.programStartedAt, than: local.programStartedAt) ||
                (sameRotation && newer(remote.program?.customRotation?.updatedAt, than: local.program?.customRotation?.updatedAt))
        }
        if useRemoteProgram {
            merged.program = remote.program
            merged.programStartedAt = remote.programStartedAt
        }
        // Keep the settings used by the chosen plan when another profile edit wins.
        if let program = merged.program, !merged.usesSavedPlans {
            merged.profile.goal = program.resolvedGoal
            let planProfile = useRemoteProgram ? remote.profile : local.profile
            merged.profile.planDuration = planProfile.planDuration
            merged.profile.planMinutes = planProfile.planMinutes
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

        // Custom workouts: the newer edit of each wins; deletions win over edits, unless a plan uses the workout.
        merged.deletedCustomWorkoutIDs = local.deletedCustomWorkoutIDs.union(remote.deletedCustomWorkoutIDs)
        var customs = Dictionary(local.customWorkouts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for workout in remote.customWorkouts {
            if let mine = customs[workout.id], mine.updatedAt >= workout.updatedAt { continue }
            customs[workout.id] = workout
        }
        // A workout that a plan uses can't be deleted. A delete from a device that hadn't yet seen it in a plan,
        // or from an older version of the app, gives way to the plan, so the plan keeps its workout.
        let planned = Set(merged.customTrainingPlans.flatMap { $0.weekdays.values.joined() }.compactMap { assignment -> UUID? in
            if case .customWorkout(let id) = assignment.source { return id }
            return nil
        })
        merged.deletedCustomWorkoutIDs.subtract(planned.intersection(customs.keys))
        merged.workoutFavorites = WorkoutFavorite.merge(local.workoutFavorites, remote.workoutFavorites,
                                                        deletedCustoms: merged.deletedCustomWorkoutIDs)
        merged.customWorkouts = customs.values
            .filter { !merged.deletedCustomWorkoutIDs.contains($0.id) }
            .sorted { $0.name == $1.name ? $0.id.uuidString < $1.id.uuidString
                                         : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        merged.deletedMilestoneIDs = local.deletedMilestoneIDs.union(remote.deletedMilestoneIDs)
        merged.milestones = local.milestones.merging(remote.milestones, uniquingKeysWith: PersonalMilestone.newest)
            .filter { !merged.deletedMilestoneIDs.contains($0.key) }
        merged.milestoneAwards = local.milestoneAwards.merging(remote.milestoneAwards, uniquingKeysWith: MilestoneAward.earliest)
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
