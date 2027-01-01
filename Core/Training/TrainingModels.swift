import Foundation

enum UnitSystem: String, Codable, CaseIterable, Hashable, Sendable {
    case imperial, metric

    var weightUnit: String { self == .imperial ? "lb" : "kg" }
    var distanceUnit: String { self == .imperial ? "mi" : "km" }
    /// Default weight step for progression and the weight stepper.
    var weightIncrement: Double { self == .imperial ? 5 : 2.5 }

    static let metersPerMile = 1609.344

    /// Distance as shown to the person (miles or km).
    func displayDistance(meters: Double) -> Double {
        self == .imperial ? meters / Self.metersPerMile : meters / 1000
    }

    func meters(fromDisplay value: Double) -> Double {
        self == .imperial ? value * Self.metersPerMile : value * 1000
    }
}

/// Opt-in daily nudge.
struct ReminderSettings: Codable, Hashable, Sendable {
    var isEnabled = false
    var hour = 7
    var minute = 0
}

/// Optional nudges to get up from the desk on workdays (Monday to Friday).
struct DeskBreakSettings: Codable, Hashable, Sendable {
    var isEnabled = false
    var intervalMinutes = 90
    var startHour = 9
    var endHour = 17

    static let intervalOptions = [60, 90, 120]
}

struct TrainingProfile: Codable, Hashable, Sendable {
    private(set) var equipmentLocations: [EquipmentLocation]
    private(set) var defaultEquipmentLocationID = EquipmentLocation.homeID

    var defaultEquipmentLocation: EquipmentLocation {
        equipmentLocation(defaultEquipmentLocationID) ?? equipmentLocations[0]
    }

    var equipment: Set<Equipment> {
        get { defaultEquipmentLocation.equipment }
        set { setEquipment(newValue, at: defaultEquipmentLocation.id) }
    }

    func equipmentLocation(_ id: String) -> EquipmentLocation? {
        equipmentLocations.first { $0.id == id }
    }

    func workoutEquipmentLocation(_ savedID: String?) -> EquipmentLocation? {
        guard let savedID else { return defaultEquipmentLocation }
        return equipmentLocation(savedID)
    }

    mutating func setDefaultEquipmentLocation(_ id: String) {
        if equipmentLocation(id) != nil { defaultEquipmentLocationID = id }
    }

    mutating func setEquipment(_ equipment: Set<Equipment>, at id: String) {
        guard let index = equipmentLocations.firstIndex(where: { $0.id == id }) else { return }
        equipmentLocations[index].equipment = equipment
    }

    /// Adds to a location's list and keeps everything already on it. Retired full gym access gives way to the real list.
    mutating func addEquipment(_ added: Set<Equipment>, at id: String) {
        guard let current = equipmentLocation(id) else { return }
        setEquipment(current.equipment.subtracting([.gym]).union(added), at: id)
    }

    @discardableResult
    mutating func addEquipmentLocation(named name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let id = UUID().uuidString
        equipmentLocations.append(EquipmentLocation(id: id, name: name, equipment: []))
        return id
    }

    mutating func renameEquipmentLocation(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = equipmentLocations.firstIndex(where: { $0.id == id && $0.isCustom }) else { return }
        equipmentLocations[index].name = name
    }

    mutating func removeEquipmentLocation(_ id: String) {
        guard equipmentLocation(id)?.isCustom == true else { return }
        equipmentLocations.removeAll { $0.id == id }
        if defaultEquipmentLocationID == id { defaultEquipmentLocationID = EquipmentLocation.homeID }
    }
    var goal: TrainingGoal = .generalFitness
    /// Nil for plans created before duration settings were available.
    var planDuration: TrainingPlanDuration?
    var planMinutes: Int?
    var daysPerWeek: Int = 4
    var units: UnitSystem = .imperial
    var reminder = ReminderSettings()
    var deskBreaks = DeskBreakSettings()
    /// Working weights (8–12 reps) found with the weight finder, by exercise ID.
    var workingWeights: [String: Double] = [:]
    var exerciseTargetDefaults: [String: ExerciseTargetDefaults] = [:]
    /// Sore spots to go easy on: workouts swap out exercises that load them, until cleared.
    var soreSpots: Set<SoreSpot> = []
    /// When the sore spots were last changed.
    var soreSpotsSince: Date?
    /// Low impact only: HIIT classes and every other workout swap jumps and runs for joint-friendly moves.
    var lowImpact = false
    /// Prefer alternatives to selected lifts that place higher loads on the spine.
    var lowSpinalLoad = false
    var lowImpactReplacements: [String: String] = [:]
    var lowSpinalLoadReplacements: [String: String] = [:]

    init(equipment: Set<Equipment> = [.dumbbells], daysPerWeek: Int = 4, units: UnitSystem = .imperial,
         reminder: ReminderSettings = ReminderSettings()) {
        equipmentLocations = EquipmentLocation.presets(homeEquipment: equipment)
        self.daysPerWeek = daysPerWeek
        self.units = units
        self.reminder = reminder
    }

    private enum CodingKeys: String, CodingKey {
        case equipment, equipmentLocations, defaultEquipmentLocationID, daysPerWeek, units, reminder
        case deskBreaks, workingWeights, soreSpots, soreSpotsSince, lowImpact, lowSpinalLoad, goal
        case planDuration, planMinutes
        case lowImpactReplacements, lowSpinalLoadReplacements
        case exerciseTargetDefaults
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(equipment, forKey: .equipment)
        try c.encode(equipmentLocations, forKey: .equipmentLocations)
        try c.encode(defaultEquipmentLocationID, forKey: .defaultEquipmentLocationID)
        try c.encode(goal, forKey: .goal)
        try c.encodeIfPresent(planDuration, forKey: .planDuration)
        try c.encodeIfPresent(planMinutes, forKey: .planMinutes)
        try c.encode(daysPerWeek, forKey: .daysPerWeek)
        try c.encode(units, forKey: .units)
        try c.encode(reminder, forKey: .reminder)
        try c.encode(deskBreaks, forKey: .deskBreaks)
        try c.encode(workingWeights, forKey: .workingWeights)
        if !exerciseTargetDefaults.isEmpty { try c.encode(exerciseTargetDefaults, forKey: .exerciseTargetDefaults) }
        try c.encode(soreSpots, forKey: .soreSpots)
        try c.encodeIfPresent(soreSpotsSince, forKey: .soreSpotsSince)
        try c.encode(lowImpact, forKey: .lowImpact)
        try c.encode(lowSpinalLoad, forKey: .lowSpinalLoad)
        if !lowImpactReplacements.isEmpty { try c.encode(lowImpactReplacements, forKey: .lowImpactReplacements) }
        if !lowSpinalLoadReplacements.isEmpty { try c.encode(lowSpinalLoadReplacements, forKey: .lowSpinalLoadReplacements) }
    }

    // Missing keys (older saves) fall back to defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = TrainingProfile()
        let legacy = try c.decodeIfPresent(Set<Equipment>.self, forKey: .equipment) ?? defaults.equipment
        let saved = try c.decodeIfPresent([EquipmentLocation].self, forKey: .equipmentLocations) ?? []
        let presets = EquipmentLocation.presets(homeEquipment: legacy)
        equipmentLocations = presets.map { preset in
            var location = preset
            location.equipment = saved.first { $0.id == preset.id }?.equipment ?? preset.equipment
            return location
        } + saved.filter(\.isCustom)
        let preferred = try c.decodeIfPresent(String.self, forKey: .defaultEquipmentLocationID)
        defaultEquipmentLocationID = equipmentLocations.first { $0.id == preferred }?.id ?? EquipmentLocation.homeID
        goal = try c.decodeIfPresent(TrainingGoal.self, forKey: .goal) ?? defaults.goal
        planDuration = try c.decodeIfPresent(TrainingPlanDuration.self, forKey: .planDuration)
        planMinutes = try c.decodeIfPresent(Int.self, forKey: .planMinutes)
        daysPerWeek = try c.decodeIfPresent(Int.self, forKey: .daysPerWeek) ?? defaults.daysPerWeek
        units = try c.decodeIfPresent(UnitSystem.self, forKey: .units) ?? defaults.units
        reminder = try c.decodeIfPresent(ReminderSettings.self, forKey: .reminder) ?? defaults.reminder
        deskBreaks = try c.decodeIfPresent(DeskBreakSettings.self, forKey: .deskBreaks) ?? defaults.deskBreaks
        workingWeights = try c.decodeIfPresent([String: Double].self, forKey: .workingWeights) ?? [:]
        exerciseTargetDefaults = try c.decodeIfPresent([String: ExerciseTargetDefaults].self, forKey: .exerciseTargetDefaults) ?? [:]
        soreSpots = try c.decodeIfPresent(Set<SoreSpot>.self, forKey: .soreSpots) ?? []
        soreSpotsSince = try c.decodeIfPresent(Date.self, forKey: .soreSpotsSince)
        lowImpact = try c.decodeIfPresent(Bool.self, forKey: .lowImpact) ?? false
        lowSpinalLoad = try c.decodeIfPresent(Bool.self, forKey: .lowSpinalLoad) ?? false
        lowImpactReplacements = try c.decodeIfPresent([String: String].self, forKey: .lowImpactReplacements) ?? [:]
        lowSpinalLoadReplacements = try c.decodeIfPresent([String: String].self, forKey: .lowSpinalLoadReplacements) ?? [:]
    }
}

/// A finished workout as saved on device.
struct CompletedWorkout: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    /// Set when the workout came from the program.
    var programSessionID: UUID?
    var kind: SessionKind?
    var title: String
    var summary: WorkoutSummary
    var log: [LoggedSet]
    /// Set when the workout was a challenge day.
    var challengeDay: ChallengeDayRef?
    /// Live heart rate recorded during the workout (watch or Bluetooth strap), if any.
    var heartRate: HeartRateStats?
    /// Time in heart-rate zones and recovery after sets, worked out when the workout was saved.
    var heartRateSummary: HeartRateSummary?
    /// GPS track of an outdoor walk or run, when it was recorded.
    var route: RouteTrack?
    var routeWeather: RouteWeather?
    /// Nil preserves credit for older records and for finalized benchmark sessions.
    var programCredit: ProgramWorkoutCredit?
    /// Exact prescription for repeat, including format, exercise order, and set inputs.
    var replay: WorkoutReplay?
    var durationRecord: WorkoutDurationRecord?
    /// Changes a person can review after closing the workout or syncing it from Watch.
    var targetChanges: [WorkoutTargetChange]?
    var targetSourceWorkoutID: UUID?
    /// Units entered when this workout was logged. Older workouts use their profile units.
    var loggedWeightUnits: UnitSystem?

    /// Date of an explicit review of a workout without recorded replay units.
    var weightUnitsReviewedAt: Date?

    var indoorBikeSummary: FitnessMachineSummary?
    var rogueMachineSummaries: [RogueEchoMachine: FitnessMachineSummary]?
    var echoTrace: EchoWorkoutTrace?
    var pauses: [DateInterval]?
    var maxHeartRate: Double?
    var cardioDistance: [CardioDistanceInterval]?

    var canReviewWeightUnits: Bool {
        replay?.units == nil && log.contains { !$0.skipped && $0.result?.weight != nil }
    }

    func weightForDisplay(_ value: Double, in units: UnitSystem) -> Double {
        guard let original = replay?.units ?? loggedWeightUnits, original != units else { return value }
        return original == .imperial ? value * 0.45359237 : value / 0.45359237
    }

    var date: Date { summary.startedAt }
    var minutes: Double { Double(summary.activeSeconds) / 60 }
}

/// Everything ArizonaFit keeps on device, saved as one JSON file.
struct TrainingData: Codable, Hashable, Sendable {
    private static let currentSchemaVersion = 1
    private var schemaVersion = TrainingData.currentSchemaVersion

    var hasCompletedOnboarding = false
    var profile = TrainingProfile()
    var benchmarks: [BenchmarkResult] = []
    var benchmarkEstimate: BenchmarkResult?
    var program: Program?
    var programStartedAt: Date?
    var trainingSchedule: TrainingSchedule?
    var importedSessionCredits: [UUID: ImportedSessionCredit] = [:]

    var activeSchedule: TrainingSchedule? {
        guard let trainingSchedule, trainingSchedule.programID == program?.id else { return nil }
        return trainingSchedule
    }

    func scheduledSession(on now: Date, calendar: Calendar = .current) -> (week: Int, session: ProgramSession)? {
        scheduledSessions(on: now, calendar: calendar).first
    }

    func scheduledSessions(on now: Date, calendar: Calendar = .current) -> [(week: Int, session: ProgramSession)] {
        guard let program, !planHasEnded(on: now, calendar: calendar) else { return [] }
        let log = TrainingLog(workouts: workouts, importedCredits: importedSessionCredits, calendar: calendar)
        guard let schedule = activeSchedule else {
            return log.nextSession(in: program).map { [$0] } ?? []
        }
        let day = TrainingDay(now, calendar: calendar)
        guard !schedule.isPaused(day) else { return [] }
        let sessions = Dictionary(program.weeks.flatMap { week in
            week.sessions.map { ($0.id, (week.number, $0)) }
        }, uniquingKeysWith: { first, _ in first })
        let running = usesSavedPlans ? Set(customTrainingPlans.filter { isPlanRunning($0, on: now, calendar: calendar) }.map(\.id)) : []
        return schedule.entries.filter {
            guard $0.day == day, !log.programStatus(for: $0.id).isComplete else { return false }
            if !usesSavedPlans { return true }
            guard let planID = $0.planID, running.contains(planID),
                  let start = savedPlanRuns?[planID]?.startedOn else { return false }
            return ($0.rotationDay ?? $0.day) >= start
        }.compactMap { sessions[$0.id] }
    }

    func planHasEnded(on date: Date, calendar: Calendar = .current) -> Bool {
        !usesSavedPlans && (profile.planDuration?.endDay.map { $0 < TrainingDay(date, calendar: calendar) } ?? false)
    }

    mutating func arrangeScheduleForNewProgram(now: Date, calendar: Calendar = .current) {
        guard let program else { return }
        guard var schedule = trainingSchedule ?? (profile.planDuration == nil ? nil : TrainingSchedule(
            programID: program.id, weekdays: TrainingSchedule.defaultWeekdays(frequency: profile.daysPerWeek),
            updatedAt: now)) else { return }
        schedule.endDay = profile.planDuration?.endDay
        let log = TrainingLog(workouts: workouts, importedCredits: importedSessionCredits, calendar: calendar)
        schedule.arrange(program: program, from: TrainingDay(now, calendar: calendar),
                         completed: log.completedSessionIDs, calendar: calendar)
        schedule.updatedAt = now
        schedule.revision = UUID()
        trainingSchedule = schedule
    }
    var workouts: [CompletedWorkout] = []
    var strengthScoreResetDates: [String: Date] = [:]
    var workoutFeedback: [UUID: WorkoutFeedbackEdit] = [:]
    var savedRoutes: [UUID: SavedRoute] = [:]
    var challenges: [ChallengeEnrollment] = []
    /// Sync bookkeeping: deleted workouts (so another device doesn't bring them back) and edit times.
    var deletedWorkoutIDs: Set<UUID> = []
    var profileUpdatedAt: Date?
    var xpDecayStartedAt: Date?
    var challengesUpdatedAt: Date?
    /// Workouts the person built themselves, and ones they deleted (for sync).
    var customTrainingPlans: [CustomTrainingPlan] = []
    var deletedCustomPlanIDs: Set<UUID> = []
    var savedPlanRuns: [UUID: SavedPlanRun]?
    var savedPlanCalendarThrough: TrainingDay?
    var removedBuiltInPlanIDs: Set<UUID>?
    var customWorkouts: [CustomWorkout] = []
    var deletedCustomWorkoutIDs: Set<UUID> = []
    var workoutFavorites: [WorkoutFavorite] = []
    var milestones: [UUID: PersonalMilestone] = [:]
    var milestoneAwards: [UUID: MilestoneAward] = [:]
    var deletedMilestoneIDs: Set<UUID> = []

    /// Older workouts inherit the current default once, then keep their assigned location.
    @discardableResult
    mutating func assignDefaultLocationsToLegacyWorkouts() -> Bool {
        let legacy = customWorkouts.indices.filter { customWorkouts[$0].equipmentLocationID == nil }
        for index in legacy {
            customWorkouts[index].equipmentLocationID = profile.defaultEquipmentLocation.id
        }
        return !legacy.isEmpty
    }

    var favoriteWorkoutIDs: Set<WorkoutCatalogID> {
        Set(workoutFavorites.filter(\.isFavorite).map(\.id))
    }

    init() {}

    // Missing keys (older saves) fall back to defaults so an app update never loses data.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 0
        guard (0...Self.currentSchemaVersion).contains(version) else {
            throw TrainingSchemaError.unsupported(version)
        }
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        profile = try c.decodeIfPresent(TrainingProfile.self, forKey: .profile) ?? TrainingProfile()
        benchmarks = try c.decodeIfPresent([BenchmarkResult].self, forKey: .benchmarks) ?? []
        benchmarkEstimate = try c.decodeIfPresent(BenchmarkResult.self, forKey: .benchmarkEstimate)
        program = try c.decodeIfPresent(Program.self, forKey: .program)
        programStartedAt = try c.decodeIfPresent(Date.self, forKey: .programStartedAt)
        trainingSchedule = try c.decodeIfPresent(TrainingSchedule.self, forKey: .trainingSchedule)
        importedSessionCredits = try c.decodeIfPresent([UUID: ImportedSessionCredit].self, forKey: .importedSessionCredits) ?? [:]
        workouts = try c.decodeIfPresent([CompletedWorkout].self, forKey: .workouts) ?? []
        strengthScoreResetDates = try c.decodeIfPresent([String: Date].self, forKey: .strengthScoreResetDates) ?? [:]
        workoutFeedback = try c.decodeIfPresent([UUID: WorkoutFeedbackEdit].self, forKey: .workoutFeedback) ?? [:]
        savedRoutes = try c.decodeIfPresent([UUID: SavedRoute].self, forKey: .savedRoutes) ?? [:]
        challenges = try c.decodeIfPresent([ChallengeEnrollment].self, forKey: .challenges) ?? []
        deletedWorkoutIDs = try c.decodeIfPresent(Set<UUID>.self, forKey: .deletedWorkoutIDs) ?? []
        profileUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .profileUpdatedAt)
        xpDecayStartedAt = try c.decodeIfPresent(Date.self, forKey: .xpDecayStartedAt)
        challengesUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .challengesUpdatedAt)
        customTrainingPlans = try c.decodeIfPresent([CustomTrainingPlan].self, forKey: .customTrainingPlans) ?? []
        deletedCustomPlanIDs = try c.decodeIfPresent(Set<UUID>.self, forKey: .deletedCustomPlanIDs) ?? []
        savedPlanRuns = try c.decodeIfPresent([UUID: SavedPlanRun].self, forKey: .savedPlanRuns)
        savedPlanCalendarThrough = try c.decodeIfPresent(TrainingDay.self, forKey: .savedPlanCalendarThrough)
        removedBuiltInPlanIDs = try c.decodeIfPresent(Set<UUID>.self, forKey: .removedBuiltInPlanIDs)
        customWorkouts = try c.decodeIfPresent([CustomWorkout].self, forKey: .customWorkouts) ?? []
        deletedCustomWorkoutIDs = try c.decodeIfPresent(Set<UUID>.self, forKey: .deletedCustomWorkoutIDs) ?? []
        workoutFavorites = try c.decodeIfPresent([WorkoutFavorite].self, forKey: .workoutFavorites) ?? []
        milestones = try c.decodeIfPresent([UUID: PersonalMilestone].self, forKey: .milestones) ?? [:]
        milestoneAwards = try c.decodeIfPresent([UUID: MilestoneAward].self, forKey: .milestoneAwards) ?? [:]
        deletedMilestoneIDs = try c.decodeIfPresent(Set<UUID>.self, forKey: .deletedMilestoneIDs) ?? []
    }

    var baselineBenchmark: BenchmarkResult? { benchmarks.min { $0.date < $1.date } }
    var latestBenchmark: BenchmarkResult? { benchmarks.max { $0.date < $1.date } }
    var programBenchmark: BenchmarkResult? { latestBenchmark ?? benchmarkEstimate }
}

enum TrainingSchemaError: LocalizedError {
    case unsupported(Int)

    var errorDescription: String? {
        switch self {
        case .unsupported(let version):
            String(localized: "This training file uses an unsupported format (version \(version)). Update Arizona Fit and try again.")
        }
    }
}

/// A workout recorded by another app (Apple Workout app, Watch, …) and read from Apple Health.
/// Not stored by ArizonaFit; re-read from Health on refresh.
struct ExternalWorkout: Codable, Hashable, Identifiable, Sendable {
    /// HealthKit sample UUID.
    var id: UUID
    var activityName: String
    var symbol: String
    var sourceName: String
    var startDate: Date
    var endDate: Date
    var durationSeconds: TimeInterval
    var distanceMeters: Double?
    var activeCalories: Double?
    var averageHeartRate: Double? = nil
    var isRun: Bool = false

    var minutes: Double { durationSeconds / 60 }

    /// Seconds per km for runs with a real distance.
    var paceSecondsPerKm: Double? {
        guard isRun, let meters = distanceMeters, meters >= 500, durationSeconds > 0 else { return nil }
        return durationSeconds / (meters / 1000)
    }
}

/// One row in a merged workout history.
enum HistoryEntry: Identifiable, Hashable, Sendable {
    case app(CompletedWorkout)
    case health(ExternalWorkout)

    var id: UUID {
        switch self {
        case .app(let workout): return workout.id
        case .health(let workout): return workout.id
        }
    }

    var date: Date {
        switch self {
        case .app(let workout): return workout.date
        case .health(let workout): return workout.startDate
        }
    }

    var minutes: Double {
        switch self {
        case .app(let workout): return workout.minutes
        case .health(let workout): return workout.minutes
        }
    }
}
