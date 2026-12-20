import Foundation

extension AppModel {
    func refreshWorkoutRecovery() {
        guard activeWorkout == nil, benchmark == nil, !training.loadFailed else { return }
        do {
            guard let checkpoint = try training.workoutCheckpointFile.load() else {
                workoutRecovery = .none
                return
            }
            try checkpoint.validate(for: .init(household.active))
            if hasRecordedWorkout(checkpoint.request.id) {
                // A crash after the history write can leave a stale checkpoint behind.
                try? training.workoutCheckpointFile.delete()
                workoutRecovery = .none
            } else {
                workoutRecovery = .available(checkpoint)
            }
        } catch {
            workoutRecovery = .unreadable
        }
    }

    func resumeWorkout(saveCompletedSets: Bool = false) {
        guard activeWorkout == nil, benchmark == nil, !training.loadFailed,
              case .available(var checkpoint) = workoutRecovery,
              checkpoint.profile == .init(household.active) else { return }
        if saveCompletedSets {
            guard checkpoint.completedSets > 0 else { return }
            // End at the saved pause boundary, even if this session was paused earlier.
            checkpoint.engine.end(at: checkpoint.engine.pausedAt ?? checkpoint.savedAt)
        }
        if let route = checkpoint.route { routes.restore(route) }
        resumedWorkout = checkpoint
        activeWorkout = checkpoint.request
        workoutRecovery = .none
    }

    /// Used only after the user confirms discard, or cancels a preview before starting.
    func discardWorkout() {
        do {
            try training.workoutCheckpointFile.delete()
            if activeWorkout != nil { activeWorkout = nil }
            else { refreshWorkoutRecovery() }
        } catch {
            training.saveError = error.localizedDescription
        }
    }

    /// Returns a displayable error so a temporary checkpoint failure stays visible in the workout.
    func checkpointWorkout(_ engine: WorkoutEngine, request: ActiveWorkoutRequest, at date: Date) -> String? {
        guard activeWorkout?.id == request.id, !training.loadFailed, engine.startedAt != nil else { return nil }
        do {
            try training.workoutCheckpointFile.save(makeCheckpoint(engine, request: request, at: date))
            return nil
        } catch { return error.localizedDescription }
    }

    func saveFinishedWorkout(_ engine: WorkoutEngine, request: ActiveWorkoutRequest, at date: Date = Date()) -> WorkoutSaveResult {
        guard engine.isFinished, activeWorkout?.id == request.id, !training.loadFailed else {
            return .failed(String(localized: "Open the workout on its original profile to save it."))
        }
        if hasRecordedWorkout(request.id) {
            try? training.workoutCheckpointFile.delete()
            return .saved(nil)
        }
        if engine.summary?.completedSets == 0 {
            do {
                try training.workoutCheckpointFile.delete()
                return .noSets
            } catch { return .failed(error.localizedDescription) }
        }

        routes.finish()
        let checkpoint = makeCheckpoint(engine, request: request, at: date)
        guard let workout = checkpoint.completedWorkout() else {
            return .failed(String(localized: "Workout details were unavailable."))
        }
        do {
            // Persist the finished session before attempting to update workout history.
            try training.workoutCheckpointFile.save(checkpoint)
        } catch { return .failed(error.localizedDescription) }

        resumedWorkout = checkpoint
        heartRate.stop()
        let log = training.log(including: health.externalWorkouts)
        guard training.record(workout) else {
            let error = training.saveError ?? String(localized: "Couldn’t save training data.")
            training.saveError = nil
            return .failed(error)
        }

        try? training.workoutCheckpointFile.delete()
        // Export only on the first successful local insert. An uncertain Health write is never replayed.
        if training.allowsOwnerServices {
            Task {
                await health.save(workout, heartRate: checkpoint.heartRate, route: workout.route,
                                  pauses: engine.completedPauses)
            }
        }
        let now = max(date, workout.summary.endedAt)
        let before = MotivationStatus.compute(log: log, goalMinutes: dailyGoalMinutes, now: now)
        let after = motivation(now: now)
        return .saved(Celebration(before: before, after: after, workoutID: workout.id))
    }

    // The benchmark has a separate distance and results flow. Preserve its activity log
    // without treating the test as a resumable guided session.
    func saveBenchmarkWorkout(_ engine: WorkoutEngine, request: BenchmarkRequest) -> WorkoutSaveResult {
        guard benchmark?.id == request.id else {
            return .failed(String(localized: "Benchmark details were unavailable."))
        }
        if hasRecordedWorkout(request.id) { return .saved(nil) }
        guard let summary = engine.summary, summary.completedSets > 0 else { return .noSets }
        let workout = CompletedWorkout(id: request.id, programSessionID: request.programSessionID,
                                       kind: .benchmark, title: engine.plan.title, summary: summary, log: engine.log,
                                       programCredit: request.programSessionID.map { _ in
                                           ProgramWorkoutCredit(requiredSetCount: engine.plan.totalSets,
                                                                creditedPositions: [], adapted: false,
                                                                attemptWasPartial: summary.endedEarly || summary.skippedSets > 0)
                                       })
        guard training.record(workout) else {
            let error = training.saveError ?? String(localized: "Couldn’t save training data.")
            training.saveError = nil
            return .failed(error)
        }
        if training.allowsOwnerServices { Task { await health.save(workout, pauses: engine.completedPauses) } }
        return .saved(nil)
    }

    private func hasRecordedWorkout(_ id: UUID) -> Bool {
        training.data.deletedWorkoutIDs.contains(id) || training.data.workouts.contains { $0.id == id }
    }

    private func makeCheckpoint(_ engine: WorkoutEngine, request: ActiveWorkoutRequest, at date: Date) -> WorkoutCheckpoint {
        let prior = resumedWorkout
        let samples = ((prior?.heartRate ?? []) + heartRate.workoutSamples).filter { sample in
            sample.date >= (engine.startedAt ?? date) && sample.date <= (engine.summary?.endedAt ?? date) &&
                !engine.completedPauses.contains { $0.contains(sample.date) } &&
                (engine.pausedAt.map { sample.date <= $0 } ?? true)
        }
        return WorkoutCheckpoint(
            profile: .init(household.active), request: request, engine: engine, savedAt: date,
            heartRate: training.allowsOwnerServices ? samples : [],
            route: request.recordsRoute ? routes.track : nil,
            maxHeartRate: prior?.maxHeartRate ?? workoutMaxHeartRate,
            units: prior?.units ?? training.profile.units)
    }
}
