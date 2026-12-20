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
struct ActiveWorkoutRequest: Identifiable, Hashable {
    let id = UUID()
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
            // Live heart rate runs while a workout screen is open.
            if oldValue == nil, let request = activeWorkout {
                if training.allowsOwnerServices { heartRate.start(kind: request.kind) }
            } else if activeWorkout == nil, oldValue != nil {
                heartRate.stop()
                pendingWorkout = nil
                routes.reset()
            }
        }
    }
    @Published var benchmark: BenchmarkRequest?
    @Published var dailyGoalMinutes: Int {
        didSet { defaults.set(dailyGoalMinutes, forKey: Keys.dailyGoalMinutes(for: household.active)) }
    }

    private let defaults: UserDefaults
    var hasUnsavedWorkout: Bool { pendingWorkout != nil }
    private var pendingWorkout: (workout: CompletedWorkout, samples: [HeartRateSample])?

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
        }
        self.training.onChange = { [weak self] in
            cloud.scheduleSync()
            self?.training.onRemoteChange?()
        }
    }

    /// Writes what the Home Screen and Lock Screen widgets show, and asks them to reload.
    func refreshWidgets() {
        guard training.allowsOwnerServices else { return }
        let now = Date()
        let log = training.log(including: health.externalWorkouts)
        let next = training.data.program.flatMap { training.log.nextSession(in: $0) }
        let readiness = insights.readinessToday
        let snapshot = PhoneWidgetSnapshot(
            updatedAt: now, streak: log.streak(now: now), minutesToday: log.minutes(on: now), goalMinutes: dailyGoalMinutes,
            nextWorkout: next.map { "\($0.session.plan.title) · week \($0.week)" },
            nextWorkoutDetail: next.map { "\(Plural.count($0.session.plan.blocks.count, "exercise")) · \(Plural.count($0.session.plan.totalSets, "set"))" },
            readinessScore: readiness?.score, readinessTitle: readiness?.level.title)
        snapshot.save()
        WidgetCenter.shared.reloadTimelines(ofKind: PhoneWidgetSnapshot.widgetKind)
    }

    static let defaultDailyGoalMinutes = 30
    static let goalOptions = [15, 20, 30, 45, 60]

    func start(_ session: ProgramSession, skipPreview: Bool = false) {
        if session.kind == .benchmark {
            benchmark = BenchmarkRequest(programSessionID: session.id)
        } else {
            let eased = easedForSoreSpots(session.plan)
            activeWorkout = ActiveWorkoutRequest(plan: eased.plan, programSessionID: session.id, kind: session.kind,
                                                 // Swaps are shown on the preview before starting.
                                                 skipPreview: skipPreview && eased.isUnchanged,
                                                 waterEveryMinutes: waterReminderMinutes(for: eased.plan),
                                                 recordsRoute: recordsRoute(for: eased.plan),
                                                 soreSpotChanges: eased.changes, lowImpactChanges: eased.lowImpactChanges)
        }
    }

    /// The session with indoor stand-ins for its walks and runs (hot days). It still counts as the plan's session.
    func startIndoors(_ session: ProgramSession) {
        let eased = easedForSoreSpots(OutdoorCardio.indoorPlan(session.plan, equipment: training.profile.equipment))
        activeWorkout = ActiveWorkoutRequest(plan: eased.plan, programSessionID: session.id, kind: session.kind,
                                             soreSpotChanges: eased.changes, lowImpactChanges: eased.lowImpactChanges)
    }

    /// A class-style HIIT session. It saves to Health as HIIT.
    func startClass(_ plan: WorkoutPlan, skipPreview: Bool = false) {
        let eased = easedForSoreSpots(plan)
        activeWorkout = ActiveWorkoutRequest(plan: eased.plan, kind: .hiit,
                                             skipPreview: skipPreview && eased.isUnchanged,
                                             soreSpotChanges: eased.changes, lowImpactChanges: eased.lowImpactChanges)
    }

    /// A Zone 2 workout. Outdoor walks and rides record their route and get water reminders on hot days.
    func startZoneTwo(_ plan: WorkoutPlan) {
        let eased = easedForSoreSpots(plan)
        activeWorkout = ActiveWorkoutRequest(plan: eased.plan, kind: .zoneTwo,
                                             waterEveryMinutes: waterReminderMinutes(for: eased.plan),
                                             recordsRoute: recordsRoute(for: eased.plan),
                                             soreSpotChanges: eased.changes,
                                             lowImpactChanges: eased.lowImpactChanges,
                                             zoneRange: HeartRateRange(zone: ZoneTwo.zone, maxHeartRate: workoutMaxHeartRate))
    }

    /// The plan made low impact (when that's on), then with exercises swapped (or left out) to go easy on
    /// the person's sore spots, and what changed.
    func easedForSoreSpots(_ plan: WorkoutPlan) -> EasedPlan {
        let profile = training.profile
        let low: (plan: WorkoutPlan, changes: [LowImpact.Change]) = profile.lowImpact ? LowImpact.adjust(plan) : (plan, [])
        let sore = SoreSpotSwap.adjust(low.plan, avoiding: profile.soreSpots, equipment: profile.equipment)
        return EasedPlan(plan: sore.plan, changes: sore.changes, lowImpactChanges: low.changes)
    }

    struct EasedPlan {
        var plan: WorkoutPlan
        var changes: [SoreSpotSwap.Change]
        var lowImpactChanges: [LowImpact.Change]
        var isUnchanged: Bool { changes.isEmpty && lowImpactChanges.isEmpty }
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

    /// Siri's "Start today's workout": the next session of the plan, or Today if there's no plan yet.
    func startTodaysWorkout() {
        selectedTab = .today
        guard !training.loadFailed, activeWorkout == nil, benchmark == nil else { return }
        guard training.data.hasCompletedOnboarding,
              let program = training.data.program,
              let next = training.log.nextSession(in: program) else { return }
        start(next.session)
    }

    func start(quick plan: WorkoutPlan, skipPreview: Bool = false) {
        let eased = easedForSoreSpots(plan)
        activeWorkout = ActiveWorkoutRequest(plan: eased.plan, skipPreview: skipPreview && eased.isUnchanged,
                                             waterEveryMinutes: waterReminderMinutes(for: eased.plan),
                                             recordsRoute: recordsRoute(for: eased.plan),
                                             soreSpotChanges: eased.changes, lowImpactChanges: eased.lowImpactChanges)
    }

    func start(_ challenge: Challenge, day: ChallengeDay) {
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
        benchmark = BenchmarkRequest()
    }

    /// Saves a finished (or ended-early) workout if anything was done, and sends it to Health.
    @discardableResult
    func finish(_ engine: WorkoutEngine, programSessionID: UUID?, kind: SessionKind?,
                challengeDay: ChallengeDayRef? = nil) -> Bool {
        if pendingWorkout == nil {
            guard var workout = completedWorkout(engine, programSessionID: programSessionID, kind: kind,
                                                 challengeDay: challengeDay) else { return true }
            let samples = training.allowsOwnerServices ? heartRate.stop() : []
            workout.heartRate = HeartRateStats(samples: samples)
            workout.heartRateSummary = HeartRateSummary(samples: samples, maxHeartRate: workoutMaxHeartRate,
                                                        setEnds: engine.log.filter { !$0.skipped }.map(\.endedAt))
            routes.finish()
            workout.route = routes.recordedRoute
            pendingWorkout = (workout, samples)
        }
        guard let (workout, heartSamples) = pendingWorkout, training.record(workout) else { return false }
        pendingWorkout = nil
        let summary = workout.summary
        DiagnosticLog.shared.record("finished \(workout.title): \(summary.completedSets) sets, \(summary.activeSeconds / 60) min, HR \(workout.heartRate == nil ? "none" : "recorded")")
        if training.allowsOwnerServices { Task { await health.save(workout, heartRate: heartSamples, route: workout.route) } }
        return true
    }

    /// The workout `finish` would save, without heart rate or route. Nil when no set was done.
    private func completedWorkout(_ engine: WorkoutEngine, programSessionID: UUID?, kind: SessionKind?,
                                  challengeDay: ChallengeDayRef?) -> CompletedWorkout? {
        guard let summary = engine.summary, summary.completedSets > 0 else { return nil }
        // A challenge day only counts when every set was done.
        let challenge = summary.skippedSets == 0 && !summary.endedEarly ? challengeDay : nil
        return CompletedWorkout(programSessionID: programSessionID, kind: kind,
                                title: engine.plan.title, summary: summary, log: engine.log,
                                challengeDay: challenge)
    }

    // MARK: Motivation

    /// XP, level, badges, trek and streak shields, from every workout (Apple Health ones included).
    func motivation(now: Date = Date()) -> MotivationStatus {
        MotivationStatus.compute(log: training.log(including: health.externalWorkouts),
                                 goalMinutes: dailyGoalMinutes, now: now)
    }

    /// What a just-finished workout earns: XP, level, badges, trek stops and records. Shown on the finish screen.
    func celebration(for engine: WorkoutEngine, programSessionID: UUID?, kind: SessionKind?,
                     challengeDay: ChallengeDayRef?) -> Celebration? {
        guard let workout = completedWorkout(engine, programSessionID: programSessionID, kind: kind,
                                             challengeDay: challengeDay) else { return nil }
        let now = max(Date(), workout.summary.endedAt)
        let log = training.log(including: health.externalWorkouts)
        let before = MotivationStatus.compute(log: log, goalMinutes: dailyGoalMinutes, now: now)
        let after = MotivationStatus.compute(log: TrainingLog(workouts: log.workouts + [workout], external: log.external),
                                             goalMinutes: dailyGoalMinutes, now: now)
        return Celebration(before: before, after: after, workoutID: workout.id)
    }

    /// The five-minute workout for low-energy days.
    func startJustFive() {
        start(quick: QuickWorkouts.justFive)
    }

    /// Reschedules the daily reminder with an up-to-date message.
    func refreshReminder() async {
        let settings = training.profile.reminder
        let next = training.data.program.flatMap { training.log.nextSession(in: $0) }
        let body = ReminderText.body(nextSession: next?.session, week: next?.week,
                                     streak: training.log(including: health.externalWorkouts).streak(now: Date()),
                                     goalMinutes: dailyGoalMinutes)
        await ReminderScheduler.apply(settings, body: body)
        await ReminderScheduler.applyDeskBreaks(training.profile.deskBreaks)
    }

    // MARK: Household

    /// Switches who is training: their plan, history, goal and reminder.
    func switchPerson(to member: HouseholdMember) {
        guard member.id != household.active.id, activeWorkout == nil, benchmark == nil,
              let member = household.household.member(id: member.id), household.activate(member) else { return }
        heartRate.stop()
        training.load(file: household.trainingFile(for: member), isPrimaryUser: member.isPrimary)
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
    }

    private enum Keys {
        /// The owner keeps the original key, so their goal carries over.
        static func dailyGoalMinutes(for member: HouseholdMember) -> String {
            member.isPrimary ? "dailyGoalMinutes" : "dailyGoalMinutes.\(member.id.uuidString)"
        }
    }
}
