import Foundation

/// Games on their way to workout history. Each is kept on disk until it's saved,
/// so a game still counts when the app closes in the middle of it.
struct GameWorkoutFiles: Sendable {
    let folder: URL

    /// Writes stay in order, so a slow one can't replace a later one or bring back a saved game.
    private static let queue = DispatchQueue(label: "game-workouts", qos: .utility)

    private func file(_ id: UUID) -> JSONFileStore<WorkoutCheckpoint> {
        JSONFileStore(url: folder.appendingPathComponent("\(id.uuidString).json"))
    }

    /// Returns once the game is on disk.
    func keep(_ game: WorkoutCheckpoint) {
        Self.queue.sync { try? file(game.request.id).save(game) }
    }

    func keepInBackground(_ game: WorkoutCheckpoint) {
        Self.queue.async { try? file(game.request.id).save(game) }
    }

    func remove(_ id: UUID) {
        Self.queue.async { try? file(id).delete() }
    }

    func load() async -> [WorkoutCheckpoint] {
        await withCheckedContinuation { continuation in
            Self.queue.async {
                let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
                let games = urls.filter { $0.pathExtension == "json" }.compactMap { try? JSONFileStore<WorkoutCheckpoint>(url: $0).load() }
                continuation.resume(returning: games.sorted { $0.savedAt < $1.savedAt })
            }
        }
    }
}

extension AppModel {
    private var gameFiles: GameWorkoutFiles { GameWorkoutFiles(folder: training.gameWorkoutsFolder) }

    /// The workout behind a game that has ended, or would end now. Nil when nothing was ridden, rowed or skied.
    func gameWorkout(_ engine: WorkoutEngine, id: UUID) -> WorkoutCheckpoint? {
        guard engine.isPlayedGame, let startedAt = engine.startedAt, let endedAt = engine.summary?.endedAt else { return nil }
        let samples = training.allowsOwnerServices ? heartRate.workoutSamples.filter { sample in
            sample.date >= startedAt && sample.date <= endedAt && !engine.completedPauses.contains { $0.contains(sample.date) }
        } : []
        return WorkoutCheckpoint(
            profile: .init(household.active), request: ActiveWorkoutRequest(id: id, plan: engine.plan, kind: .cardio),
            engine: engine, savedAt: endedAt, heartRate: samples, maxHeartRate: workoutMaxHeartRate,
            units: training.profile.units)
    }

    /// Keeps a game that isn't over yet, in case the app closes before it is.
    func keepOpenGame(_ game: WorkoutCheckpoint, inBackground: Bool) {
        openGameID = game.request.id
        if inBackground { gameFiles.keepInBackground(game) } else { gameFiles.keep(game) }
    }

    /// Adds a finished game to workout history, once.
    func saveGameWorkout(_ game: WorkoutCheckpoint) async -> WorkoutSaveResult {
        let id = game.request.id, files = gameFiles
        if hasRecordedWorkout(id) {
            files.remove(id)
            return .saved(nil)
        }
        guard !training.loadFailed, game.profile == .init(household.active) else {
            return .failed(String(localized: "Open the workout on its original profile to save it."))
        }
        guard let workout = game.completedWorkout() else {
            return .failed(String(localized: "Workout details were unavailable."))
        }
        files.keep(game)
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
        files.remove(id)
        if training.allowsOwnerServices {
            Task { await health.save(workout, heartRate: game.heartRate, pauses: game.engine.completedPauses) }
        }
        return .saved(nil)
    }

    /// Saves games that were cut off: the app closed during one, or a save failed.
    func saveInterruptedGames() async {
        guard !training.loadFailed else { return }
        let profile = WorkoutCheckpoint.Profile(household.active), generation = training.generation
        for game in await gameFiles.load() {
            guard generation == training.generation else { return }
            guard game.request.id != openGameID, (try? game.validate(for: profile)) != nil else { continue }
            _ = await saveGameWorkout(game)
        }
    }
}
