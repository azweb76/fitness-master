import Foundation
import Combine
import Darwin

/// Owns `TrainingData` and saves it to disk after every change.
@MainActor
final class TrainingStore: ObservableObject {
    @Published private(set) var data: TrainingData

    /// The app's store. Siri intents use it too, so a log from Siri shows up immediately and isn't overwritten.
    /// It holds the training of whoever is active in the household.
    static let shared: TrainingStore = {
        let household = Household.load(onCreate: { RogueEchoPairing.adoptEarlierMonitors(for: $0.primary.id) })
        return TrainingStore(file: .applicationSupport(named: Household.fileName(for: household.active)),
                             isPrimaryUser: household.active.isPrimary, savedPlansOnly: true)
    }()

    /// The primary person's file (their Apple Health, Watch and iCloud).
    nonisolated static let primaryFile = JSONFileStore<TrainingData>.applicationSupport(named: "training.json")

    private var file: JSONFileStore<TrainingData>
    var workoutCheckpointFile: JSONFileStore<WorkoutCheckpoint> {
        JSONFileStore(url: file.url.appendingPathExtension("active"))
    }
    /// Games not yet in workout history.
    var gameWorkoutsFolder: URL { file.url.appendingPathExtension("games") }

    private let ownerFile: JSONFileStore<TrainingData>
    private let savedPlansOnly: Bool
    private let generator = ProgramGenerator()
    private var pendingWatchWorkouts: [UUID: CompletedWorkout] = [:]
    private var saveRevision = UUID()
    private var pendingBackgroundSave: (id: UUID, task: Task<BackgroundUpdateResult, Never>)?

    // A load invalidates operations started under the previous profile.
    private(set) var generation = UUID()
    var onProfileLoad: (() -> Void)?
    var milestoneExternalWorkouts: (() -> [ExternalWorkout])?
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
         ownerFile: JSONFileStore<TrainingData>? = nil, savedPlansOnly: Bool = false) {
        self.file = file
        self.savedPlansOnly = savedPlansOnly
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
        if savedPlansOnly {
            let now = Date()
            var next = data
            let assignedLocations = next.assignDefaultLocationsToLegacyWorkouts()
            next.useSavedPlans(now: now, calendar: .current, preserving: startedProgramSessionID)
            if assignedLocations {
                next.rebuildSavedPlanSchedule(now: now, calendar: .current, preserving: startedProgramSessionID)
            }
            if next != data { update { $0 = next } }
        }
        retryWatchWorkouts()
        onProfileLoad?()
        refreshMilestoneAwards()
    }

    func startXPDecayIfNeeded(now: Date = Date()) {
        guard data.hasCompletedOnboarding, data.xpDecayStartedAt == nil else { return }
        update { $0.xpDecayStartedAt = now }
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
        guard var owner = try? ownerFile.loadTraining() else { return nil }
        if savedPlansOnly {
            let now = Date()
            let assignedLocations = owner.assignDefaultLocationsToLegacyWorkouts()
            owner.useSavedPlans(now: now, calendar: .current)
            if assignedLocations { owner.rebuildSavedPlanSchedule(now: now, calendar: .current) }
        }
        return owner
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
            owner.awardMilestones(external: milestoneExternalWorkouts?() ?? [])
            try ownerFile.saveTraining(owner)
            return true
        } catch {
            saveError = String(localized: "Couldn’t save the device owner’s Watch workout. \(error.localizedDescription)")
            return false
        }
    }
    var profile: TrainingProfile { data.profile }
    var hasBenchmark: Bool { data.latestBenchmark != nil }
    var canSetBenchmarkEstimate: Bool { !data.usesSavedPlans && data.programBenchmark == nil && data.program == nil && !loadFailed }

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

    @discardableResult
    func updateProfileInBackground(_ change: @escaping @Sendable (inout TrainingProfile) -> Void) async -> Bool {
        let now = Date()
        return await updateInBackground(now: now) {
            change(&$0.profile)
            $0.profileUpdatedAt = now
            return true
        } != .failed
    }

    func isEquipmentLocationUsedByWorkouts(_ id: String) -> Bool {
        data.customWorkouts.contains { $0.equipmentLocationID == id }
    }

    @discardableResult
    func deleteEquipmentLocation(_ id: String) -> Bool {
        guard profile.equipmentLocation(id)?.isCustom == true, !isEquipmentLocationUsedByWorkouts(id) else { return false }
        return updateProfile { $0.removeEquipmentLocation(id) }
    }

    /// Saves a benchmark and starts a block from it. A re-test at the end of a finished block
    /// moves up a level (Foundations → Build → Peak); otherwise the current level restarts.
    @discardableResult
    func recordBenchmark(_ result: BenchmarkResult, goalMinutes: Int, scheduledWorkoutID: UUID? = nil) -> Bool {
        guard result.isMeasured, !data.usesSavedPlans else { return false }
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
            if $0.activeSchedule == nil || $0.profile.planDuration == nil {
                startProgram(level, from: result, goalMinutes: goalMinutes, now: result.date, data: &$0)
            }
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
        let duration: TrainingPlanDuration?
        let daysPerWeek: Int
        let goalMinutes: Int
        let program: Program?
        let scheduledDays: [UUID: TrainingDay]?
        let replacesProgram: Bool
        fileprivate let generation: UUID
        fileprivate let currentGoal: TrainingGoal
        fileprivate let currentDuration: TrainingPlanDuration?
        fileprivate let currentDaysPerWeek: Int
        fileprivate let currentPlanMinutes: Int?
        fileprivate let currentProgram: Program?
        fileprivate let inputs: ProgramInputs?
    }

    func previewGoalChange(to goal: TrainingGoal, goalMinutes: Int) -> GoalChangePreview? {
        guard goal != profile.goal else { return nil }
        return previewPlan(goal: goal, duration: profile.planDuration, daysPerWeek: profile.daysPerWeek,
                           goalMinutes: profile.planMinutes ?? goalMinutes)
    }

    func previewPlan(goal: TrainingGoal, duration: TrainingPlanDuration?, daysPerWeek: Int,
                     goalMinutes: Int, now: Date = Date()) -> GoalChangePreview? {
        guard !loadFailed, (3...6).contains(daysPerWeek),
              duration?.endDay.map({ $0 >= TrainingDay(now, calendar: .current) }) != false else { return nil }
        let inputs = programInputs(for: goal, daysPerWeek: daysPerWeek, goalMinutes: goalMinutes)
        guard data.program == nil || inputs != nil else { return nil }
        let program = inputs.map { generator.program(currentLevel, $0) }
        var scheduledDays: [UUID: TrainingDay]?
        if let program, let duration {
            var draft = data
            draft.profile.planDuration = duration
            draft.profile.daysPerWeek = daysPerWeek
            if installConfiguredProgram(program, now: now, data: &draft) {
                let ids = Set(program.weeks.flatMap(\.sessions).map(\.id))
                scheduledDays = Dictionary(draft.activeSchedule?.entries.filter { ids.contains($0.id) }
                    .map { ($0.id, $0.day) } ?? [], uniquingKeysWith: { _, day in day })
            } else {
                return nil
            }
        }
        return GoalChangePreview(
            goal: goal, duration: duration, daysPerWeek: daysPerWeek, goalMinutes: goalMinutes,
            program: program, scheduledDays: scheduledDays,
            replacesProgram: data.program != nil, generation: generation,
            currentGoal: profile.goal, currentDuration: profile.planDuration, currentDaysPerWeek: profile.daysPerWeek,
            currentPlanMinutes: profile.planMinutes, currentProgram: data.program, inputs: inputs)
    }

    @discardableResult
    func applyGoalChange(_ preview: GoalChangePreview, goalMinutes: Int, now: Date = Date()) -> Bool {
        guard !loadFailed, preview.generation == generation, preview.currentGoal == profile.goal,
              preview.currentDuration == profile.planDuration, preview.currentDaysPerWeek == profile.daysPerWeek,
              preview.currentPlanMinutes == profile.planMinutes, preview.currentProgram == data.program,
              preview.goalMinutes == goalMinutes,
              preview.inputs == programInputs(for: preview.goal, daysPerWeek: preview.daysPerWeek, goalMinutes: goalMinutes),
              preview.duration?.endDay.map({ $0 >= TrainingDay(now, calendar: .current) }) != false else { return false }
        var proposed = data
        proposed.profile.goal = preview.goal
        proposed.profile.planDuration = preview.duration
        if preview.duration != nil { proposed.profile.planMinutes = goalMinutes }
        proposed.profile.daysPerWeek = preview.daysPerWeek
        proposed.profileUpdatedAt = now
        if let program = preview.program, !installConfiguredProgram(program, now: now, data: &proposed) { return false }
        return update { $0 = proposed }
    }

    private func programInputs(for goal: TrainingGoal, daysPerWeek: Int, goalMinutes: Int) -> ProgramInputs? {
        data.programBenchmark.map {
            ProgramInputs(benchmark: $0, equipment: profile.equipment,
                          dailyGoalMinutes: goalMinutes, daysPerWeek: daysPerWeek, goal: goal)
        }
    }

    /// Rebuilds the block from the latest benchmark (after equipment / days / goal changes).
    /// `advance` moves to the next level (used when a block is complete).
    /// Workouts already done stay in history; the new block starts at week 1.
    func rebuildProgram(goalMinutes: Int, advance: Bool = false, now: Date = Date()) {
        guard !data.usesSavedPlans, data.activeCustomPlan == nil, let latest = data.programBenchmark, !data.planHasEnded(on: now) else { return }
        let level = advance ? currentLevel.next : currentLevel
        update {
            startProgram(level, from: latest, goalMinutes: goalMinutes, now: now, data: &$0)
        }
    }

    func advanceCalendarPlanIfNeeded(goalMinutes: Int, now: Date = Date(), calendar: Calendar = .current) {
        guard let next = calendarBlockPreview(goalMinutes: goalMinutes, startingOn: now, calendar: calendar) else { return }
        update {
            $0.program = next.program
            $0.programStartedAt = next.programStartedAt
            $0.trainingSchedule = next.trainingSchedule
            $0.savedPlanCalendarThrough = next.savedPlanCalendarThrough
        }
    }

    /// Preview the same rollover that will run on that day, without saving a new block.
    func calendarBlockPreview(goalMinutes: Int, startingOn now: Date, calendar: Calendar = .current) -> TrainingData? {
        guard !loadFailed else { return nil }
        if data.usesSavedPlans {
            let today = TrainingDay(now, calendar: calendar)
            guard data.customTrainingPlans.contains(where: { data.isPlanRunning($0, on: now, calendar: calendar) }),
                  data.savedPlanCalendarThrough.map({ $0 < today.adding(28, calendar: calendar) }) ?? true else { return nil }
            var next = data
            next.rebuildSavedPlanSchedule(now: now, calendar: calendar, preserving: startedProgramSessionID)
            return next == data ? nil : next
        }
        guard profile.planDuration != nil, !data.planHasEnded(on: now, calendar: calendar) else { return nil }
        if let custom = data.activeCustomPlan, let rotation = data.program?.customRotation {
            let today = TrainingDay(now, calendar: calendar)
            if let end = custom.duration.endDay, rotation.scheduledThrough >= end { return nil }
            guard rotation.scheduledThrough < today.adding(28, calendar: calendar) else { return nil }
            var next = data
            next.refreshCustomPlan(custom, now: now, calendar: calendar, preserving: startedProgramSessionID)
            return next == data ? nil : next
        }
        guard let program = data.program, let schedule = data.activeSchedule, let benchmark = data.programBenchmark else { return nil }
        let today = TrainingDay(now, calendar: calendar)
        let sessionIDs = Set(program.weeks.flatMap(\.sessions).map(\.id))
        let lastDay = schedule.entries.filter { sessionIDs.contains($0.id) }.map(\.day).max()
        guard let lastDay, lastDay < today, !schedule.isPaused(today) else { return nil }

        var next = data
        startProgram(blockIsFinished ? currentLevel.next : currentLevel, from: benchmark, goalMinutes: goalMinutes,
                     now: now, calendar: calendar, data: &next)
        guard next.activeSchedule?.entries.contains(where: { $0.day >= today && !sessionIDs.contains($0.id) }) == true else { return nil }
        return next
    }

    private func startProgram(_ level: ProgramLevel, from benchmark: BenchmarkResult, goalMinutes: Int,
                              now: Date, calendar: Calendar = .current, data: inout TrainingData) {
        let program = generator.program(level, ProgramInputs(
            benchmark: benchmark, equipment: data.profile.equipment,
            dailyGoalMinutes: data.profile.planMinutes ?? goalMinutes, daysPerWeek: data.profile.daysPerWeek, goal: data.profile.goal))
        installProgram(program, now: now, calendar: calendar, data: &data)
    }

    private func installProgram(_ program: Program, now: Date, calendar: Calendar = .current, data: inout TrainingData) {
        data.program = program
        data.programStartedAt = now
        data.arrangeScheduleForNewProgram(now: now, calendar: calendar)
    }

    private func installConfiguredProgram(_ program: Program, now: Date, data: inout TrainingData) -> Bool {
        if data.trainingSchedule?.weekdays.count != data.profile.daysPerWeek {
            data.trainingSchedule?.weekdays = TrainingSchedule.defaultWeekdays(frequency: data.profile.daysPerWeek)
        }
        installProgram(program, now: now, data: &data)
        guard data.profile.planDuration != nil else { return true }
        let ids = Set(program.weeks.flatMap(\.sessions).map(\.id))
        return data.activeSchedule?.entries.contains { ids.contains($0.id) } == true
    }

    // MARK: Custom training plans

    private var startedProgramSessionID: UUID? {
        guard let checkpoint = try? workoutCheckpointFile.load(), checkpoint.engine.startedAt != nil else { return nil }
        return checkpoint.request.programSessionID
    }

    /// A started workout keeps its exercises while it's under way. Once it is discarded with nothing logged,
    /// it takes the edits made since.
    func refreshSavedPlanSchedule(now: Date = Date(), calendar: Calendar = .current) {
        guard !loadFailed, data.usesSavedPlans else { return }
        var next = data
        next.rebuildSavedPlanSchedule(now: now, calendar: calendar, preserving: startedProgramSessionID)
        guard next != data else { return }
        update(now: now) { $0.rebuildSavedPlanSchedule(now: now, calendar: calendar, preserving: startedProgramSessionID) }
    }

    @discardableResult
    func saveCustomTrainingPlan(_ draft: CustomTrainingPlan, replacing original: CustomTrainingPlan?,
                                activate: Bool, stop: Bool = false, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let current = data.customTrainingPlans.first { $0.id == draft.id }
        guard current == original, !data.deletedCustomPlanIDs.contains(draft.id) else { return false }
        var plan = draft
        plan.name = plan.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !plan.name.isEmpty, !plan.trainingDays.isEmpty,
              plan.duration.dayCount.map({ $0 > 0 }) ?? true else { return false }
        if data.usesSavedPlans {
            let start = data.savedPlanRuns?[plan.id]?.startedOn ?? TrainingDay(now, calendar: calendar)
            plan.duration = plan.duration.dayBased(startingOn: start, calendar: calendar)
        }
        plan.updatedAt = now
        var next = data
        next.customTrainingPlans.removeAll { $0.id == plan.id }
        next.customTrainingPlans.append(plan)
        if next.usesSavedPlans {
            let started = startedProgramSessionID
            if stop {
                next.stopSavedPlan(plan, now: now, calendar: calendar, preserving: started)
            }
            if activate && !data.isPlanRunning(plan, on: now, calendar: calendar) {
                next.startSavedPlan(plan, now: now, calendar: calendar, preserving: started)
            }
            next.rebuildSavedPlanSchedule(now: now, calendar: calendar, preserving: started)
            if activate {
                let today = TrainingDay(now, calendar: calendar)
                let completed = log.completedSessionIDs
                guard next.activeSchedule?.entries.contains(where: {
                    $0.planID == plan.id && $0.day >= today && !completed.contains($0.id)
                }) == true else { return false }
            }
            return update(now: now) { $0 = next }
        }
        let wasActive = data.program?.customRotation?.planID == plan.id
        if activate || wasActive {
            let today = TrainingDay(now, calendar: calendar)
            if activate && !wasActive, let end = plan.duration.endDay, end < today { return false }
            next.refreshCustomPlan(plan, now: now, calendar: calendar, activating: !wasActive, preserving: startedProgramSessionID)
            if activate && !wasActive {
                let activeIDs = Set(next.program?.weeks.flatMap(\.sessions).map(\.id) ?? [])
                guard next.activeSchedule?.entries.contains(where: { $0.day >= today && activeIDs.contains($0.id) }) == true else {
                    return false
                }
            }
        }
        return update(now: now) { $0 = next }
    }

    func deleteCustomTrainingPlan(_ plan: CustomTrainingPlan, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard data.usesSavedPlans, data.customTrainingPlans.contains(plan) else { return false }
        let started = startedProgramSessionID
        return update(now: now) {
            $0.customTrainingPlans.removeAll { $0.id == plan.id }
            $0.deletedCustomPlanIDs.insert(plan.id)
            $0.savedPlanRuns?[plan.id] = nil
            $0.rebuildSavedPlanSchedule(now: now, calendar: calendar, preserving: started)
        }
    }

    func extendCustomCalendar(through day: TrainingDay, now: Date = Date(), calendar: Calendar = .current) {
        if data.usesSavedPlans {
            guard data.savedPlanCalendarThrough.map({ $0 < day }) ?? true,
                  data.customTrainingPlans.contains(where: {
                      guard data.isPlanRunning($0, on: now, calendar: calendar) else { return false }
                      guard let end = data.planEndDay($0, calendar: calendar) else { return true }
                      return data.savedPlanCalendarThrough.map { $0 < end } ?? true
                  }) else { return }
            update(now: now) { $0.rebuildSavedPlanSchedule(now: now, calendar: calendar, through: day, preserving: startedProgramSessionID) }
            return
        }
        guard let plan = data.activeCustomPlan, let rotation = data.program?.customRotation,
              rotation.scheduledThrough < day, plan.duration.endDay.map({ rotation.scheduledThrough < $0 }) ?? true
        else { return }
        update(now: now) { $0.refreshCustomPlan(plan, now: now, calendar: calendar, through: day, preserving: startedProgramSessionID) }
    }

    // MARK: Training calendar

    func saveSchedule(_ proposed: TrainingSchedule, replacing original: TrainingSchedule?,
                      completed: Set<UUID>, now: Date = Date()) -> Bool {
        guard data.trainingSchedule == original, data.program?.id == proposed.programID,
              proposed.endDay == (data.usesSavedPlans ? nil : profile.planDuration?.endDay),
              log.completedSessionIDs == completed,
              data.usesSavedPlans ? proposed.weekdays == original?.weekdays
                  : (data.activeCustomPlan.map({ proposed.weekdays == $0.trainingDays }) ?? (3...6).contains(proposed.weekdays.count)),
              proposed.weekdays.isSubset(of: Set(1...7)) else { return false }
        var schedule = proposed
        schedule.updatedAt = now
        schedule.revision = UUID()
        return update {
            $0.trainingSchedule = schedule
            if $0.usesSavedPlans {
                $0.rebuildSavedPlanSchedule(now: now, calendar: .current, through: schedule.entries.map(\.day).max(),
                                            preserving: startedProgramSessionID)
            } else if let custom = $0.activeCustomPlan {
                $0.refreshCustomPlan(custom, now: now, calendar: .current, preserving: startedProgramSessionID)
            } else if $0.profile.daysPerWeek != schedule.weekdays.count {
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

    func recordInBackground(_ workout: CompletedWorkout) async -> Bool {
        await updateInBackground {
            guard !$0.hasHandled(workout) else { return false }
            $0.workouts.append(workout)
            return true
        } == .saved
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

    func correctLoggedSet(in id: UUID, at index: Int, expected: LoggedSet, generation: UUID,
                          reps: Int?, weight: Double?, units: UnitSystem, now: Date = Date()) -> Bool {
        guard generation == self.generation,
              let workoutIndex = data.workouts.firstIndex(where: { $0.id == id }) else { return false }
        var workout = data.workouts[workoutIndex]
        guard workout.log.indices.contains(index), workout.log[index] == expected,
              (workout.replay?.units ?? workout.loggedWeightUnits ?? profile.units) == units,
              workout.correctSet(at: index, reps: reps, weight: weight, units: units, now: now) else { return false }
        return update(now: now) { $0.workouts[workoutIndex] = workout }
    }

    func deleteWorkout(id: UUID) {
        update { Self.removeWorkout(id, from: &$0) }
    }

    func resetStrengthScore(for exerciseID: String, now: Date = Date()) async -> Bool {
        let result = await updateInBackground(now: now) { data in
            guard (data.strengthScoreResetDates[exerciseID] ?? .distantPast) < now else { return false }
            data.strengthScoreResetDates[exerciseID] = now
            return true
        }
        return result != .failed
    }

    func deleteWorkoutInBackground(id: UUID) async {
        _ = await updateInBackground { data in
            guard !data.deletedWorkoutIDs.contains(id) else { return false }
            Self.removeWorkout(id, from: &data)
            return true
        }
    }

    private nonisolated static func removeWorkout(_ id: UUID, from data: inout TrainingData) {
        data.workouts.removeAll { $0.id == id }
        data.deletedWorkoutIDs.insert(id)   // so iCloud sync doesn't bring it back
        data.workoutFeedback.removeValue(forKey: id)
        data.savedRoutes.removeValue(forKey: id)
    }

    @discardableResult
    func editRoute(for id: UUID, name: String? = nil, isFavorite: Bool? = nil, now: Date = Date()) -> Bool {
        guard data.workouts.contains(where: { $0.id == id && $0.route?.isEmpty == false }) else { return false }
        let prior = data.savedRoutes[id]
        let cleanedName = name.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)) }
        let updatedName = cleanedName ?? prior?.name ?? ""
        let updatedFavorite = isFavorite ?? prior?.isFavorite ?? false
        if updatedName == (prior?.name ?? ""), updatedFavorite == (prior?.isFavorite ?? false) { return true }
        let date = max(now, prior?.updatedAt.addingTimeInterval(0.001) ?? now)
        return update { $0.savedRoutes[id] = SavedRoute(name: updatedName, isFavorite: updatedFavorite, updatedAt: date) }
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

    // MARK: Personal milestones

    @discardableResult
    func saveMilestone(id: UUID, title: String, target: MilestoneTarget, external: [ExternalWorkout]? = nil,
                       now: Date = Date()) -> Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, target.isValid, !data.deletedMilestoneIDs.contains(id) else { return false }
        let previous = data.milestones[id]
        let targetSetAt = previous.flatMap { $0.target == target ? $0.targetSetAt : nil } ?? now
        let milestone = PersonalMilestone(id: id, title: name, target: target,
                                          targetSetAt: targetSetAt,
                                          updatedAt: now)
        return update(external: external, now: now) { $0.milestones[id] = milestone }
    }

    @discardableResult
    func completeMilestoneEvent(id: UUID, now: Date = Date()) -> Bool {
        guard let event = data.milestones[id], event.target.metric == .event,
              data.milestoneAwards[id] == nil else { return false }
        return update(now: now) {
            $0.milestoneAwards[id] = MilestoneAward(title: event.title, target: event.target,
                                                     earnedAt: now, revision: event.revision)
        }
    }

    func deleteMilestone(id: UUID) {
        update {
            $0.milestones.removeValue(forKey: id)
            $0.deletedMilestoneIDs.insert(id)
        }
    }

    func refreshMilestoneAwards(external: [ExternalWorkout]? = nil, now: Date = Date()) {
        guard !loadFailed else { return }
        var next = data
        next.awardMilestones(external: scopedMilestoneWorkouts(external), now: now)
        if next.milestoneAwards != data.milestoneAwards {
            update(external: external, now: now) { $0.milestoneAwards = next.milestoneAwards }
        }
    }

    private func scopedMilestoneWorkouts(_ external: [ExternalWorkout]?) -> [ExternalWorkout] {
        allowsOwnerServices ? external ?? milestoneExternalWorkouts?() ?? [] : []
    }

    // MARK: Custom workouts

    /// Adds or updates a workout the person built.
    @discardableResult
    func saveCustom(_ workout: CustomWorkout, now: Date = Date()) -> Bool {
        guard let workout = Self.configuredWorkout(workout, in: data, now: now) else { return false }
        let preserving = startedProgramSessionID
        return update(now: now) {
            Self.putCustomWorkout(workout, in: &$0, now: now, preserving: preserving)
        }
    }

    @discardableResult
    func saveCustomInBackground(_ workout: CustomWorkout, now: Date = Date()) async -> Bool {
        let preserving = startedProgramSessionID
        return await updateInBackground(now: now) { data in
            guard let workout = Self.configuredWorkout(workout, in: data, now: now) else { return false }
            Self.putCustomWorkout(workout, in: &data, now: now, preserving: preserving)
            return true
        } == .saved
    }

    private nonisolated static func configuredWorkout(_ original: CustomWorkout, in data: TrainingData,
                                                      now: Date) -> CustomWorkout? {
        var workout = original
        let existing = data.customWorkouts.first { $0.id == workout.id }
        workout.equipmentLocationID = workout.equipmentLocationID ?? existing?.equipmentLocationID ?? data.profile.defaultEquipmentLocation.id
        guard data.profile.workoutEquipmentLocation(workout.equipmentLocationID) != nil else { return nil }
        workout.name = workout.name.trimmingCharacters(in: .whitespacesAndNewlines)
        workout.clampItems()
        workout.updatedAt = now
        return workout
    }

    private nonisolated static func putCustomWorkout(_ workout: CustomWorkout, in data: inout TrainingData,
                                                    now: Date, preserving: UUID?) {
        if let index = data.customWorkouts.firstIndex(where: { $0.id == workout.id }) {
            data.customWorkouts[index] = workout
        } else {
            data.customWorkouts.append(workout)
        }
        data.customWorkouts.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if data.usesSavedPlans {
            data.rebuildSavedPlanSchedule(now: now, calendar: .current, preserving: preserving)
        } else if let custom = data.activeCustomPlan {
            data.refreshCustomPlan(custom, now: now, calendar: .current, preserving: preserving)
        }
    }

    /// Save the approved workouts and their optional, inactive plan as a single change.
    func saveAIDraft(_ draft: AITrainingDraft, for generation: UUID, now: Date = Date()) -> Bool {
        let ids = Set(draft.workouts.map(\.id))
        guard generation == self.generation, !ids.isEmpty, ids.count == draft.workouts.count,
              ids.isDisjoint(with: data.customWorkouts.map(\.id)),
              ids.isDisjoint(with: data.deletedCustomWorkoutIDs) else { return false }
        let library = ExerciseLibrary.bundled
        guard draft.workouts.allSatisfy({ workout in
            guard workout.isValid, !workout.items(in: .main).isEmpty, let locationID = workout.equipmentLocationID,
                  let location = profile.equipmentLocation(locationID) else { return false }
            return workout.items.allSatisfy { item in
                guard let exercise = library.exercises.first(where: { $0.id == item.exerciseID }) else { return false }
                return AITrainingDraft.allows(exercise, at: location)
            }
        }) else { return false }
        if let plan = draft.plan {
            guard !plan.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !plan.trainingDays.isEmpty,
                  plan.duration.dayCount.map({ $0 > 0 }) ?? true, plan.duration.endDay == nil,
                  !data.customTrainingPlans.contains(where: { $0.id == plan.id }),
                  !data.deletedCustomPlanIDs.contains(plan.id),
                  plan.weekdays.values.joined().allSatisfy({ assignment in
                      guard case .customWorkout(let id) = assignment.source else { return false }
                      return ids.contains(id)
                  }) else { return false }
        }

        return update(now: now) { data in
            data.customWorkouts.append(contentsOf: draft.workouts.map { original in
                var workout = original
                workout.name = workout.name.trimmingCharacters(in: .whitespacesAndNewlines)
                workout.clampItems()
                workout.updatedAt = now
                return workout
            })
            data.customWorkouts.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if var plan = draft.plan {
                plan.name = plan.name.trimmingCharacters(in: .whitespacesAndNewlines)
                plan.updatedAt = now
                data.customTrainingPlans.append(plan)
            }
        }
    }

    /// Deletes a saved workout, unless a plan uses it: then nothing changes and it returns false, and the person
    /// removes it from those plans first.
    @discardableResult
    func deleteCustom(id: UUID) -> Bool {
        guard data.plans(containing: id).isEmpty else { return false }
        let now = Date()
        return update(now: now) {
            $0.customWorkouts.removeAll { $0.id == id }
            $0.deletedCustomWorkoutIDs.insert(id)
            $0.workoutFavorites.removeAll { $0.id == .custom(id) }
            if $0.usesSavedPlans {
                $0.rebuildSavedPlanSchedule(now: now, calendar: .current, preserving: startedProgramSessionID)
            } else if let custom = $0.activeCustomPlan {
                $0.refreshCustomPlan(custom, now: now, calendar: .current, preserving: startedProgramSessionID)
            }
        }
    }

    @discardableResult
    func setWorkoutFavorite(_ id: WorkoutCatalogID, isFavorite: Bool, now: Date = Date()) -> Bool {
        guard id.canFavorite else { return false }
        if let custom = id.customID, !data.customWorkouts.contains(where: { $0.id == custom }) { return false }
        return update { Self.putFavorite(id, isFavorite: isFavorite, now: now, in: &$0) }
    }

    func setWorkoutFavoriteInBackground(_ id: WorkoutCatalogID, isFavorite: Bool) async {
        guard id.canFavorite else { return }
        let now = Date()
        _ = await updateInBackground(now: now) { data in
            if let custom = id.customID, !data.customWorkouts.contains(where: { $0.id == custom }) { return false }
            guard data.favoriteWorkoutIDs.contains(id) != isFavorite else { return false }
            Self.putFavorite(id, isFavorite: isFavorite, now: now, in: &data)
            return true
        }
    }

    private nonisolated static func putFavorite(_ id: WorkoutCatalogID, isFavorite: Bool, now: Date,
                                                in data: inout TrainingData) {
        data.workoutFavorites.removeAll { $0.id == id }
        data.workoutFavorites.append(WorkoutFavorite(id: id, isFavorite: isFavorite, updatedAt: now))
        data.workoutFavorites.sort { $0.id.sortKey < $1.id.sortKey }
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
        let preserving = startedProgramSessionID
        guard update(notify: false, {
            $0 = merged
            Self.normalizeMergedData(&$0, savedPlansOnly: savedPlansOnly, preserving: preserving)
        }) else { return false }
        onRemoteChange?()
        return true
    }

    func mergeFromCloud(_ remote: TrainingData) async -> Bool {
        let savedPlansOnly = savedPlansOnly
        let preserving = startedProgramSessionID
        let result = await updateInBackground(notify: false) { data in
            let merged = TrainingMerge.merge(local: data, remote: remote)
            guard merged != data else { return false }
            data = merged
            Self.normalizeMergedData(&data, savedPlansOnly: savedPlansOnly, preserving: preserving)
            return true
        }
        if result == .saved { onRemoteChange?() }
        return result != .failed
    }

    private nonisolated static func normalizeMergedData(_ data: inout TrainingData, savedPlansOnly: Bool,
                                                        preserving: UUID?) {
        let now = Date()
        let calendar = Calendar.current
        if savedPlansOnly || data.usesSavedPlans {
            data.assignDefaultLocationsToLegacyWorkouts()
            data.useSavedPlans(now: now, calendar: calendar, preserving: preserving)
            data.rebuildSavedPlanSchedule(now: now, calendar: calendar, preserving: preserving)
        } else if let custom = data.activeCustomPlan {
            data.refreshCustomPlan(custom, now: now, calendar: calendar, preserving: preserving)
        }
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
    private func update(notify: Bool = true, external: [ExternalWorkout]? = nil, now: Date = Date(),
                        _ change: (inout TrainingData) -> Void) -> Bool {
        guard !loadFailed else { return false }
        var next = data
        change(&next)
        if next.profile.units != data.profile.units, notify {
            next.preserveLoggedWeightUnits(data.profile.units)
        }
        if !next.milestones.isEmpty,
           next.workouts != data.workouts || next.benchmarks != data.benchmarks ||
           next.milestones != data.milestones || next.profile.units != data.profile.units {
            next.awardMilestones(external: scopedMilestoneWorkouts(external), now: now)
        }
        do {
            try file.saveTraining(next)
            publishSaved(next, notify: notify)
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    private func publishSaved(_ result: TrainingData, notify: Bool) {
        saveRevision = UUID()
        saveError = nil
        data = result
        if notify { onChange?() }
    }

    private enum BackgroundUpdateResult { case saved, unchanged, failed }

    /// Stage the write off the main actor. Rebase if another action commits while it is being prepared.
    private func updateInBackground(notify: Bool = true, now: Date = Date(),
                                    _ change: @escaping @Sendable (inout TrainingData) -> Bool) async -> BackgroundUpdateResult {
        let predecessor = pendingBackgroundSave?.task
        let generation = generation
        let id = UUID()
        let task = Task {
            _ = await predecessor?.value
            guard !Task.isCancelled, generation == self.generation else { return BackgroundUpdateResult.failed }
            return await performBackgroundUpdate(notify: notify, now: now, change)
        }
        pendingBackgroundSave = (id, task)
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if pendingBackgroundSave?.id == id { pendingBackgroundSave = nil }
        return result
    }

    private func performBackgroundUpdate(notify: Bool, now: Date,
                                         _ change: @escaping @Sendable (inout TrainingData) -> Bool) async -> BackgroundUpdateResult {
        let profileGeneration = generation
        let destination = file
        while !Task.isCancelled, generation == profileGeneration, !loadFailed {
            let revision = saveRevision
            let current = data
            let external = scopedMilestoneWorkouts(nil)
            let worker = Task.detached(priority: .userInitiated) { () throws -> (TrainingData, StagedTrainingSave)? in
                var next = current
                guard change(&next) else { return nil }
                if notify, next.profile.units != current.profile.units {
                    next.preserveLoggedWeightUnits(current.profile.units)
                }
                if !next.milestones.isEmpty,
                   next.workouts != current.workouts || next.benchmarks != current.benchmarks ||
                   next.milestones != current.milestones || next.profile.units != current.profile.units {
                    next.awardMilestones(external: external, now: now)
                }
                return (next, try destination.stageTrainingSave(next))
            }
            let result = await worker.result
            if case .success(.some((let next, let staged))) = result {
                defer { staged.discard() }
                guard !Task.isCancelled, generation == profileGeneration else { return .failed }
                if revision != saveRevision { continue }
                do {
                    try staged.commit()
                    publishSaved(next, notify: notify)
                    return .saved
                } catch {
                    saveError = error.localizedDescription
                    return .failed
                }
            }
            guard !Task.isCancelled, generation == profileGeneration else { return .failed }
            if revision != saveRevision { continue }
            if case .failure(let error) = result {
                saveError = error.localizedDescription
                return .failed
            }
            return .unchanged
        }
        return .failed
    }
}

private extension TrainingData {
    func hasHandled(_ workout: CompletedWorkout) -> Bool {
        deletedWorkoutIDs.contains(workout.id) || workouts.contains { $0.id == workout.id }
    }
}

struct StagedTrainingSave: Sendable {
    let folder: URL
    let replacements: [(source: URL, destination: URL)]

    func commit() throws {
        for (source, destination) in replacements {
            try source.withUnsafeFileSystemRepresentation { from in
                try destination.withUnsafeFileSystemRepresentation { to in
                    guard let from, let to else { throw CocoaError(.fileWriteInvalidFileName) }
                    if rename(from, to) != 0 {
                        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                    }
                }
            }
        }
    }

    func discard() {
        try? FileManager.default.removeItem(at: folder)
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
        let staged = try stageTrainingSave(value)
        defer { staged.discard() }
        try staged.commit()
    }

    func stageTrainingSave(_ value: TrainingData) throws -> StagedTrainingSave {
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
        let folder = url.deletingLastPathComponent().appendingPathComponent(".save-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var replacements: [(source: URL, destination: URL)] = []
        func stage(_ bytes: Data, for destination: URL, dated date: Date? = nil) throws {
            let source = folder.appendingPathComponent(destination.lastPathComponent)
            try bytes.write(to: source)
            if let date {
                try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: source.path)
            }
            replacements.append((source, destination))
        }
        do {
            if let previous {
                if let backup = lastGoodBackup, backup.bytes != previous {
                    try stage(backup.bytes, for: backups[1], dated: backup.date)
                }
                let date = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                try stage(previous, for: backups[0], dated: date)
            }
            // Replace history last so an interrupted save keeps the last committed history.
            try stage(next, for: url)
            return StagedTrainingSave(folder: folder, replacements: replacements)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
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
        for fileURL in backups + ["active", "damaged", "games"].map({ url.appendingPathExtension($0) }) {
            try Self(url: fileURL).delete()
        }
    }
}
