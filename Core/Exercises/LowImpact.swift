import Foundation

/// Low impact only: no jumping or running. Jumps, hops and runs are swapped for moves that keep a foot
/// on the floor (step jacks, a high-knee march, step-back burpees, squat to calf raise, brisk walking).
/// Sets, times and rests stay the same.
enum LowImpact {
    static let stepJacks = "step-jacks"
    static let march = "high-knee-march"
    static let stepBackBurpee = "step-back-burpee"
    static let squatCalfRaise = "squat-calf-raise"

    /// Each high-impact exercise and its low-impact stand-in.
    static let alternatives: [String: String] = [
        "jumping-jacks": stepJacks,
        "jump-rope": stepJacks,
        "high-knees": march,
        OutdoorCardio.jogInPlace: march,
        OutdoorCardio.treadmill: OutdoorCardio.indoorWalk,
        OutdoorCardio.treadmillRun: OutdoorCardio.treadmillWalk,
        "burpee": stepBackBurpee,
        "jump-squat": squatCalfRaise,
        ExerciseLibrary.ID.easyRun: ExerciseLibrary.ID.briskWalk,
    ]

    static func isHighImpact(_ exerciseID: String) -> Bool { alternatives[exerciseID] != nil }

    /// The low-impact version of an exercise, or the exercise itself when it's already low impact.
    static func alternative(for exerciseID: String) -> String { alternatives[exerciseID] ?? exerciseID }

    struct Change: Codable, Hashable, Identifiable, Sendable {
        var id: String { from }
        var from: String
        var to: String
        var unavailablePreferredReplacement: String?
    }

    /// The plan with every high-impact exercise swapped for its low-impact stand-in, and what changed.
    /// The 12-minute run/walk test is left alone: it's a test, and walking it is already allowed.
    static func adjust(_ plan: WorkoutPlan, library: ExerciseLibrary = .bundled,
                       unavailablePreferences: [String: String] = [:]) -> (plan: WorkoutPlan, changes: [Change]) {
        var adjusted = plan
        var changes: [Change] = []
        for index in adjusted.blocks.indices {
            let id = adjusted.blocks[index].exerciseID
            guard let to = alternatives[id] else { continue }
            if let old = library.exercise(id: id), let new = library.exercise(id: to) {
                adjusted.blocks[index].sets = adjusted.blocks[index].sets.map { SoreSpotSwap.convert($0, from: old, to: new) }
            }
            adjusted.blocks[index].movementSourceID = adjusted.blocks[index].movementSourceID ?? id
            adjusted.blocks[index].exerciseID = to
            if !changes.contains(where: { $0.from == id }) {
                changes.append(Change(from: id, to: to, unavailablePreferredReplacement: unavailablePreferences[id]))
            }
        }
        if !changes.isEmpty { adjusted.id = UUID() }
        return (adjusted, changes)
    }
}

extension WorkoutPlan {
    /// A saved substitution carries its source so another preview can use current preferences.
    func restoringOriginalMovements(library: ExerciseLibrary) -> WorkoutPlan {
        var restored = self
        for index in blocks.indices {
            let block = blocks[index]
            guard let sourceID = block.movementSourceID, sourceID != block.exerciseID,
                  let source = library.exercise(id: sourceID) else { continue }
            restored.blocks[index].exerciseID = sourceID
            restored.blocks[index].movementSourceID = nil
            if let replacement = library.exercise(id: block.exerciseID), replacement.metric != source.metric {
                restored.blocks[index].sets = block.sets.map { SoreSpotSwap.convert($0, from: replacement, to: source) }
            }
        }
        return restored
    }
}

enum ExerciseReplacementMode: CaseIterable, Hashable {
    case lowSpinalLoad, lowImpact

    var title: String {
        switch self {
        case .lowImpact: String(localized: "Low-impact replacement")
        case .lowSpinalLoad: String(localized: "Low spinal load replacement")
        }
    }

    private var replacements: WritableKeyPath<TrainingProfile, [String: String]> {
        switch self {
        case .lowImpact: \.lowImpactReplacements
        case .lowSpinalLoad: \.lowSpinalLoadReplacements
        }
    }

    func isEnabled(in profile: TrainingProfile) -> Bool {
        switch self {
        case .lowImpact: profile.lowImpact
        case .lowSpinalLoad: profile.lowSpinalLoad
        }
    }

    func selection(for exerciseID: String, in profile: TrainingProfile) -> String? {
        profile[keyPath: replacements][exerciseID]
    }

    func save(_ replacement: String?, for exerciseID: String, in profile: inout TrainingProfile) {
        profile[keyPath: replacements][exerciseID] = replacement
    }

    func accepts(_ candidate: Exercise) -> Bool {
        switch self {
        case .lowImpact: !LowImpact.isHighImpact(candidate.id)
        case .lowSpinalLoad:
            !LowSpinalLoad.isHigherLoad(candidate.id)
                && !LowImpact.isHighImpact(candidate.id)
                && !JointLoad.spots(for: candidate).contains(.lowerBack)
        }
    }

    func candidates(for source: Exercise, equipment: Set<Equipment>, library: ExerciseLibrary = .bundled) -> [Exercise] {
        library.available(with: equipment).filter { matches($0, source: source) && accepts($0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func matches(_ candidate: Exercise, source: Exercise) -> Bool {
        candidate.id != source.id && candidate.kind == source.kind && candidate.metric == source.metric
            && (source.kind == .cardio || candidate.pattern == source.pattern)
    }

    static func applySaved(to plan: WorkoutPlan, profile: TrainingProfile, equipment: Set<Equipment>,
                           library: ExerciseLibrary)
        -> (plan: WorkoutPlan, lowImpact: [LowImpact.Change], spinalLoad: [EquipmentPrescription.Change],
            unavailableLowImpactPreferences: [String: String]) {
        let enabled = allCases.filter { $0.isEnabled(in: profile) }
        guard !enabled.isEmpty, !profile.lowImpactReplacements.isEmpty || !profile.lowSpinalLoadReplacements.isEmpty else {
            return (plan, [], [], [:])
        }
        var adjusted = plan
        var impact: [LowImpact.Change] = []
        var spinal: [EquipmentPrescription.Change] = []
        var unavailableImpact: [String: String] = [:]
        for index in plan.blocks.indices {
            let block = plan.blocks[index]
            let sourceID = block.movementSourceID ?? block.exerciseID
            guard let source = library.exercise(id: sourceID) else { continue }
            for mode in enabled {
                guard let selected = mode.selection(for: sourceID, in: profile),
                      let candidate = library.exercise(id: selected),
                      mode.matches(candidate, source: source), enabled.allSatisfy({ $0.accepts(candidate) }),
                      JointLoad.spots(for: candidate).isDisjoint(with: profile.soreSpots) else { continue }
                guard candidate.isAvailable(with: equipment) else {
                    if mode == .lowImpact { unavailableImpact[sourceID] = selected }
                    continue
                }
                guard selected != block.exerciseID else { break }
                adjusted.blocks[index].movementSourceID = sourceID
                adjusted.blocks[index].exerciseID = selected
                if let previous = library.exercise(id: block.exerciseID) {
                    adjusted.blocks[index].sets = block.sets.map { set in
                        var converted = SoreSpotSwap.convert(set, from: previous, to: candidate)
                        if !candidate.equipment.isDisjoint(with: [.spinBike, .airBike, .rower, .skiTrainer]),
                           converted.recovery.kind == .walk {
                            converted.recovery.kind = .rest
                        }
                        return converted
                    }
                }
                switch mode {
                case .lowImpact:
                    let change = LowImpact.Change(from: sourceID, to: selected)
                    if !impact.contains(change) { impact.append(change) }
                case .lowSpinalLoad:
                    let change = EquipmentPrescription.Change(from: sourceID, to: selected)
                    if !spinal.contains(change) { spinal.append(change) }
                }
                break
            }
        }
        if !impact.isEmpty || !spinal.isEmpty { adjusted.id = UUID() }
        return (adjusted, impact, spinal, unavailableImpact)
    }
}
