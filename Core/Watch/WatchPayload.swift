import Foundation

/// A workout the watch can start: the next plan session or a quick workout.
struct WatchWorkoutOption: Codable, Hashable, Identifiable, Sendable {
    var id: UUID { programSessionID ?? plan.id }
    var title: String
    var detail: String
    var plan: WorkoutPlan
    var programSessionID: UUID?
    var kind: SessionKind?
    var programTargets: ProgramWorkoutTargets?
    var workoutSource: WorkoutCatalogID?
    var movementFlags: MovementFlags?
    var appliedMovementReplacements: MovementFlags?
    var equipmentLocationID: String?
    /// What each exercise starts at when the plan names no weight, worked out from past workouts on the phone.
    var startingWeights: [String: Double]?

    /// The phone may be offline. Apply Watch attempts that are newer than its last context.
    func applyingLocalWorkouts(_ workouts: [CompletedWorkout]) -> WatchWorkoutOption? {
        guard let programSessionID, let programTargets else { return self }
        let positions = Set(workouts.filter { $0.programSessionID == programSessionID }
            .compactMap(\.programCredit).flatMap(\.creditedPositions))
        guard !positions.isEmpty else { return self }
        let prescription = ProgramPrescription(plan: plan, mappedTargets: programTargets, alreadyDone: positions)
        guard prescription.plan.totalSets > 0 else { return nil }
        var option = self
        option.plan = prescription.plan
        option.programTargets = prescription.targets
        option.detail = String(localized: "\(prescription.plan.totalSets) sets remaining")
        return option
    }
}

/// Today's progress as the phone sees it (including Apple Health workouts).
struct WatchToday: Codable, Hashable, Sendable {
    var day: Date
    var minutes: Double
    var goalMinutes: Int
    var streak: Int

    /// Adds workouts finished on the watch since the phone last sent this (same day only).
    func adding(minutes extra: Double, now: Date, calendar: Calendar = .current) -> WatchToday {
        guard calendar.isDate(day, inSameDayAs: now) else {
            // A new day: the phone's numbers are stale. Count only what the watch did today.
            return WatchToday(day: now, minutes: extra, goalMinutes: goalMinutes,
                              streak: extra > 0 ? max(streak, 1) : streak)
        }
        return WatchToday(day: day, minutes: minutes + extra, goalMinutes: goalMinutes, streak: max(streak, extra > 0 ? 1 : 0))
    }

    var progress: Double { goalMinutes > 0 ? min(minutes / Double(goalMinutes), 1) : 0 }
}

struct DatedWatchWorkout: Codable, Hashable, Sendable {
    let day: TrainingDay
    var option: WatchWorkoutOption
}

/// What the phone tells the watch (sent as the WatchConnectivity application context).
struct WatchContext: Codable, Hashable, Sendable {
    var next: WatchWorkoutOption?
    var quick: [WatchWorkoutOption]
    var units: UnitSystem = .imperial
    var today: WatchToday?
    /// Exercises the person can do with their equipment, for quick log on the watch.
    var exerciseIDs: [String] = []
    /// The coming week, so an offline Watch can select the right session after midnight.
    var datedWorkouts: [DatedWatchWorkout]?
    var fasting: WatchFastingSnapshot?
    var maxHeartRate: Double?

    func programWorkout(on date: Date, calendar: Calendar = .current) -> WatchWorkoutOption? {
        programWorkouts(on: date, calendar: calendar).first
    }

    func programWorkouts(on date: Date, calendar: Calendar = .current) -> [WatchWorkoutOption] {
        guard let datedWorkouts else { return next.map { [$0] } ?? [] }
        let day = TrainingDay(date, calendar: calendar)
        return datedWorkouts.filter { $0.day == day }.map(\.option)
    }

    static let key = "context"
    static let requestKey = "requestWatchContext"

    /// Builds the context from the phone's data. A re-test isn't offered: it needs the phone's benchmark flow.
    /// `external` are Apple Health workouts from other apps (they count toward goal and streak).
    static func make(from data: TrainingData, goalMinutes: Int = 30, external: [ExternalWorkout] = [],
                     now: Date = Date(), calendar: Calendar = .current,
                     includesBuiltInWorkouts: Bool = true) -> WatchContext {
        let log = TrainingLog(workouts: data.workouts, importedCredits: data.importedSessionCredits)
        let fullLog = TrainingLog(workouts: data.workouts, external: external, calendar: calendar)
        func scheduledOptions(on date: Date) -> [WatchWorkoutOption] {
            data.scheduledSessions(on: date, calendar: calendar).compactMap { found in
                guard found.session.kind != .benchmark else { return nil }
                let prescription = log.prescription(for: found.session)
                let partial = log.programStatus(for: found.session.id) == .partial
                let entry = data.activeSchedule?.entries.first { $0.id == found.session.id }
                let title = found.session.displayTitle(lowImpact: data.profile.lowImpact)
                let detail = partial ? String(localized: "\(prescription.plan.totalSets) sets remaining")
                    : data.planTitle(for: entry?.planID) ?? "Week \(found.week) · \(title)"
                return WatchWorkoutOption(title: title, detail: detail, plan: prescription.plan,
                                          programSessionID: found.session.id, kind: found.session.kind,
                                          programTargets: prescription.targets,
                                          equipmentLocationID: found.session.equipmentLocationID)
            }
        }
        let custom = data.customWorkouts.map {
            WatchWorkoutOption(title: $0.plan.title, detail: "Your workout · \(Plural.count($0.plan.totalSets, "set"))",
                               plan: $0.plan, kind: $0.kind, workoutSource: .custom($0.id),
                               equipmentLocationID: $0.equipmentLocationID)
        }
        let routines = QuickWorkouts.quickPresets(equipment: data.profile.equipment) + QuickWorkouts.recoveryPresets()
        let quick = custom + routines.map { id, plan in
            WatchWorkoutOption(title: plan.title, detail: Plural.count(plan.totalSets, "set"), plan: plan, workoutSource: .builtIn(id))
        } + IntervalWorkouts.namedPresets(equipment: data.profile.equipment).map { id, plan in
            WatchWorkoutOption(title: plan.title, detail: plan.interval?.format.subtitle ?? "", plan: plan, workoutSource: .interval(id))
        }
        // Today's HIIT class (45 minutes) for the watch too.
        let focus = HIITClass.focus(for: now)
        let todaysClass = WatchWorkoutOption(
            title: SessionKind.hiit.title, detail: focus.title,
            plan: HIITClass.make(focus: focus, minutes: 45, equipment: data.profile.equipment, seed: HIITClass.seed(for: now)),
            kind: .hiit, workoutSource: .hiit(focus))
        var offered = includesBuiltInWorkouts ? quick : custom
        func apply(_ adjusted: EquipmentPrescription, to option: inout WatchWorkoutOption) {
            let id = option.plan.id
            option.plan = adjusted.plan
            option.plan.id = id
            option.programTargets = adjusted.targets
            var replacements: MovementFlags = []
            if !adjusted.lowImpactChanges.isEmpty { replacements.insert(.highImpact) }
            if !adjusted.spinalLoadChanges.isEmpty { replacements.insert(.spinalLoad) }
            option.appliedMovementReplacements = replacements.isEmpty ? nil : replacements
        }
        func profileForOption(_ option: inout WatchWorkoutOption) -> TrainingProfile? {
            guard let location = data.profile.workoutEquipmentLocation(option.equipmentLocationID) else { return nil }
            var profile = data.profile
            profile.setDefaultEquipmentLocation(location.id)
            if option.equipmentLocationID != nil {
                option.detail = String(localized: "\(option.detail) · \(location.displayName)")
            }
            return profile
        }
        func adjustedOptions(on date: Date) -> [WatchWorkoutOption] {
            scheduledOptions(on: date).compactMap { option in
                var option = option
                guard let profile = profileForOption(&option) else { return nil }
                let adjusted = EquipmentPrescription(plan: option.plan, targets: option.programTargets, profile: profile,
                                                     equipment: profile.equipment)
                guard adjusted.canStart else { return nil }
                apply(adjusted, to: &option)
                option.plan = option.plan.applyingExerciseDefaults(profile)
                return option
            }
        }
        if includesBuiltInWorkouts { offered.insert(todaysClass, at: custom.count) }
        offered = offered.compactMap { option in
            var option = option
            guard let profile = profileForOption(&option) else { return nil }
            if profile.lowImpact || profile.lowSpinalLoad {
                option.movementFlags = option.workoutSource == .hiit(.power) ? profile.enabledMovementFlags
                    : profile.movementFlags(for: option.plan)
                let prepared = EquipmentPrescription(plan: option.plan, targets: nil, profile: profile,
                                                     equipment: profile.equipment)
                guard prepared.canStart else { return nil }
                apply(prepared, to: &option)
            }
            option.plan = option.plan.applyingExerciseDefaults(profile)
            return WorkoutRequirements(plan: option.plan, profile: profile).fitsEquipment ? option : nil
        }
        // The watch has no training history, so the phone works out each starting weight.
        let weighed = TrainingLog(workouts: data.workouts, units: data.profile.units)
        var starting: [String: Double] = [:]
        func withStartingWeights(_ option: WatchWorkoutOption) -> WatchWorkoutOption {
            var weights: [String: Double] = [:]
            for block in option.plan.blocks where block.sets.contains(where: { $0.weight == nil }) {
                guard let exercise = ExerciseLibrary.bundled.exercise(id: block.exerciseID), exercise.isWeighted else { continue }
                let weight = starting[exercise.id] ?? ProgressionSuggestion.make(
                    exercise: exercise, lastSession: weighed.lastSets(of: exercise.id),
                    plannedReps: block.sets.first?.target.prescribedReps, readiness: nil, units: data.profile.units,
                    calibrated: data.profile.workingWeights[exercise.id],
                    feedback: weighed.lastWorkout(containing: exercise.id).flatMap { data.workoutFeedback[$0.id]?.feedback }
                ).weight ?? data.profile.units.fallbackWeight
                starting[exercise.id] = weight
                weights[exercise.id] = weight
            }
            var option = option
            option.startingWeights = weights.isEmpty ? nil : weights
            return option
        }
        var context = WatchContext(next: adjustedOptions(on: now).first.map(withStartingWeights),
                                   quick: offered.map(withStartingWeights), units: data.profile.units)
        if data.activeSchedule != nil {
            let today = TrainingDay(now, calendar: calendar)
            context.datedWorkouts = (0..<7).flatMap { offset in
                let day = today.adding(offset, calendar: calendar)
                return adjustedOptions(on: day.date(in: calendar)).map { DatedWatchWorkout(day: day, option: withStartingWeights($0)) }
            }
        }
        context.today = WatchToday(day: calendar.startOfDay(for: now), minutes: fullLog.minutes(on: now), goalMinutes: goalMinutes,
                                   streak: fullLog.streak(now: now))
        context.exerciseIDs = ExerciseLibrary.bundled.available(with: data.profile.equipment).map(\.id)
        return context
    }

    func message() throws -> [String: Any] {
        [Self.key: try JSONFileStore<WatchContext>.encode(self)]
    }

    init(next: WatchWorkoutOption?, quick: [WatchWorkoutOption], units: UnitSystem) {
        self.next = next
        self.quick = quick
        self.units = units
    }

    // Older contexts saved on the watch lack the newer keys.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        next = try c.decodeIfPresent(WatchWorkoutOption.self, forKey: .next)
        quick = try c.decodeIfPresent([WatchWorkoutOption].self, forKey: .quick) ?? []
        units = try c.decodeIfPresent(UnitSystem.self, forKey: .units) ?? .imperial
        today = try c.decodeIfPresent(WatchToday.self, forKey: .today)
        exerciseIDs = try c.decodeIfPresent([String].self, forKey: .exerciseIDs) ?? []
        datedWorkouts = try c.decodeIfPresent([DatedWatchWorkout].self, forKey: .datedWorkouts)
        fasting = try c.decodeIfPresent(WatchFastingSnapshot.self, forKey: .fasting)
        maxHeartRate = try c.decodeIfPresent(Double.self, forKey: .maxHeartRate)
    }

    init?(message: [String: Any]) {
        guard let data = message[Self.key] as? Data,
              let context = try? JSONFileStore<WatchContext>.decode(data) else { return nil }
        self = context
    }
}

/// A workout finished on the watch, sent to the phone (WatchConnectivity user info).
/// The watch already saved it to Apple Health, so the phone only records it.
enum WatchWorkoutTransfer {
    static let key = "workout"

    static func message(for workout: CompletedWorkout) throws -> [String: Any] {
        [key: try JSONFileStore<CompletedWorkout>.encode(workout)]
    }

    static func workout(from message: [String: Any]) -> CompletedWorkout? {
        guard let data = message[key] as? Data else { return nil }
        return try? JSONFileStore<CompletedWorkout>.decode(data)
    }
}

/// Taps on the wrist at each change of an interval workout run on the phone (sent as live messages
/// while the watch app is open, for example measuring heart rate).
enum WatchTapRelay {
    static let key = "tap"

    enum Kind: String, Sendable {
        /// Work starts.
        case start
        /// Rest starts.
        case rest
        /// 3, 2, 1.
        case tick
        case finish
        /// Zone 2: heart rate too low, pick it up.
        case up
        /// Zone 2: heart rate too high, ease off.
        case down
    }

    static func kind(for cue: CoachCue) -> Kind? {
        switch cue {
        case .startSet: return .start
        case .rest: return .rest
        case .countdown(let seconds): return seconds <= 3 ? .tick : nil
        case .finished: return .finish
        case .zone(.pickUp): return .up
        case .zone(.easeOff): return .down
        case .halfway, .water, .station, .zone(.backInZone): return nil
        }
    }
}
