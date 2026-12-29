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
        resumedWorkout = checkpoint
        activeWorkout = checkpoint.request
        workoutRecovery = .none
    }

    /// Used only after the user confirms discard, or cancels a preview before starting.
    func discardWorkout() {
        checkpointWriteID = nil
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
        checkpointWriteID = nil
        do {
            try training.workoutCheckpointFile.save(makeCheckpoint(engine, request: request, at: date))
            return nil
        } catch { return error.localizedDescription }
    }

    func checkpointWorkoutInBackground(_ engine: WorkoutEngine, request: ActiveWorkoutRequest, at date: Date) async -> String? {
        guard activeWorkout?.id == request.id, finishingCheckpointRequestID != request.id,
              !training.loadFailed, engine.startedAt != nil else { return nil }
        let ticket = UUID()
        checkpointWriteID = ticket
        let generation = training.generation
        let checkpoint = makeCheckpoint(engine, request: request, at: date)
        let file = training.workoutCheckpointFile
        let worker = Task.detached(priority: .userInitiated) {
            let folder = file.url.deletingLastPathComponent().appendingPathComponent(".checkpoint-\(ticket)", isDirectory: true)
            let temporary = JSONFileStore<WorkoutCheckpoint>(url: folder.appendingPathComponent(file.url.lastPathComponent))
            do {
                try temporary.save(checkpoint)
                return StagedTrainingSave(folder: folder, replacements: [(temporary.url, file.url)])
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
        }
        let result = await worker.result
        if case .success(let staged) = result {
            defer { staged.discard() }
            guard checkpointWriteID == ticket, generation == training.generation,
                  activeWorkout?.id == request.id else { return nil }
            do {
                try staged.commit()
                return nil
            } catch {
                return error.localizedDescription
            }
        }
        guard checkpointWriteID == ticket, generation == training.generation,
              activeWorkout?.id == request.id, case .failure(let error) = result else { return nil }
        return error.localizedDescription
    }

    func saveFinishedWorkout(_ engine: WorkoutEngine, request: ActiveWorkoutRequest, at date: Date = Date()) async -> WorkoutSaveResult {
        guard engine.isFinished, activeWorkout?.id == request.id, !training.loadFailed else {
            return .failed(String(localized: "Open the workout on its original profile to save it."))
        }
        checkpointWriteID = nil
        finishingCheckpointRequestID = request.id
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
        let generation = training.generation
        let recorded = await training.recordInBackground(workout)
        guard generation == training.generation, activeWorkout?.id == request.id else {
            return .failed(String(localized: "Open the workout on its original profile to save it."))
        }
        guard recorded else {
            if hasRecordedWorkout(request.id) { return .saved(nil) }
            let error = training.saveError ?? String(localized: "Couldn’t save training data.")
            training.saveError = nil
            return .failed(error)
        }

        try? training.workoutCheckpointFile.delete()
        // Export only on the first successful local insert. An uncertain Health write is never replayed.
        if training.allowsOwnerServices {
            Task {
                await health.save(workout, heartRate: checkpoint.heartRate,
                                  pauses: engine.completedPauses)
            }
        }
        let now = max(date, workout.summary.endedAt)
        let updatedLog = training.log(including: health.externalWorkouts)
        let goal = dailyGoalMinutes
        let decayStartedAt = training.data.xpDecayStartedAt
        let celebration = await Task.detached(priority: .userInitiated) {
            let before = MotivationStatus.compute(log: log, goalMinutes: goal, now: now, xpDecayStartedAt: decayStartedAt)
            let after = MotivationStatus.compute(log: updatedLog, goalMinutes: goal, now: now, xpDecayStartedAt: decayStartedAt)
            return Celebration(before: before, after: after, workoutID: workout.id)
        }.value
        return .saved(celebration)
    }

    // The benchmark has a separate distance and results flow. Preserve its activity log
    // without treating the test as a resumable guided session.
    func saveBenchmarkWorkout(_ engine: WorkoutEngine, request: BenchmarkRequest) async -> WorkoutSaveResult {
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
        let generation = training.generation
        let recorded = await training.recordInBackground(workout)
        guard generation == training.generation, benchmark?.id == request.id else {
            return .failed(String(localized: "Benchmark details were unavailable."))
        }
        guard recorded else {
            if hasRecordedWorkout(request.id) { return .saved(nil) }
            let error = training.saveError ?? String(localized: "Couldn’t save training data.")
            training.saveError = nil
            return .failed(error)
        }
        if training.allowsOwnerServices { Task { await health.save(workout, pauses: engine.completedPauses) } }
        return .saved(nil)
    }

    /// A game is one continuous set on an Echo machine. It has no checkpoint, so there is nothing to resume.
    func saveGameWorkout(_ engine: WorkoutEngine, id: UUID) async -> WorkoutSaveResult {
        if hasRecordedWorkout(id) { return .saved(nil) }
        guard !training.loadFailed, let startedAt = engine.startedAt, let summary = engine.summary, summary.completedSets > 0 else {
            return .failed(String(localized: "Workout details were unavailable."))
        }
        let samples = training.allowsOwnerServices ? heartRate.workoutSamples.filter { sample in
            sample.date >= startedAt && sample.date <= summary.endedAt && !engine.completedPauses.contains { $0.contains(sample.date) }
        } : []
        let checkpoint = WorkoutCheckpoint(
            profile: .init(household.active), request: ActiveWorkoutRequest(id: id, plan: engine.plan, kind: .cardio),
            engine: engine, savedAt: summary.endedAt, heartRate: samples, maxHeartRate: workoutMaxHeartRate,
            units: training.profile.units)
        guard let workout = checkpoint.completedWorkout() else {
            return .failed(String(localized: "Workout details were unavailable."))
        }
        heartRate.stop()
        let generation = training.generation
        let recorded = await training.recordInBackground(workout)
        guard generation == training.generation else {
            return .failed(String(localized: "Open the workout on its original profile to save it."))
        }
        guard recorded else {
            if hasRecordedWorkout(id) { return .saved(nil) }
            let error = training.saveError ?? String(localized: "Couldn’t save training data.")
            training.saveError = nil
            return .failed(error)
        }
        if training.allowsOwnerServices {
            Task { await health.save(workout, heartRate: checkpoint.heartRate, pauses: engine.completedPauses) }
        }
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
            // Keep points saved by an older version without resuming GPS collection.
            route: prior?.route,
            routeWeather: prior?.routeWeather,
            maxHeartRate: prior?.maxHeartRate ?? workoutMaxHeartRate,
            units: prior?.units ?? training.profile.units)
    }
}
