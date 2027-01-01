import Foundation

/// Exercise selection preference based on the catalog's movement and setup.
enum LowSpinalLoad {
    private static let alternatives: [String: [String]] = [
        "barbell-deadlift": ["glute-bridge"],
        "sumo-deadlift": ["glute-bridge"],
        "barbell-rdl": ["glute-bridge"],
        "db-rdl": ["glute-bridge"],
        "db-single-leg-rdl": ["single-leg-glute-bridge"],
        "kb-deadlift": ["glute-bridge"],
        "kb-swing": ["glute-bridge"],
        "good-morning": ["glute-bridge"],
        "barbell-back-squat": ["air-squat"],
        "barbell-front-squat": ["air-squat"],
        "goblet-squat": ["air-squat"],
        "kb-goblet-squat": ["air-squat"],
        "db-sumo-squat": ["air-squat"],
        "db-thruster": ["air-squat"],
        "leg-press": ["leg-extension", "air-squat"],
        "barbell-reverse-lunge": ["reverse-lunge"],
        "db-walking-lunge": ["reverse-lunge"],
        "db-split-squat": ["reverse-lunge"],
        "db-bulgarian-split-squat": ["reverse-lunge"],
        "db-step-up": ["step-up", "reverse-lunge"],
        "db-calf-raise": ["squat-calf-raise"],
        "machine-calf-raise": ["squat-calf-raise"],
        "db-shoulder-press": ["machine-shoulder-press", "db-floor-press", "incline-push-up"],
        "db-arnold-press": ["machine-shoulder-press", "db-floor-press", "incline-push-up"],
        "barbell-overhead-press": ["machine-shoulder-press", "db-floor-press", "incline-push-up"],
        "kb-clean-press": ["db-floor-press", "incline-push-up"],
        "kb-turkish-get-up": ["dead-bug"],
        "kb-halo": ["db-floor-press", "incline-push-up"],
        "db-farmers-carry": ["side-plank", "dead-bug"],
        "kb-suitcase-carry": ["side-plank", "dead-bug"],
        "barbell-row": ["seated-cable-row", "db-row", "inverted-row"],
        "db-bent-over-row": ["db-row", "seated-cable-row", "inverted-row"],
        "db-rear-delt-fly": ["db-row", "seated-cable-row"],
        "db-russian-twist": ["dead-bug"],
        "smith-squat": ["leg-extension", "air-squat"],
        "hack-squat": ["leg-extension", "air-squat"],
        "banded-back-squat": ["leg-extension", "air-squat"],
        "landmine-squat": ["air-squat"],
        "smith-rdl": ["cable-kickback", "glute-bridge"],
        "rack-pull": ["cable-kickback", "glute-bridge"],
        "smith-split-squat": ["reverse-lunge"],
        "smith-calf-raise": ["squat-calf-raise"],
        "smith-shoulder-press": ["seated-cable-shoulder-press", "machine-shoulder-press", "db-floor-press", "incline-push-up"],
        "jammer-press": ["cable-chest-press", "db-floor-press", "incline-push-up"],
        "smith-row": ["seated-cable-row", "db-row", "inverted-row"],
        "landmine-row": ["seated-cable-row", "db-row", "inverted-row"],
        "jammer-row": ["seated-cable-row", "db-row", "inverted-row"],
        "landmine-rotation": ["cable-pallof-press", "dead-bug"],
    ]

    static func isHigherLoad(_ exerciseID: String) -> Bool { alternatives[exerciseID] != nil }

    static func adjust(_ plan: WorkoutPlan, profile: TrainingProfile, equipment: Set<Equipment>,
                       library: ExerciseLibrary, familiar: Set<String> = [])
        -> (plan: WorkoutPlan, changes: [EquipmentPrescription.Change], removedBlocks: [Int]) {
        guard profile.lowSpinalLoad else { return (plan, [], []) }
        var adjusted = plan
        var changes: [EquipmentPrescription.Change] = []
        var removed: [Int] = []
        var used = Set(plan.blocks.map(\.exerciseID))
        for index in adjusted.blocks.indices {
            let id = adjusted.blocks[index].exerciseID
            guard let preferred = alternatives[id] else { continue }
            let exercise = library.exercise(id: id)
            let candidates = preferred.compactMap { library.exercise(id: $0) }.filter { candidate in
                candidate.isAvailable(with: equipment)
                    && JointLoad.spots(for: candidate).isDisjoint(with: profile.soreSpots)
                    && (!profile.lowImpact || !LowImpact.isHighImpact(candidate.id))
                    && (plan.interval == nil || candidate.metric == exercise?.metric)
            }
            let substitute = (plan.interval == nil ? candidates.first { !used.contains($0.id) } : nil)
                ?? candidates.first ?? exercise.flatMap {
                SoreSpotSwap.substitute(for: $0, avoiding: profile.soreSpots, equipment: equipment,
                                        used: used, library: library, lowImpact: profile.lowImpact, lowSpinalLoad: true,
                                        familiar: familiar, sameMetric: plan.interval != nil)
            }
            let change = EquipmentPrescription.Change(from: id, to: substitute?.id)
            if !changes.contains(change) { changes.append(change) }
            if let exercise, let substitute {
                adjusted.blocks[index].movementSourceID = adjusted.blocks[index].movementSourceID ?? id
                adjusted.blocks[index].exerciseID = substitute.id
                adjusted.blocks[index].sets = adjusted.blocks[index].sets.map {
                    SoreSpotSwap.convert($0, from: exercise, to: substitute)
                }
                used.insert(substitute.id)
            } else {
                removed.append(index)
            }
        }
        adjusted.removeAdaptedBlocks(removed)
        if !changes.isEmpty { adjusted.id = UUID() }
        return (adjusted, changes, removed)
    }
}

extension WorkoutPlan {
    mutating func removeAdaptedBlocks(_ indices: [Int]) {
        guard !indices.isEmpty else { return }
        if let roundSize = interval?.roundSize {
            let removed = Set(indices)
            let round = setOrder.filter { blocks[$0.block].section == .main }.prefix(roundSize)
            let removedSlots = round.filter { removed.contains($0.block) }.count
            interval?.roundSize = max(1, roundSize - removedSlots)
        }
        for index in indices.reversed() { blocks.remove(at: index) }
    }
}
