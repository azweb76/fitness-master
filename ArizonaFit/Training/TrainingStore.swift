import Foundation
import Combine

/// Owns `TrainingData` and saves it to disk after every change.
@MainActor
final class TrainingStore: ObservableObject {
    @Published private(set) var data: TrainingData

    /// The app's store. Siri intents use it too, so a log from Siri shows up immediately and isn't overwritten.
    /// It holds the training of whoever is active in the household.
    static let shared: TrainingStore = {
        let household = Household.load()
        return TrainingStore(file: .applicationSupport(named: Household.fileName(for: household.active)),
                             isPrimaryUser: household.active.isPrimary)
    }()

    /// The primary person's file (their Apple Health, Watch and iCloud).
    nonisolated static let primaryFile = JSONFileStore<TrainingData>.applicationSupport(named: "training.json")

    private var file: JSONFileStore<TrainingData>
    var workoutCheckpointFile: JSONFileStore<WorkoutCheckpoint> {
        JSONFileStore(url: file.url.appendingPathExtension("active"))
    }

    private let ownerFile: JSONFileStore<TrainingData>
    private let generator = ProgramGenerator()
    private var pendingWatchWorkouts: [UUID: CompletedWorkout] = [:]

    // A load invalidates operations started under the previous profile.
    private(set) var generation = UUID()
    var onProfileLoad: (() -> Void)?
    @Published private(set) var loadError: String?
    @Published var saveError: String?
    @Published private(set) var isRestoring = false
    var loadFailed: Bool { loadError != nil }

    /// Health, Watch and iCloud belong to the device owner.
    @Published private(set) var isPrimaryUser: Bool
    var allowsOwnerServices: Bool { isPrimaryUser && !loadFailed }

    func canSync(_ token: UUID) -> Bool {
        allowsOwnerServices && generation == token
    }

    init(file: JSONFileStore<TrainingData> = TrainingStore.primaryFile, isPrimaryUser: Bool = true,
         ownerFile: JSONFileStore<TrainingData>? = nil) {
        self.file = file
        self.ownerFile = ownerFile ?? (isPrimaryUser ? file : TrainingStore.primaryFile)
        self.isPrimaryUser = isPrimaryUser
        self.data = TrainingData()
        load(file: file, isPrimaryUser: isPrimaryUser)
    }

    /// Switches to another household member's training.
    func load(file: JSONFileStore<TrainingData>, isPrimaryUser: Bool) {
        self.file = file
        self.isPrimaryUser = isPrimaryUser
        generation = UUID()
        saveError = nil
        do {
            data = try file.loadTraining()
            loadError = nil
            canRestoreBackup = true
        } catch {
            data = TrainingData()
            loadError = error.localizedDescription
            canRestoreBackup = !(error is TrainingSchemaError)
        }
        retryWatchWorkouts()
        onProfileLoad?()
    }

    func retryLoad() { load(file: file, isPrimaryUser: isPrimaryUser) }

    private var canRestoreBackup = true

    var backupDate: Date? {
        guard loadFailed, canRestoreBackup else { return nil }
        return file.lastGoodBackup?.date
    }

    func restoreBackup() {
        guard loadFailed, canRestoreBackup, !isRestoring else { return }
        isRestoring = true
        defer { isRestoring = false }
        do {
            guard let backup = file.lastGoodBackup else { throw CocoaError(.fileReadCorruptFile) }
            try file.restoreTraining(backup.bytes)
            retryLoad()
            if !loadFailed { onChange?() }
        } catch { saveError = error.localizedDescription }
    }

    var log: TrainingLog { TrainingLog(workouts: data.workouts, importedCredits: data.importedSessionCredits, units: profile.units) }

    // MARK: Sample data for Insights

    /// "Preview with sample data": Insights screens show eight weeks of made-up training until you have your own.
    @Published var previewsSampleData = UserDefaults.standard.bool(forKey: "previewsSampleData") {
        didSet { UserDefaults.standard.set(previewsSampleData, forKey: "previewsSampleData") }
    }

    /// Fewer than this many workouts and Insights can offer the sample.
    static let sampleThreshold = 6

    var isShowingSampleData: Bool { previewsSampleData && data.workouts.count < Self.sampleThreshold }

    /// Workouts for Insights: yours, or the sample while previewing. Never saved.
    var insightWorkouts: [CompletedWorkout] {
        isShowingSampleData ? SampleData.workouts() : data.workouts
    }

    var insightData: TrainingData {
        guard isShowingSampleData else { return data }
        var copy = data
        copy.workouts = SampleData.workouts()
        return copy
    }

    /// Log that also counts workouts from other apps (read from Apple Health) toward goals and streak.
    /// Only for the device owner: Health holds their workouts, not other household members'.
    func log(including external: [ExternalWorkout]) -> TrainingLog {
        TrainingLog(workouts: data.workouts, external: isPrimaryUser ? external : [],
                    importedCredits: data.importedSessionCredits, units: profile.units)
    }

    /// The device owner's data, whoever is active (for the watch).
    func primaryData() -> TrainingData? {
        if isPrimaryUser { return allowsOwnerServices ? data : nil }
        return try? ownerFile.loadTraining()
    }

    /// Records a workout for the device owner, whoever is active (a workout from their watch).
    @discardableResult
    func recordForPrimary(_ workout: CompletedWorkout) -> Bool {
        if saveWatchWorkout(workout) {
            pendingWatchWorkouts.removeValue(forKey: workout.id)
            return true
        }
        pendingWatchWorkouts[workout.id] = workout
        return false
    }

    func retryWatchWorkouts() {
        for workout in Array(pendingWatchWorkouts.values) { recordForPrimary(workout) }
    }

    private func saveWatchWorkout(_ workout: CompletedWorkout) -> Bool {
        if isPrimaryUser {
            guard allowsOwnerServices else { return false }
            if data.hasHandled(workout) { return true }
            return record(workout)
        }
        do {
            var owner = try ownerFile.loadTraining()
            guard !owner.hasHandled(workout) else { return true }
            owner.workouts.append(workout)
            try ownerFile.saveTraining(owner)
            return true
        } catch {
            saveError = String(localized: "Couldn’t save the device owner’s Watch workout. \(error.localizedDescription)")
            return false
        }
    }
    var profile: TrainingProfile { data.profile }
    var hasBenchmark: Bool { data.latestBenchmark != nil }
    var canSetBenchmarkEstimate: Bool { data.programBenchmark == nil && data.program == nil && !loadFailed }

    @discardableResult
    func setBenchmarkEstimate(pushUps: Int, plankSeconds: Int, squatsIn60: Int, runWalkMeters: Double,
                              profile: TrainingProfile, goalMinutes: Int, now: Date = Date()) -> Bool {
        guard canSetBenchmarkEstimate, pushUps >= 0, plankSeconds >= 0, squatsIn60 >= 0,
              runWalkMeters.isFinite, runWalkMeters >= 0 else { return false }
        let estimate = BenchmarkResult(date: now, pushUps: pushUps, plankSeconds: plankSeconds,
                                       squatsIn60: squatsIn60, runWalkMeters: runWalkMeters, estimated: true)
        return update {
            $0.profile = profile
            $0.profileUpdatedAt = now
            $0.hasCompletedOnboarding = true
            $0.benchmarkEstimate = estimate
            startProgram(.foundations, from: estimate, goalMinutes: goalMinutes, now: now, data: &$0)
        }
    }

    @discardableResult
    func completeOnboarding(profile: TrainingProfile) -> Bool {
        update {
            $0.profile = profile
            $0.hasCompletedOnboarding = true
            $0.profileUpdatedAt = Date()
        }
    }

    @discardableResult
    func updateProfile(_ change: (inout TrainingProfile) -> Void) -> Bool {
        update {
            change(&$0.profile)
            $0.profileUpdatedAt = Date()
        }
    }

    /// Saves a benchmark and starts a block from it. A re-test at the end of a finished block
    /// moves up a level (Foundations → Build → Peak); otherwise the current level restarts.
    @discardableResult
    func recordBenchmark(_ result: BenchmarkResult, goalMinutes: Int, scheduledWorkoutID: UUID? = nil) -> Bool {
        guard result.isMeasured else { return false }
        var completingSessionID: UUID?
        if let scheduledWorkoutID {
            completingSessionID = data.workouts.first { $0.id == scheduledWorkoutID && $0.kind == .benchmark }?.programSessionID
        }
        let completed = log.completedSessionIDs
        let finishedByRetest = completingSessionID.map { id in
            data.program?.weeks.flatMap(\.sessions).allSatisfy {
                $0.id == id || completed.contains($0.id)
            } ?? false
        } ?? false
        let level = (blockIsFinished || finishedByRetest) ? currentLevel.next : currentLevel
        return update {
            if completingSessionID != nil, let index = $0.workouts.firstIndex(where: { $0.id == scheduledWorkoutID }) {
                $0.workouts[index].programCredit?.markedCompleteAt = Date()
            }
            $0.benchmarks.append(result)
            startProgram(level, from: result, goalMinutes: goalMinutes, now: result.date, data: &$0)
        }
    }

    var currentLevel: ProgramLevel { data.program?.resolvedLevel ?? .foundations }

    /// Every session of the current block is done.
    var blockIsFinished: Bool {
        guard let program = data.program else { return false }
        return log.nextSession(in: program) == nil
    }

    struct GoalChangePreview: Identifiable {
        let id = UUID()
        let goal: TrainingGoal
        let program: Program?
        let replacesProgram: Bool
        fileprivate let generation: UUID
        fileprivate let currentGoal: TrainingGoal
        fileprivate let currentProgram: Program?
        fileprivate let inputs: ProgramInputs?
    }

    func previewGoalChange(to goal: TrainingGoal, goalMinutes: Int) -> GoalChangePreview? {
        guard !loadFailed, goal != profile.goal else { return nil }
        let inputs = programInputs(for: goal, goalMinutes: goalMinutes)
        guard data.program == nil || inputs != nil else { return nil }
        return GoalChangePreview(
            goal: goal, program: inputs.map { generator.program(currentLevel, $0) },
            replacesProgram: data.program != nil, generation: generation,
            currentGoal: profile.goal, currentProgram: data.program, inputs: inputs)
    }

    @discardableResult
    func applyGoalChange(_ preview: GoalChangePreview, goalMinutes: Int, now: Date = Date()) -> Bool {
        guard !loadFailed, preview.generation == generation, preview.currentGoal == profile.goal,
              preview.currentProgram == data.program,
              preview.inputs == programInputs(for: preview.goal, goalMinutes: goalMinutes) else { return false }
        return update {
            $0.profile.goal = preview.goal
            $0.profileUpdatedAt = now
            if let program = preview.program {
                installProgram(program, now: now, data: &$0)
            }
        }
    }

    private func programInputs(for goal: TrainingGoal, goalMinutes: Int) -> ProgramInputs? {
        data.programBenchmark.map {
            ProgramInputs(benchmark: $0, equipment: profile.equipment,
                          dailyGoalMinutes: goalMinutes, daysPerWeek: profile.daysPerWeek, goal: goal)
        }
    }

    /// Rebuilds the block from the latest benchmark (after equipment / days / goal changes).
    /// `advance` moves to the next level (used when a block is complete).
    /// Workouts already done stay in history; the new block starts at week 1.
    func rebuildProgram(goalMinutes: Int, advance: Bool = false, now: Date = Date()) {
        guard let latest = data.programBenchmark else { return }
        let level = advance ? currentLevel.next : currentLevel
        update {
            startProgram(level, from: latest, goalMinutes: goalMinutes, now: now, data: &$0)
        }
    }

    private func startProgram(_ level: ProgramLevel, from benchmark: BenchmarkResult, goalMinutes: Int,
                              now: Date, data: inout TrainingData) {
        let program = generator.program(level, ProgramInputs(
            benchmark: benchmark, equipment: data.profile.equipment,
            dailyGoalMinutes: goalMinutes, daysPerWeek: data.profile.daysPerWeek, goal: data.profile.goal))
        installProgram(program, now: now, data: &data)
    }

    private func installProgram(_ program: Program, now: Date, data: inout TrainingData) {
        data.program = program
        data.programStartedAt = now
        data.arrangeScheduleForNewProgram(now: now)
    }

    // MARK: Training calendar

    func saveSchedule(_ proposed: TrainingSchedule, replacing original: TrainingSchedule?,
                      completed: Set<UUID>, now: Date = Date()) -> Bool {
        guard data.trainingSchedule == original, data.program?.id == proposed.programID,
              log.completedSessionIDs == completed, (3...6).contains(proposed.weekdays.count),
              proposed.weekdays.isSubset(of: Set(1...7)) else { return false }
        var schedule = proposed
        schedule.updatedAt = now
        schedule.revision = UUID()
        return update {
            $0.trainingSchedule = schedule
            if $0.profile.daysPerWeek != schedule.weekdays.count {
                $0.profile.daysPerWeek = schedule.weekdays.count
                $0.profileUpdatedAt = now
            }
        }
    }

    func canCredit(_ workout: ExternalWorkout, to entry: TrainingSchedule.Entry, now: Date = Date()) -> Bool {
        allowsOwnerServices && data.activeSchedule?.entries.contains(entry) == true &&
            data.program?.weeks.contains(where: { $0.sessions.contains { $0.id == entry.id } }) == true &&
            data.importedSessionCredits[workout.id] == nil &&
            !log.programStatus(for: entry.id).isComplete &&
            workout.startDate >= (data.programStartedAt ?? .distantPast) &&
            workout.endDate <= now && workout.durationSeconds > 0 &&
            ImportedSessionCredit.matches(workout, kind: entry.kind)
    }

    func creditImportedWorkout(_ workout: ExternalWorkout, to entry: TrainingSchedule.Entry, now: Date = Date()) -> Bool {
        guard canCredit(workout, to: entry, now: now) else { return false }
        return update { $0.importedSessionCredits[workout.id] = ImportedSessionCredit(sessionID: entry.id,
                                                                                      completedAt: workout.endDate) }
    }

    // MARK: Challenges

    func join(_ challenge: Challenge, now: Date = Date()) {
        update {
            $0.challenges.removeAll { $0.challengeID == challenge.id }
            $0.challenges.append(ChallengeEnrollment(challengeID: challenge.id, startedAt: now))
            $0.challengesUpdatedAt = now
        }
    }

    func leave(_ challenge: Challenge) {
        update {
            $0.challenges.removeAll { $0.challengeID == challenge.id }
            $0.challengesUpdatedAt = Date()
        }
    }

    func progress(for challenge: Challenge, now: Date = Date()) -> ChallengeProgress? {
        guard let enrollment = data.challenges.first(where: { $0.challengeID == challenge.id }) else { return nil }
        // Only days done since (re)joining count.
        let since = data.workouts.filter { $0.date >= enrollment.startedAt.addingTimeInterval(-60) }
        return ChallengeProgress(challenge: challenge, enrollment: enrollment, workouts: since, now: now)
    }

    var activeChallenges: [ChallengeProgress] {
        ChallengeCatalog.all.compactMap { progress(for: $0) }.filter { !$0.isComplete }
    }

    // MARK: Workouts

    /// Adds a workout. Ignores one already saved (the watch may send the same workout twice).
    @discardableResult
    func record(_ workout: CompletedWorkout) -> Bool {
        guard !loadFailed, !data.hasHandled(workout) else { return false }
        return update { $0.workouts.append(workout) }
    }

    @discardableResult
    func markProgramSessionComplete(_ id: UUID, now: Date = Date()) -> Bool {
        guard log.programStatus(for: id) == .partial,
              data.program?.weeks.flatMap(\.sessions).contains(where: { $0.id == id && $0.kind != .benchmark }) == true,
              let latest = log.workouts.last(where: { $0.programSessionID == id && $0.programCredit != nil }),
              let index = data.workouts.firstIndex(where: { $0.id == latest.id }) else { return false }
        return update { $0.workouts[index].programCredit?.markedCompleteAt = now }
    }

    @discardableResult
    func reviewWeightUnits(_ units: UnitSystem, for id: UUID, now: Date = Date()) -> Bool {
        guard let index = data.workouts.firstIndex(where: { $0.id == id && $0.canReviewWeightUnits }) else { return false }
        let workout = data.workouts[index]
        if workout.loggedWeightUnits == units, workout.weightUnitsReviewedAt != nil { return true }
        return update {
            $0.workouts[index].loggedWeightUnits = units
            $0.workouts[index].weightUnitsReviewedAt = max(now, workout.weightUnitsReviewedAt?.addingTimeInterval(0.001) ?? now)
        }
    }

    func deleteWorkout(id: UUID) {
        update {
            $0.workouts.removeAll { $0.id == id }
            $0.deletedWorkoutIDs.insert(id)   // so iCloud sync doesn't bring it back
            $0.workoutFeedback.removeValue(forKey: id)
        }
    }

    @discardableResult
    func setWorkoutFeedback(_ feedback: WorkoutFeedback?, for id: UUID, now: Date = Date()) -> Bool {
        guard !loadFailed, data.workouts.contains(where: { $0.id == id && $0.kind != .benchmark }) else { return false }
        let value = feedback?.normalized
        guard value?.isEmpty != true else { return false }
        if data.workoutFeedback[id]?.feedback == value { return true }
        return update {
            $0.workoutFeedback[id] = WorkoutFeedbackEdit(feedback: value, now: now, after: $0.workoutFeedback[id])
        }
    }

    // MARK: Custom workouts

    /// Adds or updates a workout the person built.
    @discardableResult
    func saveCustom(_ workout: CustomWorkout, now: Date = Date()) -> Bool {
        var workout = workout
        workout.name = workout.name.trimmingCharacters(in: .whitespacesAndNewlines)
        workout.items = workout.items.map(\.clamped)
        workout.updatedAt = now
        return update {
            if let index = $0.customWorkouts.firstIndex(where: { $0.id == workout.id }) {
                $0.customWorkouts[index] = workout
            } else {
                $0.customWorkouts.append(workout)
            }
            $0.customWorkouts.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    func deleteCustom(id: UUID) {
        update {
            $0.customWorkouts.removeAll { $0.id == id }
            $0.deletedCustomWorkoutIDs.insert(id)
            $0.workoutFavorites.removeAll { $0.id == .custom(id) }
        }
    }

    @discardableResult
    func setWorkoutFavorite(_ id: WorkoutCatalogID, isFavorite: Bool, now: Date = Date()) -> Bool {
        guard id.canFavorite else { return false }
        if let custom = id.customID, !data.customWorkouts.contains(where: { $0.id == custom }) { return false }
        return update {
            $0.workoutFavorites.removeAll { $0.id == id }
            $0.workoutFavorites.append(WorkoutFavorite(id: id, isFavorite: isFavorite, updatedAt: now))
            $0.workoutFavorites.sort { $0.id.sortKey < $1.id.sortKey }
        }
    }

    // MARK: Sync

    /// Called after every local change (iCloud sync and the watch listen here).
    var onChange: (() -> Void)?
    var onRemoteChange: (() -> Void)?

    /// Replaces the data with a merged copy from iCloud. Doesn't call `onChange`, so it doesn't echo back.
    @discardableResult
    func replaceAll(with merged: TrainingData) -> Bool {
        guard !loadFailed else { return false }
        if merged == data { return true }
        guard update(notify: false, { $0 = merged }) else { return false }
        onRemoteChange?()
        return true
    }

    func resetAll() {
        guard !loadFailed else { return }
        do {
            _ = try file.loadTraining()
            try file.save(TrainingData())
            retryLoad()
            try file.clearAuxiliaryFiles()
            onChange?()
        } catch { saveError = error.localizedDescription }
    }

    @discardableResult
    private func update(notify: Bool = true, _ change: (inout TrainingData) -> Void) -> Bool {
        guard !loadFailed else { return false }
        var next = data
        change(&next)
        do {
            try file.saveTraining(next)
            saveError = nil
            data = next
            if notify { onChange?() }
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }
}

private extension TrainingData {
    func hasHandled(_ workout: CompletedWorkout) -> Bool {
        deletedWorkoutIDs.contains(workout.id) || workouts.contains { $0.id == workout.id }
    }
}

extension JSONFileStore where Value == TrainingData {
    private var backups: [URL] {
        ["previous", "older"].map { url.appendingPathExtension($0) }
    }

    func loadTraining() throws -> TrainingData {
        if let data = try load() { return data }
        for backup in backups {
            if try Self(url: backup).load() != nil { throw CocoaError(.fileReadNoSuchFile) }
        }
        return TrainingData()
    }

    var lastGoodBackup: (bytes: Data, date: Date)? {
        for backup in backups {
            guard let bytes = try? Data(contentsOf: backup), (try? Self.decode(bytes)) != nil,
                  let date = try? backup.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { continue }
            return (bytes, date)
        }
        return nil
    }

    func saveTraining(_ value: TrainingData) throws {
        let next = try Self.encode(value)
        let previous: Data?
        do {
            let bytes = try Data(contentsOf: url)
            _ = try Self.decode(bytes)
            previous = bytes
        } catch CocoaError.fileReadNoSuchFile {
            _ = try loadTraining()
            previous = nil
        }
        if let previous {
            // Each replacement is atomic. If rotation or the final write fails, the
            // primary stays at the last successful save.
            if let backup = lastGoodBackup, backup.bytes != previous {
                try writeBackup(backup.bytes, to: backups[1], dated: backup.date)
            }
            let date = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            try writeBackup(previous, to: backups[0], dated: date)
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try next.write(to: url, options: .atomic)
    }

    private func writeBackup(_ bytes: Data, to destination: URL, dated date: Date?) throws {
        try bytes.write(to: destination, options: .atomic)
        if let date {
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: destination.path)
        }
    }

    func restoreTraining(_ bytes: Data) throws {
        let damaged = url.appendingPathExtension("damaged")
        do {
            try FileManager.default.copyItem(at: url, to: damaged)
        } catch CocoaError.fileNoSuchFile {
            // Recovery can also start from a missing primary.
        } catch CocoaError.fileReadNoSuchFile {
        } catch CocoaError.fileWriteFileExists {
            // Keep the first damaged copy. A failed restore can be retried.
        }
        try bytes.write(to: url, options: .atomic)
    }

    func clearAuxiliaryFiles() throws {
        for fileURL in backups + ["active", "damaged"].map({ url.appendingPathExtension($0) }) {
            try Self(url: fileURL).delete()
        }
    }
}
