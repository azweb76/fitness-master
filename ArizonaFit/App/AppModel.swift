import Foundation
import Combine
import WidgetKit

enum AppTab: String, Hashable, CaseIterable, Identifiable {
    case today, train, progress, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return String(localized: "Today")
        case .train: return String(localized: "Train")
        case .progress: return String(localized: "Progress")
        case .settings: return String(localized: "Settings")
        }
    }

    var symbol: String {
        switch self {
        case .today: return "sun.max.fill"
        case .train: return "figure.strengthtraining.traditional"
        case .progress: return "chart.line.uptrend.xyaxis"
        case .settings: return "gearshape.fill"
        }
    }
}

/// A workout to run full screen.
struct ActiveWorkoutRequest: Identifiable, Codable, Hashable {
    var id = UUID()
    var plan: WorkoutPlan
    var programSessionID: UUID?
    var kind: SessionKind?
    var challengeDay: ChallengeDayRef?
    /// Started from a screen that already showed the exercises (Train's session detail): skip the preview.
    /// A workout with weights never skips it.
    var skipPreview = false
    /// Minutes between water reminders (outdoor walks and runs on hot days).
    var waterEveryMinutes: Int?
    /// Exercises swapped or left out to go easy on sore spots (shown before starting).
    var soreSpotChanges: [SoreSpotSwap.Change] = []
    /// High-impact exercises swapped for low-impact ones (Low impact only is on; shown before starting).
    var lowImpactChanges: [LowImpact.Change] = []
    var spinalLoadChanges: [EquipmentPrescription.Change]?
    var useOriginalMovements: Bool?
    /// Heart rates to stay between during the main part (Zone 2), with nudges when you drift out.
    var zoneRange: HeartRateRange?
    var programTargets: ProgramWorkoutTargets?
    var workoutSource: WorkoutCatalogID?
    var prefersSavedInputs: Bool?
    var durationSource: WorkoutDurationSource?
    var durationSelection: WorkoutDurationSelection?
    var unavailableDurationMinutes: Int?
    var equipmentSource: WorkoutEquipmentSource?
    var equipmentLocationID: String?
    var equipmentCanStart: Bool?
    var equipmentChanges: [EquipmentPrescription.Change]?
}

/// Starts the benchmark flow, optionally as the program's re-test session.
struct BenchmarkRequest: Identifiable, Hashable {
    let id = UUID()
    var programSessionID: UUID?
}

/// Central app composition root. Feature stores live here so tabs share one source of truth.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let training: TrainingStore
    let health: HealthService
    let cloud: CloudSyncService
    let watch: WatchConnector
    let household: HouseholdStore
    let heartRate: LiveHeartRate
    let insights: InsightsLoader
    let location: LocationService
    let heat: HeatService
    let fasting: FastingStore

    @Published var selectedTab: AppTab = .today
    @Published var activeWorkout: ActiveWorkoutRequest? {
        didSet {
            guard oldValue?.id != activeWorkout?.id else { return }
            if oldValue != nil {
                heartRate.stop()
                resumedWorkout = nil
            }
            if let request = activeWorkout {
                if training.allowsOwnerServices, resumedWorkout?.engine.isFinished != true {
                    heartRate.start(kind: request.kind)
                }
            } else {
                workoutPresenter = nil
                refreshWorkoutRecovery()
            }
        }
    }
    @Published var benchmark: BenchmarkRequest?
    @Published var dailyGoalMinutes: Int {
        didSet { defaults.set(dailyGoalMinutes, forKey: Keys.dailyGoalMinutes(for: household.active)) }
    }

    private let defaults: UserDefaults
    private var milestoneUpdates: AnyCancellable?
    private var coachingUpdates: AnyCancellable?
    @Published private(set) var coachTimeBudget: CoachTimeBudget?
    @Published private(set) var coachDeferral: CoachSessionDeferral?
    @Published var workoutRecovery: WorkoutRecoveryState = .none
    @Published private(set) var workoutPresenter: UUID?

    func claimWorkoutPresentation(for scene: UUID) {
        guard activeWorkout != nil, workoutPresenter == nil else { return }
        workoutPresenter = scene
    }
    var resumedWorkout: WorkoutCheckpoint?
    var checkpointWriteID: UUID?
    var finishingCheckpointRequestID: UUID?
    /// The game on screen. It saves itself when it ends.
    var openGameID: UUID?

    private var canStartWorkout: Bool {
        !training.loadFailed && workoutRecovery == .none && activeWorkout == nil && benchmark == nil
    }

    var workoutReadiness: Readiness.Level? {
        training.allowsOwnerServices ? insights.readinessToday?.level : nil
    }

    var workoutMaxHeartRate: Double? {
        training.allowsOwnerServices ? health.maxHeartRate : nil
    }

    init(defaults: UserDefaults = .standard,
         training: TrainingStore? = nil,
         health: HealthService? = nil,
         household: HouseholdStore? = nil) {
        self.defaults = defaults
        self.household = household ?? HouseholdStore(onCreate: { RogueEchoPairing.adoptEarlierMonitors(for: $0.primary.id) })
        self.training = training ?? TrainingStore.shared
        self.health = health ?? HealthService(defaults: defaults)
        self.cloud = CloudSyncService(store: self.training)
        self.watch = WatchConnector(store: self.training)
        self.heartRate = LiveHeartRate(defaults: defaults)
        self.insights = InsightsLoader(health: self.health)
        self.location = LocationService()
        self.heat = HeatService(location: self.location, defaults: defaults)
        self.fasting = FastingStore(defaults: defaults)
        let stored = defaults.integer(forKey: Keys.dailyGoalMinutes(for: self.household.active))
        self.dailyGoalMinutes = stored > 0 ? stored : AppModel.defaultDailyGoalMinutes
        let health = self.health
        self.training.milestoneExternalWorkouts = { [weak health] in health?.externalWorkouts ?? [] }
        self.watch.ownerGoalMinutes = { [defaults] in
            let stored = defaults.integer(forKey: "dailyGoalMinutes")
            return stored > 0 ? stored : AppModel.defaultDailyGoalMinutes
        }
        self.watch.ownerExternalWorkouts = { health.externalWorkouts }
        self.watch.ownerMaxHeartRate = { health.maxHeartRate }
        let fasting = self.fasting
        self.watch.fastingSnapshot = { [weak fasting] in fasting?.watchSnapshot() }
        self.watch.applyFastingCommand = { [weak fasting] command in fasting?.apply(command) == true }
        fasting.onChange = { [weak watch = self.watch] in watch?.pushContext() }
        let liveHeartRate = self.heartRate
        self.watch.onHeartRate = { liveHeartRate.receiveWatchSample($0) }
        let relayWatch = self.watch
        self.heartRate.stopWatchRelay = { relayWatch.stopHeartRateRelay() }
        self.heartRate.watchRelayProblem = { relayWatch.heartRateRelayProblem }
        self.heartRate.requestWatchRelay = { relayWatch.requestHeartRateRelay(activityType: $0, locationType: $1) }
        self.watch.onHeartRateRelayStarted = { liveHeartRate.watchDidStart() }
        self.watch.onReachable = { [weak watch = self.watch] in
            liveHeartRate.watchBecameReachable()
            watch?.pushContext()
        }
        self.heartRate.sendToWatch = { relayWatch.sendLive($0) }
        let cloud = self.cloud, watch = self.watch
        self.training.onRemoteChange = { [weak self] in
            watch.pushContext()
            self?.refreshWidgets()
            Task { await self?.refreshTrainingReminder() }
        }
        self.training.onChange = { [weak self] in
            cloud.scheduleSync()
            self?.training.onRemoteChange?()
        }
        reloadCoachTimeBudget()
        refreshWorkoutRecovery()
        milestoneUpdates = self.health.$externalWorkouts
            .sink { [weak training = self.training] workouts in
                training?.refreshMilestoneAwards(external: workouts)
            }
        coachingUpdates = heat.$advice.combineLatest(insights.$recovery, self.health.$externalWorkouts)
            .dropFirst()
            .sink { [weak self] _ in
                // These publishers fire before assignment. Read a coherent snapshot after the update.
                Task { @MainActor in
                    self?.objectWillChange.send()
                    self?.refreshWidgets()
                }
            }
    }

    /// Writes what the Home Screen and Lock Screen widgets show, and asks them to reload.
    func refreshWidgets() {
        guard let snapshot = coachWidgetSnapshot() else { return }
        snapshot.save()
        WidgetCenter.shared.reloadTimelines(ofKind: PhoneWidgetSnapshot.widgetKind)
    }

    static let defaultDailyGoalMinutes = 30
    static let goalOptions = [15, 20, 30, 45, 60]

    func start(_ session: ProgramSession, skipPreview: Bool = false) {
        guard canStartWorkout, canStartPlanSession(session) else { return }
        if session.kind == .benchmark {
            benchmark = BenchmarkRequest(programSessionID: session.id)
        } else {
            startProgramWorkout(session, indoors: false, skipPreview: skipPreview)
        }
    }

    /// The session with indoor stand-ins for its walks and runs (hot days). It still counts as the plan's session.
    func startIndoors(_ session: ProgramSession) {
        guard canStartWorkout, canStartPlanSession(session), session.kind != .benchmark else { return }
        startProgramWorkout(session, indoors: true)
    }

    private func startProgramWorkout(_ session: ProgramSession, indoors: Bool, minutes: Int? = nil, skipPreview: Bool = false) {
        let prescription = training.log.prescription(for: session)
        let request = ActiveWorkoutRequest(plan: displayProgramPlan(prescription.plan, session: session), programSessionID: session.id, kind: session.kind,
                                           skipPreview: skipPreview,
                                           zoneRange: prescription.plan.targetZone.flatMap {
                                               HeartRateRange(zone: $0, maxHeartRate: workoutMaxHeartRate)
                                           }, programTargets: prescription.targets,
                                           equipmentLocationID: session.equipmentLocationID)
        presentEquipmentWorkout(request, indoors: indoors, minutes: minutes)
    }

    func startShortenedSession(_ session: ProgramSession, indoors: Bool, minutes: Int) {
        guard canStartWorkout, canStartPlanSession(session), session.kind != .benchmark else { return }
        startProgramWorkout(session, indoors: indoors, minutes: minutes)
    }

    func canStartPlanSession(_ session: ProgramSession) -> Bool {
        if training.data.usesSavedPlans {
            guard let entry = training.data.activeSchedule?.entries.first(where: { $0.id == session.id }),
                  let plan = training.data.customTrainingPlans.first(where: { $0.id == entry.planID }),
                  training.data.isPlanRunning(plan),
                  let start = training.data.savedPlanRuns?[plan.id]?.startedOn,
                  (entry.rotationDay ?? entry.day) >= start else { return false }
            return training.data.program?.weeks.contains { $0.sessions.contains(session) } == true
        }
        guard training.profile.planDuration != nil else { return true }
        return !training.data.planHasEnded(on: Date()) &&
            training.data.activeSchedule?.entries.contains { $0.id == session.id } == true &&
            training.data.program?.weeks.contains { $0.sessions.contains(session) } == true
    }

    func finishRemainingExercises(in session: ProgramSession) {
        guard activeWorkout?.programSessionID == session.id, !training.loadFailed,
              training.log.programStatus(for: session.id) == .partial else { return }
        startProgramWorkout(session, indoors: false)
    }

    func remainingSession(after request: ActiveWorkoutRequest) -> ProgramSession? {
        guard let id = request.programSessionID, training.log.programStatus(for: id) == .partial else { return nil }
        return training.data.program?.weeks.flatMap(\.sessions).first { $0.id == id && $0.kind != .benchmark }
    }

    /// A class-style HIIT session. It saves to Health as HIIT.
    func startClass(_ plan: WorkoutPlan, skipPreview: Bool = false, focus: HIITClass.Focus? = nil) {
        guard canStartWorkout else { return }
        presentEquipmentWorkout(ActiveWorkoutRequest(plan: plan, kind: .hiit, skipPreview: skipPreview,
                                                     workoutSource: focus.map(WorkoutCatalogID.hiit)))
    }

    /// A Zone 2 workout. Outdoor walks and rides record their route and get water reminders on hot days.
    func startZoneTwo(_ plan: WorkoutPlan, source: WorkoutCatalogID? = nil) {
        guard canStartWorkout else { return }
        presentEquipmentWorkout(ActiveWorkoutRequest(plan: plan, kind: .zoneTwo,
                                                     zoneRange: HeartRateRange(zone: ZoneTwo.zone, maxHeartRate: workoutMaxHeartRate),
                                                     workoutSource: source))
    }

    /// The plan made low impact (when that's on), then with exercises swapped (or left out) to go easy on
    /// the person's sore spots, and what changed.
    func easedForSoreSpots(_ plan: WorkoutPlan) -> WorkoutPreparation {
        WorkoutPreparation(plan, profile: training.profile)
    }

    /// Water reminders for an outdoor walk or run when the heat check says it's warm.
    func waterReminderMinutes(for plan: WorkoutPlan) -> Int? {
        guard OutdoorCardio.isOutdoor(plan) else { return nil }
        return heat.currentAdvice?.waterReminderMinutes
    }

    /// Opens the coached preview, or Today if the requested session is no longer recommended.
    func startTodaysWorkout(matching sessionID: UUID? = nil) {
        selectedTab = .today
        guard canStartWorkout, training.data.hasCompletedOnboarding else { return }
        if training.data.usesSavedPlans, training.data.scheduledSessions(on: Date()).count > 1 { return }
        let action = dailyRecommendation().primary
        switch action {
        case .session(let session), .indoors(let session), .shortened(let session, _, _):
            guard sessionID == nil || sessionID == session.scheduled.id else { return }
            takeCoachAction(action)
        case .routine where sessionID == nil:
            takeCoachAction(action)
        default: break
        }
    }

    func updateCoachTimeBudget(_ minutes: Int?, now: Date = Date()) {
        let budget = minutes.map { CoachTimeBudget(date: now, minutes: $0) }
        coachTimeBudget = budget
        let key = Keys.coachTimeBudget(for: household.active)
        if let budget, let data = try? JSONEncoder().encode(budget) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
        refreshWidgets()
    }

    func deferCoachSession(_ id: UUID, now: Date = Date()) {
        let deferral = CoachSessionDeferral(date: now, sessionID: id)
        coachDeferral = deferral
        if let data = try? JSONEncoder().encode(deferral) {
            defaults.set(data, forKey: Keys.coachDeferral(for: household.active))
        }
        refreshWidgets()
    }

    private func reloadCoachTimeBudget() {
        coachTimeBudget = defaults.data(forKey: Keys.coachTimeBudget(for: household.active))
            .flatMap { try? JSONDecoder().decode(CoachTimeBudget.self, from: $0) }
        coachDeferral = defaults.data(forKey: Keys.coachDeferral(for: household.active))
            .flatMap { try? JSONDecoder().decode(CoachSessionDeferral.self, from: $0) }
    }

    func start(oneOff item: CustomItem, at locationID: String) {
        guard canStartWorkout, let location = training.profile.equipmentLocation(locationID),
              let exercise = ExerciseLibrary.bundled.exercise(id: item.exerciseID),
              exercise.isAvailable(with: location.equipment) else { return }
        let plan = CustomWorkout(name: exercise.name, items: [item]).plan
        presentEquipmentWorkout(ActiveWorkoutRequest(plan: plan, kind: exercise.kind == .cardio ? .cardio : nil,
                                                     prefersSavedInputs: true, equipmentLocationID: locationID))
    }

    func start(quick plan: WorkoutPlan, skipPreview: Bool = false, source: WorkoutCatalogID? = nil) {
        guard canStartWorkout else { return }
        let saved = source?.customID.flatMap { id in training.data.customWorkouts.first { $0.id == id } }
        presentEquipmentWorkout(ActiveWorkoutRequest(plan: plan, kind: saved?.kind, skipPreview: skipPreview,
                                                     workoutSource: source, equipmentLocationID: saved?.equipmentLocationID))
    }

    func startDiscoveredWorkout(_ entry: WorkoutCatalogEntry) {
        guard canStartWorkout else { return }
        if let session = entry.session { start(session) }
        else if case .hiit(let focus) = entry.id { startClass(entry.plan, focus: focus) }
        else if case .zoneTwo = entry.id { startZoneTwo(entry.plan, source: entry.id) }
        else { start(quick: entry.plan, source: entry.id) }
    }

    func repeatWorkout(_ recent: RecentWorkout) {
        guard canStartWorkout else { return }
        let kind = recent.workout.kind
        let plan = recent.replay.plan(in: training.profile.units)
        let request = ActiveWorkoutRequest(plan: plan, kind: kind,
                                           zoneRange: kind == .zoneTwo
                                               ? HeartRateRange(zone: ZoneTwo.zone, maxHeartRate: workoutMaxHeartRate) : nil,
                                           workoutSource: recent.replay.source, prefersSavedInputs: true)
        if kind == .benchmark {
            let prepared = benchmarkPreparation(for: plan)
            guard WorkoutRequirements(plan: prepared.plan, profile: training.profile).fitsEquipment else { return }
            var benchmarkRequest = request
            benchmarkRequest.plan = prepared.plan
            benchmarkRequest.lowImpactChanges = prepared.lowImpactChanges
            benchmarkRequest.spinalLoadChanges = prepared.spinalLoadChanges
            benchmarkRequest.soreSpotChanges = prepared.soreSpotChanges
            activeWorkout = benchmarkRequest
        }
        else { presentEquipmentWorkout(request) }
    }

    func start(_ challenge: Challenge, day: ChallengeDay) {
        guard canStartWorkout else { return }
        presentEquipmentWorkout(ActiveWorkoutRequest(plan: challenge.plan(for: day),
            challengeDay: ChallengeDayRef(challengeID: challenge.id, day: day.number)))
    }

    func movementFlags(for challenge: Challenge, day: ChallengeDay) -> MovementFlags {
        training.profile.movementFlags(for: challenge.plan(for: day))
    }

    /// Focus session for the weakest area right now.
    func focusSuggestion(now: Date = Date()) -> (area: FitnessArea, plan: WorkoutPlan)? {
        guard let benchmark = training.data.programBenchmark else { return nil }
        let ranked = WeakAreaAnalyzer().rank(benchmark: benchmark,
                                             workouts: training.data.workouts, now: now)
        guard let weakest = ranked.first else { return nil }
        return (weakest.area, FocusSessions.plan(for: weakest.area, level: weakest.level ?? 3,
                                                 equipment: training.profile.equipment))
    }

    func startBenchmark() {
        guard !training.data.usesSavedPlans else { return }
        guard canStartWorkout else { return }
        benchmark = BenchmarkRequest()
    }

    // MARK: Motivation

    /// XP, level, badges and streak shields, from every workout (Apple Health ones included).
    func motivation(now: Date = Date()) -> MotivationStatus {
        MotivationStatus.compute(log: training.log(including: health.externalWorkouts),
                                 goalMinutes: dailyGoalMinutes, now: now,
                                 xpDecayStartedAt: training.data.xpDecayStartedAt)
    }

    /// The five-minute workout for low-energy days.
    func startJustFive() {
        start(quick: QuickWorkouts.justFive, source: .builtIn(.justFive))
    }

    /// Reschedules the daily reminder with an up-to-date message.
    func refreshReminder() async {
        await refreshTrainingReminder()
        await ReminderScheduler.applyDeskBreaks(DeskBreakSettings())
    }

    private func refreshTrainingReminder(now: Date = Date()) async {
        let data = training.data
        let settings = training.profile.reminder
        if data.activeSchedule != nil {
            let slots = ReminderText.slots(data: data, now: now, hour: settings.hour, minute: settings.minute,
                                          goalMinutes: dailyGoalMinutes)
            await ReminderScheduler.apply(settings, slots: slots)
        } else {
            let next = data.scheduledSession(on: now)
            let body = ReminderText.body(nextSession: next?.session, week: next?.week,
                                         streak: training.log(including: health.externalWorkouts).streak(now: now),
                                         goalMinutes: dailyGoalMinutes, lowImpact: data.profile.lowImpact)
            await ReminderScheduler.apply(settings, body: body)
        }
    }

    // MARK: Household

    /// Switches who is training: their plan, history, goal and reminder.
    func switchPerson(to member: HouseholdMember) {
        guard member.id != household.active.id, activeWorkout == nil, benchmark == nil,
              let member = household.household.member(id: member.id), household.activate(member) else { return }
        heartRate.stop()
        training.load(file: household.trainingFile(for: member), isPrimaryUser: member.isPrimary)
        reloadCoachTimeBudget()
        refreshWorkoutRecovery()
        let stored = defaults.integer(forKey: Keys.dailyGoalMinutes(for: member))
        dailyGoalMinutes = stored > 0 ? stored : AppModel.defaultDailyGoalMinutes
        selectedTab = .today
        Task { await refreshReminder() }
    }

    /// Removes someone and their data. If it was the active person, the device owner takes over.
    func removePerson(_ member: HouseholdMember) {
        guard !member.isPrimary else { return }
        if household.active.id == member.id { switchPerson(to: household.household.primary) }
        guard household.active.id != member.id, household.remove(member) else { return }
        defaults.removeObject(forKey: Keys.dailyGoalMinutes(for: member))
        defaults.removeObject(forKey: Keys.coachTimeBudget(for: member))
        defaults.removeObject(forKey: Keys.coachDeferral(for: member))
    }

    private enum Keys {
        static func coachDeferral(for member: HouseholdMember) -> String {
            member.isPrimary ? "coachDeferral" : "coachDeferral.\(member.id.uuidString)"
        }

        static func coachTimeBudget(for member: HouseholdMember) -> String {
            member.isPrimary ? "coachTimeBudget" : "coachTimeBudget.\(member.id.uuidString)"
        }

        /// The owner keeps the original key, so their goal carries over.
        static func dailyGoalMinutes(for member: HouseholdMember) -> String {
            member.isPrimary ? "dailyGoalMinutes" : "dailyGoalMinutes.\(member.id.uuidString)"
        }
    }
}
