import Foundation

/// A saved reference to a workout template, independent of the generated plan's ID or title.
enum WorkoutCatalogID: Codable, Hashable, Sendable {
    case builtIn(QuickWorkouts.Preset)
    case interval(IntervalWorkouts.Preset)
    case hiit(HIITClass.Focus)
    case zoneTwo(String)
    case custom(UUID)
    case program(UUID)

    var canFavorite: Bool {
        if case .program = self { return false }
        return true
    }

    var sortKey: String {
        switch self {
        case .builtIn(let id): "builtIn/" + id.rawValue
        case .interval(let id): "interval/" + id.rawValue
        case .hiit(let id): "hiit/" + id.rawValue
        case .zoneTwo(let id): "zoneTwo/" + id
        case .custom(let id): "custom/" + id.uuidString
        case .program(let id): "program/" + id.uuidString
        }
    }

    var customID: UUID? {
        if case .custom(let id) = self { return id }
        return nil
    }
}

struct WorkoutFavorite: Codable, Hashable, Sendable {
    let id: WorkoutCatalogID
    let isFavorite: Bool
    let updatedAt: Date

    static func merge(_ local: [Self], _ remote: [Self], deletedCustoms: Set<UUID>) -> [Self] {
        var merged: [WorkoutCatalogID: Self] = [:]
        for change in local + remote {
            if let id = change.id.customID, deletedCustoms.contains(id) { continue }
            if let previous = merged[change.id] {
                if previous.updatedAt > change.updatedAt { continue }
                if previous.updatedAt == change.updatedAt, !previous.isFavorite { continue }
            }
            merged[change.id] = change
        }
        return merged.values.sorted { $0.id.sortKey < $1.id.sortKey }
    }
}

struct WorkoutPreparation {
    var plan: WorkoutPlan
    var changes: [SoreSpotSwap.Change]
    var lowImpactChanges: [LowImpact.Change]
    var spinalLoadChanges: [EquipmentPrescription.Change]
    var removedBlocks: [Int]
    var isUnchanged: Bool { changes.isEmpty && lowImpactChanges.isEmpty && spinalLoadChanges.isEmpty }

    init(_ plan: WorkoutPlan, profile: TrainingProfile, library: ExerciseLibrary = .bundled) {
        let restored = plan.restoringOriginalMovements(library: library)
        let preferred = ExerciseReplacementMode.applySaved(to: restored, profile: profile, equipment: profile.equipment,
                                                           library: library)
        let low = profile.lowImpact ? LowImpact.adjust(preferred.plan, library: library,
            unavailablePreferences: preferred.unavailableLowImpactPreferences) : (preferred.plan, [])
        let spinal = LowSpinalLoad.adjust(low.0, profile: profile, equipment: profile.equipment, library: library)
        let sore = SoreSpotSwap.adjust(spinal.plan, avoiding: profile.soreSpots, equipment: profile.equipment,
                                       library: library, lowImpact: profile.lowImpact, lowSpinalLoad: profile.lowSpinalLoad,
                                       allowEmpty: profile.lowImpact || profile.lowSpinalLoad)
        self.plan = sore.plan
        self.changes = sore.changes
        self.lowImpactChanges = preferred.lowImpact + low.1
        self.spinalLoadChanges = preferred.spinalLoad + spinal.changes
        let removedBySpinalLoad = Set(spinal.removedBlocks)
        let kept = plan.blocks.indices.filter { !removedBySpinalLoad.contains($0) }
        self.removedBlocks = (spinal.removedBlocks + sore.removedBlocks.map { kept[$0] }).sorted()
    }
}

struct WorkoutRequirements {
    let equipment: Set<Equipment>
    let exerciseIDs: Set<String>
    let muscles: Set<Muscle>
    let isOutdoor: Bool
    let isLowImpact: Bool
    let isLowSpinalLoad: Bool
    let fitsEquipment: Bool
    let avoidsSoreSpots: Bool
    let seconds: TimeInterval

    init(plan: WorkoutPlan, profile: TrainingProfile, library: ExerciseLibrary = .bundled) {
        let ids = Set(plan.blocks.map(\.exerciseID))
        let exercises = ids.compactMap { library.exercise(id: $0) }
        equipment = Set(exercises.flatMap(\.equipment))
        exerciseIDs = ids
        muscles = Set(exercises.flatMap { MuscleMap.muscles(for: $0).keys })
        isOutdoor = OutdoorCardio.isOutdoor(plan)
        isLowImpact = ids.allSatisfy { LowImpact.alternative(for: $0) == $0 }
        isLowSpinalLoad = ids.allSatisfy { !LowSpinalLoad.isHigherLoad($0) }
        fitsEquipment = !ids.isEmpty && exercises.count == ids.count && exercises.allSatisfy { $0.isAvailable(with: profile.equipment) }
        avoidsSoreSpots = exercises.allSatisfy { JointLoad.spots(for: $0).isDisjoint(with: profile.soreSpots) }
        seconds = WorkoutEstimate.seconds(for: plan)
    }
}

struct WorkoutCatalogEntry: Identifiable {
    enum Category: String, CaseIterable, Identifiable {
        case quick, recovery, custom, interval, hiit, cardio, program

        var id: String { rawValue }
        var title: String {
            switch self {
            case .quick: String(localized: "Quick workouts")
            case .recovery: String(localized: "Recovery routines")
            case .custom: String(localized: "Your workouts")
            case .interval: String(localized: "Interval timers")
            case .hiit: String(localized: "HIIT class")
            case .cardio: String(localized: "Zone 2 cardio")
            case .program: String(localized: "Training plan")
            }
        }

        var symbol: String {
            switch self {
            case .quick: "timer"
            case .recovery: "figure.cooldown"
            case .custom: "list.bullet.rectangle"
            case .interval: "clock.arrow.circlepath"
            case .hiit: "bolt.heart"
            case .cardio: "heart.circle"
            case .program: "calendar"
            }
        }
    }

    let id: WorkoutCatalogID
    let title: String
    let category: Category
    let plan: WorkoutPlan
    let preparedPlan: WorkoutPlan
    let requirements: WorkoutRequirements
    var session: ProgramSession?
    var movementFlags: MovementFlags = []

    var minutes: Int { max(1, Int(ceil(requirements.seconds / 60))) }
}

struct WorkoutCatalogFilter: Equatable {
    enum SortOrder: String, CaseIterable, Identifiable {
        case preferenceMatch, name, shortest

        var id: Self { self }

        var title: String {
            switch self {
            case .preferenceMatch: String(localized: "Preference match")
            case .name: String(localized: "Name")
            case .shortest: String(localized: "Shortest first")
            }
        }
    }

    enum Environment: String, CaseIterable, Identifiable {
        case indoors, outdoors
        var id: String { rawValue }
    }
    enum Gear: Hashable {
        case bodyweight
        case requires(Equipment)
    }
    var duration: Int?
    var gear: Gear?
    var muscle: Muscle?
    var category: WorkoutCatalogEntry.Category?
    var environment: Environment?
    var lowImpact = false
    var hidesMovementFlags = false
    var sortOrder: SortOrder = .preferenceMatch

    func matches(_ entry: WorkoutCatalogEntry) -> Bool {
        let needs = entry.requirements
        guard needs.fitsEquipment,
              duration.map({ needs.seconds <= Double($0 * 60) }) ?? true,
              muscle.map({ needs.muscles.contains($0) }) ?? true,
              category.map({ entry.category == $0 }) ?? true,
              environment.map({ needs.isOutdoor == ($0 == .outdoors) }) ?? true,
              !lowImpact || (needs.isLowImpact && !entry.movementFlags.contains(.highImpact)),
              !hidesMovementFlags || entry.movementFlags.isEmpty else { return false }
        switch gear {
        case .bodyweight: return needs.equipment.isEmpty
        case .requires(let equipment): return needs.equipment.contains(equipment)
        case nil: return true
        }
    }
}

struct MovementFlags: OptionSet, Codable, Hashable, Sendable {
    let rawValue: Int
    static let highImpact = Self(rawValue: 1)
    static let spinalLoad = Self(rawValue: 2)

    var labels: [String] {
        var labels: [String] = []
        if contains(.highImpact) { labels.append(String(localized: "High impact")) }
        if contains(.spinalLoad) { labels.append(String(localized: "Spinal load")) }
        return labels
    }
}

extension TrainingProfile {
    var enabledMovementFlags: MovementFlags {
        var flags: MovementFlags = []
        if lowImpact { flags.insert(.highImpact) }
        if lowSpinalLoad { flags.insert(.spinalLoad) }
        return flags
    }

    func movementFlags(forExercise id: String) -> MovementFlags {
        var flags: MovementFlags = []
        if LowImpact.isHighImpact(id) || id == ExerciseLibrary.ID.runWalkTest { flags.insert(.highImpact) }
        if LowSpinalLoad.isHigherLoad(id) { flags.insert(.spinalLoad) }
        return flags.intersection(enabledMovementFlags)
    }

    func movementFlags(for plan: WorkoutPlan) -> MovementFlags {
        plan.blocks.reduce(into: MovementFlags()) { $0.formUnion(movementFlags(forExercise: $1.exerciseID)) }
    }
}

struct WorkoutCatalog {
    let entries: [WorkoutCatalogEntry]

    init(data: TrainingData, classMinutes: Int, zoneTwoMinutes: Int = 45,
         now: Date = Date(), library: ExerciseLibrary = .bundled) {
        let profile = data.profile
        let log = TrainingLog(workouts: data.workouts)
        func item(_ id: WorkoutCatalogID, _ category: WorkoutCatalogEntry.Category, _ plan: WorkoutPlan,
                  title: String? = nil, session: ProgramSession? = nil) -> WorkoutCatalogEntry {
            var prepared: WorkoutPlan
            if session?.kind == .benchmark {
                prepared = plan
            } else if profile.lowImpact || profile.lowSpinalLoad {
                prepared = EquipmentPrescription(plan: plan, targets: nil, profile: profile,
                                                 equipment: profile.equipment, library: library).plan
            } else {
                prepared = WorkoutPreparation(plan, profile: profile, library: library).plan
            }
            if session?.kind == .cardio && session?.customAssignmentID == nil && profile.lowImpact { prepared.title = SessionKind.cardio.suggestedTitle(lowImpact: true) }
            return WorkoutCatalogEntry(id: id, title: title ?? String(localized: String.LocalizationValue(plan.title)),
                                       category: category, plan: plan, preparedPlan: prepared,
                                       requirements: WorkoutRequirements(plan: prepared, profile: profile, library: library),
                                       session: session, movementFlags: id == .hiit(.power) ? profile.enabledMovementFlags
                                           : profile.movementFlags(for: category == .custom ? prepared : plan))
        }

        let quick = QuickWorkouts.quickPresets(equipment: profile.equipment) +
            [(.justFive, QuickWorkouts.justFive), (.shortWalk, QuickWorkouts.shortWalk)] + QuickWorkouts.recoveryPresets()
        let intervals = IntervalWorkouts.namedPresets(equipment: profile.equipment)
        let focus = HIITClass.focus(for: now)
        let focuses = [focus] + HIITClass.Focus.allCases.filter { $0 != focus }
        let classes = focuses.map { focus in
            item(.hiit(focus), .hiit, HIITClass.make(focus: focus, minutes: classMinutes, equipment: profile.equipment,
                                                    seed: HIITClass.seed(for: now), library: library),
                 title: String(localized: String.LocalizationValue(focus.title)))
        }
        let cardio = ZoneTwo.activities(equipment: profile.equipment, library: library).map { id in
            let activity = library.exercise(id: id)?.name ?? id
            return item(ZoneTwo.catalogID(for: id), .cardio, ZoneTwo.make(exerciseID: id, minutes: zoneTwoMinutes, library: library),
                        title: String(localized: "Zone 2 · \(String(localized: String.LocalizationValue(activity)))"))
        }
        let program = data.program?.weeks.flatMap { week in
            week.sessions.map { session in
                item(.program(session.id), .program, log.prescription(for: session).plan,
                     title: session.displayTitle(lowImpact: profile.lowImpact), session: session)
            }
        } ?? []
        let candidates = quick.map { item(.builtIn($0.0), $0.0.isRecovery ? .recovery : .quick, $0.1) } +
            intervals.map { item(.interval($0.0), .interval, $0.1) } + classes + cardio +
            data.customWorkouts.map { item(.custom($0.id), .custom, $0.plan, title: $0.name) } + program
        entries = Self.sorted(candidates, by: .preferenceMatch)
    }

    func results(query: String, filter: WorkoutCatalogFilter = .init(),
                 library: ExerciseLibrary = .bundled) -> [WorkoutCatalogEntry] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return Self.sorted(entries.filter(filter.matches), by: filter.sortOrder) }
        let exercises = Set(ExerciseMatcher.matches(query, in: library).map(\.id)).union(
            library.exercises.filter { String(localized: String.LocalizationValue($0.name)).localizedStandardContains(query) }.map(\.id))
        let matches = entries.filter { entry in
            filter.matches(entry) && (entry.title.localizedStandardContains(query) ||
                entry.preparedPlan.title.localizedStandardContains(query) || entry.category.title.localizedStandardContains(query) ||
                !entry.requirements.exerciseIDs.isDisjoint(with: exercises) ||
                entry.plan.blocks.contains { exercises.contains($0.exerciseID) })
        }
        return Self.sorted(matches, by: filter.sortOrder)
    }

    private static func sorted(_ entries: [WorkoutCatalogEntry], by order: WorkoutCatalogFilter.SortOrder)
        -> [WorkoutCatalogEntry] {
        entries.sorted { a, b in
            if order == .preferenceMatch && a.movementFlags.isEmpty != b.movementFlags.isEmpty {
                return a.movementFlags.isEmpty
            }
            if order == .shortest && a.requirements.seconds != b.requirements.seconds {
                return a.requirements.seconds < b.requirements.seconds
            }
            let alphabetical = a.title.localizedStandardCompare(b.title)
            if alphabetical != .orderedSame { return alphabetical == .orderedAscending }
            return a.id.sortKey < b.id.sortKey
        }
    }

    func surpriseCandidates(within minutes: Int, lowImpactOnly: Bool, query: String = "",
                            filter: WorkoutCatalogFilter = .init()) -> [WorkoutCatalogEntry] {
        var filter = filter
        filter.duration = min(minutes, filter.duration ?? minutes)
        filter.lowImpact = lowImpactOnly || filter.lowImpact
        filter.hidesMovementFlags = true
        return results(query: query, filter: filter).filter {
            $0.category != .program && $0.requirements.avoidsSoreSpots
        }
    }
}
