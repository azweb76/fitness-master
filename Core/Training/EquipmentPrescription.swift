import Foundation

struct EquipmentPrescription {
    struct Change: Codable, Hashable, Sendable {
        let from: String
        let to: String?
    }

    var plan: WorkoutPlan
    var targets: ProgramWorkoutTargets?
    private(set) var canStart = false
    var changes: [Change] = []
    var soreSpotChanges: [SoreSpotSwap.Change]
    var lowImpactChanges: [LowImpact.Change]

    init(plan original: WorkoutPlan, targets: ProgramWorkoutTargets?, profile: TrainingProfile,
         equipment: Set<Equipment>, indoors: Bool = false, familiar: Set<String> = [],
         library: ExerciseLibrary = .bundled) {
        let source = indoors ? OutdoorCardio.indoorPlan(original, equipment: equipment) : original
        let low = profile.lowImpact ? LowImpact.adjust(source, library: library) : (source, [])
        let sore = SoreSpotSwap.adjust(low.0, avoiding: profile.soreSpots, equipment: equipment,
                                       library: library, lowImpact: profile.lowImpact, allowEmpty: true)
        plan = sore.plan
        self.targets = targets
        self.targets?.omitBlocks(sore.removedBlocks)
        soreSpotChanges = sore.changes
        lowImpactChanges = low.1

        var used = Set(plan.blocks.compactMap { block in
            library.exercise(id: block.exerciseID)?.isAvailable(with: equipment) == true ? block.exerciseID : nil
        })
        var removed: [Int] = []
        for index in plan.blocks.indices {
            let id = plan.blocks[index].exerciseID
            let exercise = library.exercise(id: id)
            guard exercise?.isAvailable(with: equipment) != true else { continue }
            if let exercise, let substitute = SoreSpotSwap.substitute(
                for: exercise, avoiding: profile.soreSpots, equipment: equipment, used: used,
                library: library, lowImpact: profile.lowImpact, familiar: familiar, sameMetric: original.interval != nil
            ) {
                plan.blocks[index].exerciseID = substitute.id
                plan.blocks[index].sets = plan.blocks[index].sets.map { SoreSpotSwap.convert($0, from: exercise, to: substitute) }
                used.insert(substitute.id)
                changes.append(Change(from: id, to: substitute.id))
            } else {
                removed.append(index)
                changes.append(Change(from: id, to: nil))
            }
        }
        for index in removed.reversed() { plan.blocks.remove(at: index) }
        self.targets?.omitBlocks(removed)
        canStart = plan.totalSets > 0 && (!original.blocks.contains { $0.section == .main && !$0.sets.isEmpty }
            || plan.blocks.contains { $0.section == .main && !$0.sets.isEmpty })
        if !changes.isEmpty { plan.id = UUID() }
        if indoors || !changes.isEmpty || !soreSpotChanges.isEmpty || !lowImpactChanges.isEmpty {
            self.targets?.adapted = true
        }
    }
}
