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
    var spinalLoadChanges: [Change]
    var lowImpactChanges: [LowImpact.Change]

    init(plan original: WorkoutPlan, targets: ProgramWorkoutTargets?, profile: TrainingProfile,
         equipment: Set<Equipment>, indoors: Bool = false, familiar: Set<String> = [],
         library: ExerciseLibrary = .bundled) {
        if original.blocks.contains(where: { block in
            guard let machine = RogueEchoMachine.forExercise(block.exerciseID) else { return false }
            return !equipment.contains(machine.equipment)
        }) {
            plan = original
            self.targets = targets
            soreSpotChanges = []
            spinalLoadChanges = []
            lowImpactChanges = []
            return
        }
        let restored = original.restoringOriginalMovements(library: library)
        let preferred = ExerciseReplacementMode.applySaved(to: restored, profile: profile, equipment: equipment,
                                                           library: library)
        let source = indoors ? OutdoorCardio.indoorPlan(preferred.plan, equipment: equipment) : preferred.plan
        let low = profile.lowImpact ? LowImpact.adjust(source, library: library,
            unavailablePreferences: preferred.unavailableLowImpactPreferences) : (source, [])
        let spinal = LowSpinalLoad.adjust(low.0, profile: profile, equipment: equipment,
                                         library: library, familiar: familiar)
        let sore = SoreSpotSwap.adjust(spinal.plan, avoiding: profile.soreSpots, equipment: equipment,
                                       library: library, lowImpact: profile.lowImpact, lowSpinalLoad: profile.lowSpinalLoad,
                                       allowEmpty: true)
        plan = sore.plan
        self.targets = targets
        self.targets?.omitBlocks(spinal.removedBlocks)
        self.targets?.omitBlocks(sore.removedBlocks)
        spinalLoadChanges = preferred.spinalLoad + spinal.changes
        soreSpotChanges = sore.changes
        lowImpactChanges = preferred.lowImpact + low.1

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
                library: library, lowImpact: profile.lowImpact, lowSpinalLoad: profile.lowSpinalLoad,
                familiar: familiar, sameMetric: original.interval != nil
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
        plan.removeAdaptedBlocks(removed)
        self.targets?.omitBlocks(removed)
        let originalMainSets = original.blocks.filter { $0.section == .main }.reduce(0) { $0 + $1.sets.count }
        let remainingMainSets = plan.blocks.filter { $0.section == .main }.reduce(0) { $0 + $1.sets.count }
        // Fixed-window workouts need a replacement for every work slot.
        let fixedWindows = original.interval?.format == .emom || original.interval?.format == .tabata
        canStart = plan.totalSets > 0 && (originalMainSets == 0 || remainingMainSets > 0)
            && (!fixedWindows || remainingMainSets == originalMainSets)
        if !changes.isEmpty { plan.id = UUID() }
        if indoors || !changes.isEmpty || !soreSpotChanges.isEmpty || !lowImpactChanges.isEmpty || !spinalLoadChanges.isEmpty {
            self.targets?.adapted = true
        }
    }
}
