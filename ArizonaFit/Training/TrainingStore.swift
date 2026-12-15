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
    private let generator = ProgramGenerator()

    /// False while someone other than the device owner is training: Apple Health, the watch
    /// and iCloud belong to the owner, so their data stays out of this person's log.
    @Published private(set) var isPrimaryUser: Bool

    init(file: JSONFileStore<TrainingData> = TrainingStore.primaryFile, isPrimaryUser: Bool = true) {
        self.file = file
        self.isPrimaryUser = isPrimaryUser
        self.data = (try? file.load()) ?? TrainingData()
    }

    /// Switches to another household member's training.
    func load(file: JSONFileStore<TrainingData>, isPrimaryUser: Bool) {
        self.file = file
        self.isPrimaryUser = isPrimaryUser
        data = (try? file.load()) ?? TrainingData()
    }

    var log: TrainingLog { TrainingLog(workouts: data.workouts) }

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
        TrainingLog(workouts: data.workouts, external: isPrimaryUser ? external : [])
    }

    /// The device owner's data, whoever is active (for the watch).
    func primaryData() -> TrainingData {
        isPrimaryUser ? data : ((try? Self.primaryFile.load()) ?? TrainingData())
    }

    /// Records a workout for the device owner, whoever is active (a workout from their watch).
    func recordForPrimary(_ workout: CompletedWorkout) {
        guard !isPrimaryUser else { record(workout); return }
        var owner = (try? Self.primaryFile.load()) ?? TrainingData()
        guard !owner.workouts.contains(where: { $0.id == workout.id }),
              !owner.deletedWorkoutIDs.contains(workout.id) else { return }
        owner.workouts.append(workout)
        try? Self.primaryFile.save(owner)
    }
    var profile: TrainingProfile { data.profile }
    var hasBenchmark: Bool { !data.benchmarks.isEmpty }

    func completeOnboarding(profile: TrainingProfile) {
        update {
            $0.profile = profile
            $0.hasCompletedOnboarding = true
            $0.profileUpdatedAt = Date()
        }
    }

    func updateProfile(_ change: (inout TrainingProfile) -> Void) {
        update {
            change(&$0.profile)
            $0.profileUpdatedAt = Date()
        }
    }

    /// Saves a benchmark and starts a block from it. A re-test at the end of a finished block
    /// moves up a level (Foundations → Build → Peak); otherwise the current level restarts.
    func recordBenchmark(_ result: BenchmarkResult, goalMinutes: Int) {
        let level = blockIsFinished ? currentLevel.next : (data.program == nil ? .foundations : currentLevel)
        update {
            $0.benchmarks.append(result)
            $0.program = generator.program(level, ProgramInputs(
                benchmark: result, equipment: $0.profile.equipment,
                dailyGoalMinutes: goalMinutes, daysPerWeek: $0.profile.daysPerWeek))
            $0.programStartedAt = result.date
        }
    }

    var currentLevel: ProgramLevel { data.program?.resolvedLevel ?? .foundations }

    /// Every session of the current block is done.
    var blockIsFinished: Bool {
        guard let program = data.program else { return false }
        return log.nextSession(in: program) == nil
    }

    /// Rebuilds the block from the latest benchmark (after equipment / days / goal changes).
    /// `advance` moves to the next level (used when a block is complete).
    /// Workouts already done stay in history; the new block starts at week 1.
    func rebuildProgram(goalMinutes: Int, advance: Bool = false, now: Date = Date()) {
        guard let latest = data.latestBenchmark else { return }
        let level = advance ? currentLevel.next : currentLevel
        update {
            $0.program = generator.program(level, ProgramInputs(
                benchmark: latest, equipment: $0.profile.equipment,
                dailyGoalMinutes: goalMinutes, daysPerWeek: $0.profile.daysPerWeek))
            $0.programStartedAt = now
        }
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
    func record(_ workout: CompletedWorkout) {
        guard !data.workouts.contains(where: { $0.id == workout.id }),
              !data.deletedWorkoutIDs.contains(workout.id) else { return }
        update { $0.workouts.append(workout) }
    }

    func deleteWorkout(id: UUID) {
        update {
            $0.workouts.removeAll { $0.id == id }
            $0.deletedWorkoutIDs.insert(id)   // so iCloud sync doesn't bring it back
        }
    }

    // MARK: Custom workouts

    /// Adds or updates a workout the person built.
    func saveCustom(_ workout: CustomWorkout, now: Date = Date()) {
        var workout = workout
        workout.name = workout.name.trimmingCharacters(in: .whitespacesAndNewlines)
        workout.items = workout.items.map(\.clamped)
        workout.updatedAt = now
        update {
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
        }
    }

    // MARK: Sync

    /// Called after every local change (iCloud sync and the watch listen here).
    var onChange: (() -> Void)?

    /// Replaces the data with a merged copy from iCloud. Doesn't call `onChange`, so it doesn't echo back.
    func replaceAll(with merged: TrainingData) {
        guard merged != data else { return }
        update(notify: false) { $0 = merged }
    }

    func resetAll() {
        update { $0 = TrainingData() }
    }

    private func update(notify: Bool = true, _ change: (inout TrainingData) -> Void) {
        change(&data)
        if notify { onChange?() }
        do {
            try file.save(data)
        } catch {
            assertionFailure("Saving training data failed: \(error)")
        }
    }
}
