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
    var skipPreview = false
    /// Minutes between water reminders (outdoor walks and runs on hot days).
    var waterEveryMinutes: Int?
    /// Records the GPS route (outdoor walks and runs, when route recording is on).
    var recordsRoute = false
    /// Exercises swapped or left out to go easy on sore spots (shown before starting).
    var soreSpotChanges: [SoreSpotSwap.Change] = []
    /// High-impact exercises swapped for low-impact ones (Low impact only is on; shown before starting).
    var lowImpactChanges: [LowImpact.Change] = []
    /// Heart rates to stay between during the main part (Zone 2), with nudges when you drift out.
    var zoneRange: HeartRateRange?
    var programTargets: ProgramWorkoutTargets?
    var workoutSource: WorkoutCatalogID?
    var prefersSavedInputs: Bool?
    var durationSource: WorkoutDurationSource?
    var durationSelection: WorkoutDurationSelection?
}

/// Starts the benchmark flow, optionally as the program's re-test session.
struct BenchmarkRequest: Identifiable, Hashable {
    let id = UUID()
    var programSessionID: UUID?
}

/// Central app composition root. Feature stores live here so tabs share one source of truth.
@MainActor
final class AppModel: ObservableObject {
    let training: TrainingStore
    let health: HealthService
    let cloud: CloudSyncService
    let watch: WatchConnector
    let household: HouseholdStore
    let heartRate: LiveHeartRate
    let insights: InsightsLoader
    let location: LocationService
    let heat: HeatService
    let routes: RouteRecorder

    @Published var selectedTab: AppTab = .today
    @Published var activeWorkout: ActiveWorkoutRequest? {
        didSet {
            guard oldValue?.id != activeWorkout?.id else { return }
            if oldValue != nil {
                heartRate.stop()
                resumedWorkout = nil
                routes.reset()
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
        self.household = household ?? HouseholdStore()
        self.training = training ?? TrainingStore.shared
        self.health = health ?? HealthService(defaults: defaults)
        self.cloud = CloudSyncService(store: self.training)
        self.watch = WatchConnector(store: self.training)
        self.heartRate = LiveHeartRate(defaults: defaults)
        self.insights = InsightsLoader(health: self.health)
        self.location = LocationService()
        self.heat = HeatService(location: self.location, defaults: defaults)
        self.routes = RouteRecorder(location: self.location)
        let stored = defaults.integer(forKey: Keys.dailyGoalMinutes(for: self.household.active))
        self.dailyGoalMinutes = stored > 0 ? stored : AppModel.defaultDailyGoalMinutes
        let health = self.health
        self.watch.ownerGoalMinutes = { [defaults] in
            let stored = defaults.integer(forKey: "dailyGoalMinutes")
            return stored > 0 ? stored : AppModel.defaultDailyGoalMinutes
        }
        self.watch.ownerExternalWorkouts = { health.externalWorkouts }
        let liveHeartRate = self.heartRate
        self.watch.onHeartRate = { liveHeartRate.receive($0) }
        let relayWatch = self.watch
        self.heartRate.stopWatchRelay = { relayWatch.stopHeartRateRelay() }
        self.heartRate.watchRelayProblem = { relayWatch.heartRateRelayProblem }
        self.heartRate.requestWatchRelay = { relayWatch.requestHeartRateRelay(activityType: $0, locationType: $1) }
        self.watch.onHeartRateRelayStarted = { liveHeartRate.watchDidStart() }
        self.watch.onReachable = { liveHeartRate.watchBecameReachable() }
        self.watch.onRepCount = { liveHeartRate.receiveRepCount($0, times: $1, speeds: $2) }
        self.watch.onRepStatus = { liveHeartRate.receiveRepStatus($0) }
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
        guard canStartWorkout else { return }
        if session.kind == .benchmark {
            benchmark = BenchmarkRequest(programSessionID: session.id)
        } else {
            startProgramWorkout(session, indoors: false, skipPreview: skipPreview)
        }
    }

    /// The session with indoor stand-ins for its walks and runs (hot days). It still counts as the plan's session.
    func startIndoors(_ session: ProgramSession) {
        guard canStartWorkout else { return }
        startProgramWorkout(session, indoors: true, skipPreview: false)
    }

    private func startProgramWorkout(_ session: ProgramSession, indoors: Bool, skipPreview: Bool, minutes: Int? = nil) {
        var prescription = training.log.prescription(for: session)
        if indoors {
            prescription.plan = OutdoorCardio.indoorPlan(prescription.plan, equipment: training.profile.equipment)
        }
        let eased = easedForSoreSpots(prescription.plan)
        prescription.targets.omitBlocks(eased.removedBlocks)
        prescription.targets.adapted = indoors || !eased.isUnchanged
        var request = ActiveWorkoutRequest(plan: eased.plan, programSessionID: session.id, kind: session.kind,
                                             skipPreview: skipPreview && eased.isUnchanged,
                                             waterEveryMinutes: indoors ? nil : waterReminderMinutes(for: eased.plan),
                                             recordsRoute: !indoors && recordsRoute(for: eased.plan),
                                             soreSpotChanges: eased.changes, lowImpactChanges: eased.lowImpactChanges,
                                             zoneRange: eased.plan.targetZone.flatMap {
                                                 HeartRateRange(zone: $0, maxHeartRate: workoutMaxHeartRate)
                                             },
                                             programTargets: prescription.targets)
        if let minutes {
            guard request.applyDuration(minutes) else { return }
            request.skipPreview = false
        }
        activeWorkout = request
    }

    func startShortenedSession(_ session: ProgramSession, indoors: Bool, minutes: Int) {
        guard canStartWorkout, session.kind != .benchmark else { return }
        startProgramWorkout(session, indoors: indoors, skipPreview: false, minutes: minutes)
    }

    func finishRemainingExercises(in session: ProgramSession) {
        guard activeWorkout?.programSessionID == session.id, !training.loadFailed,
              training.log.programStatus(for: session.id) == .partial else { return }
        startProgramWorkout(session, indoors: false, skipPreview: false)
    }

    func remainingSession(after request: ActiveWorkoutRequest) -> ProgramSession? {
        guard let id = request.programSessionID, training.log.programStatus(for: id) == .partial else { return nil }
        return training.data.program?.weeks.flatMap(\.sessions).first { $0.id == id && $0.kind != .benchmark }
    }

    /// A class-style HIIT session. It saves to Health as HIIT.
    func startClass(_ plan: WorkoutPlan, skipPreview: Bool = false, focus: HIITClass.Focus? = nil) {
        guard canStartWorkout else { return }
        let eased = easedForSoreSpots(plan)
        activeWorkout = ActiveWorkoutRequest(plan: eased.plan, kind: .hiit,
                                             skipPreview: skipPreview && eased.isUnchanged,
                                             soreSpotChanges: eased.changes, lowImpactChanges: eased.lowImpactChanges,
                                             workoutSource: focus.map(WorkoutCatalogID.hiit))
    }

    /// A Zone 2 workout. Outdoor walks and rides record their route and get water reminders on hot days.
    func startZoneTwo(_ plan: WorkoutPlan, source: WorkoutCatalogID? = nil) {
        guard canStartWorkout else { return }
        let eased = easedForSoreSpots(plan)
        activeWorkout = ActiveWorkoutRequest(plan: eased.plan, kind: .zoneTwo,
                                             waterEveryMinutes: waterReminderMinutes(for: eased.plan),
                                             recordsRoute: recordsRoute(for: eased.plan),
                                             soreSpotChanges: eased.changes,
                                             lowImpactChanges: eased.lowImpactChanges,
                                             zoneRange: HeartRateRange(zone: ZoneTwo.zone, maxHeartRate: workoutMaxHeartRate),
                                             workoutSource: source)
    }

    /// The plan made low impact (when that's on), then with exercises swapped (or left out) to go easy on
    /// the person's sore spots, and what changed.
    func easedForSoreSpots(_ plan: WorkoutPlan) -> WorkoutPreparation {
        WorkoutPreparation(plan, profile: training.profile)
    }

    /// Outdoor walks and runs record their route unless route recording is off in Settings.
    func recordsRoute(for plan: WorkoutPlan) -> Bool {
        OutdoorCardio.isOutdoor(plan) && RouteRecorder.isEnabled(defaults)
    }

    /// Water reminders for an outdoor walk or run when the heat check says it's warm.
    func waterReminderMinutes(for plan: WorkoutPlan) -> Int? {
        guard OutdoorCardio.isOutdoor(plan) else { return nil }
        return heat.currentAdvice?.waterReminderMinutes
    }

    /// Siri opens Today for setup and recovery. Training recommendations open a preview.
    func startTodaysWorkout() {
        selectedTab = .today
        guard canStartWorkout, training.data.hasCompletedOnboarding else { return }
        switch dailyRecommendation().primary {
        case .session(let session): start(session.scheduled)
        case .indoors(let session): startIndoors(session.scheduled)
        case .routine(let routine): start(quick: routine.plan, source: routine.source)
        case .shortened(let session, let indoors, let minutes):
            startShortenedSession(session.scheduled, indoors: indoors, minutes: minutes)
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

    func start(quick plan: WorkoutPlan, skipPreview: Bool = false, source: WorkoutCatalogID? = nil) {
        guard canStartWorkout else { return }
        let eased = easedForSoreSpots(plan)
        activeWorkout = ActiveWorkoutRequest(plan: eased.plan, skipPreview: skipPreview && eased.isUnchanged,
                                             waterEveryMinutes: waterReminderMinutes(for: eased.plan),
                                             recordsRoute: recordsRoute(for: eased.plan),
                                             soreSpotChanges: eased.changes, lowImpactChanges: eased.lowImpactChanges,
                                             workoutSource: source)
    }

    func startDiscoveredWorkout(_ entry: WorkoutCatalogEntry) {
        guard canStartWorkout else { return }
        let prepared = entry.session?.kind == .benchmark ? entry.plan : easedForSoreSpots(entry.plan).plan
        guard WorkoutRequirements(plan: prepared, profile: training.profile).fitsEquipment else { return }
        if let session = entry.session { start(session) }
        else if case .hiit(let focus) = entry.id { startClass(entry.plan, focus: focus) }
        else if case .zoneTwo = entry.id { startZoneTwo(entry.plan, source: entry.id) }
        else { start(quick: entry.plan, source: entry.id) }
    }

    func repeatWorkout(_ recent: RecentWorkout) {
        guard canStartWorkout else { return }
        let eased = easedForSoreSpots(recent.replay.plan(in: training.profile.units))
        let requirements = WorkoutRequirements(plan: eased.plan, profile: training.profile)
        guard requirements.fitsEquipment else { return }
        let kind = recent.workout.kind
        activeWorkout = ActiveWorkoutRequest(plan: eased.plan, kind: kind,
                                             waterEveryMinutes: waterReminderMinutes(for: eased.plan),
                                             recordsRoute: recordsRoute(for: eased.plan),
                                             soreSpotChanges: eased.changes, lowImpactChanges: eased.lowImpactChanges,
                                             zoneRange: kind == .zoneTwo
                                                ? HeartRateRange(zone: ZoneTwo.zone, maxHeartRate: workoutMaxHeartRate) : nil,
                                             workoutSource: recent.replay.source, prefersSavedInputs: true)
    }

    func start(_ challenge: Challenge, day: ChallengeDay) {
        guard canStartWorkout else { return }
        activeWorkout = ActiveWorkoutRequest(plan: challenge.plan(for: day),
                                             challengeDay: ChallengeDayRef(challengeID: challenge.id, day: day.number))
    }

    /// Focus session for the weakest area right now.
    func focusSuggestion(now: Date = Date()) -> (area: FitnessArea, plan: WorkoutPlan)? {
        guard training.hasBenchmark else { return nil }
        let ranked = WeakAreaAnalyzer().rank(benchmark: training.data.latestBenchmark,
                                             workouts: training.data.workouts, now: now)
        guard let weakest = ranked.first else { return nil }
        return (weakest.area, FocusSessions.plan(for: weakest.area, level: weakest.level ?? 3,
                                                 equipment: training.profile.equipment))
    }

    func startBenchmark() {
        guard canStartWorkout else { return }
        benchmark = BenchmarkRequest()
    }

    // MARK: Motivation

    /// XP, level, badges, trek and streak shields, from every workout (Apple Health ones included).
    func motivation(now: Date = Date()) -> MotivationStatus {
        MotivationStatus.compute(log: training.log(including: health.externalWorkouts),
                                 goalMinutes: dailyGoalMinutes, now: now)
    }

    /// The five-minute workout for low-energy days.
    func startJustFive() {
        start(quick: QuickWorkouts.justFive, source: .builtIn(.justFive))
    }

    /// Reschedules the daily reminder with an up-to-date message.
    func refreshReminder() async {
        await refreshTrainingReminder()
        await ReminderScheduler.applyDeskBreaks(training.profile.deskBreaks)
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
                                         goalMinutes: dailyGoalMinutes)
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
