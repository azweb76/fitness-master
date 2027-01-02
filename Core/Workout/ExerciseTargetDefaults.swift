import Foundation

struct ExerciseTargetDefaults: Codable, Hashable, Sendable {
    var reps: Int?
    var weightInKilograms: Double?
    /// For an Echo machine or an air bike.
    var wattTarget: WattTarget?

    func weight(in units: UnitSystem) -> Double? {
        weightInKilograms.map { units == .metric ? $0 : $0 / 0.45359237 }
    }

    mutating func setWeight(_ value: Double, in units: UnitSystem) {
        weightInKilograms = units == .metric ? value : value * 0.45359237
    }

    /// The first step sets the starting value as it is, so nothing is skipped over. Later steps change it.
    mutating func stepReps(by step: Int, startingAt start: Int) {
        reps = (reps.map { $0 + step } ?? start).clamped(to: CustomItem.repRange)
    }

    mutating func stepWeight(by step: Double, startingAt start: Double, in units: UnitSystem) {
        setWeight((weight(in: units).map { $0 + step } ?? start).clamped(to: 0...1000), in: units)
    }
}

struct WorkoutTargetChange: Codable, Hashable, Identifiable, Sendable {
    let id: WorkoutPosition
    let exerciseID: String
    let itemID: UUID?
    let setIndex: Int?
    let previousReps: Int?
    var reps: Int?
    let previousWeight: Double?
    var weight: Double?

    static func changes(in engine: WorkoutEngine, library: ExerciseLibrary = .bundled) -> [Self] {
        engine.log.compactMap { logged in
            guard !logged.skipped, let result = logged.result,
                  engine.plan.blocks.indices.contains(logged.position.block) else { return nil }
            let block = engine.plan.blocks[logged.position.block]
            guard block.sets.indices.contains(logged.position.set) else { return nil }
            let set = block.sets[logged.position.set]
            let previousReps = set.target.prescribedReps
            let reps = result.reps.flatMap {
                previousReps != nil && $0 != previousReps && CustomItem.repRange.contains($0) ? $0 : nil
            }
            let weight = result.weight.flatMap { value -> Double? in
                guard library.exercise(id: logged.exerciseID)?.isWeighted == true,
                      (0...1000).contains(value),
                      set.weight.map({ abs($0 - value) > 0.01 }) ?? true else { return nil }
                return value
            }
            guard reps != nil || weight != nil else { return nil }
            return Self(id: logged.position, exerciseID: logged.exerciseID, itemID: block.customItemID,
                        setIndex: set.customSetIndex, previousReps: previousReps, reps: reps,
                        previousWeight: set.weight, weight: weight)
        }
    }

    func itemIndex(in workout: CustomWorkout) -> Int? {
        guard let itemID, let setIndex,
              let index = workout.items.firstIndex(where: { $0.id == itemID && $0.exerciseID == exerciseID }),
              (0..<workout.items[index].sets).contains(setIndex) else { return nil }
        return index
    }
}

extension WorkoutPlan {
    /// An explicit target for a set in a saved workout takes precedence over an exercise default.
    func applyingExerciseDefaults(_ profile: TrainingProfile, library: ExerciseLibrary = .bundled) -> Self {
        guard !profile.exerciseTargetDefaults.isEmpty else { return self }
        var plan = self
        for blockIndex in plan.blocks.indices {
            let exerciseID = plan.blocks[blockIndex].exerciseID
            guard let defaults = profile.exerciseTargetDefaults[exerciseID] else { continue }
            if plan.blocks[blockIndex].wattTarget == nil, WattTarget.machine(for: exerciseID) != nil {
                plan.blocks[blockIndex].wattTarget = defaults.wattTarget
            }
            let weighted = library.exercise(id: exerciseID)?.isWeighted == true
            for setIndex in plan.blocks[blockIndex].sets.indices {
                var set = plan.blocks[blockIndex].sets[setIndex]
                if set.usesSetReps != true, set.target.prescribedReps != nil,
                   let reps = defaults.reps, CustomItem.repRange.contains(reps) {
                    set.target = .reps(reps)
                }
                if weighted, set.usesSetWeight != true, let weight = defaults.weight(in: profile.units),
                   (0...1000).contains(weight) {
                    set.weight = weight
                    set.usesSetWeight = true
                }
                plan.blocks[blockIndex].sets[setIndex] = set
            }
        }
        return plan
    }
}
