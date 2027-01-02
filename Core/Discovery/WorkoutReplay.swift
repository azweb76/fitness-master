import Foundation

struct WorkoutReplay: Codable, Hashable, Sendable {
    var plan: WorkoutPlan
    var source: WorkoutCatalogID?
    var units: UnitSystem?

    init(plan: WorkoutPlan, log: [LoggedSet], source: WorkoutCatalogID?, units: UnitSystem?) {
        self.plan = plan
        self.source = source
        self.units = units
        for set in log where !set.skipped {
            let position = set.position
            guard self.plan.blocks.indices.contains(position.block),
                  // A set done before its exercise was swapped says nothing about the new one.
                  self.plan.blocks[position.block].exerciseID == set.exerciseID,
                  self.plan.blocks[position.block].sets.indices.contains(position.set),
                  let result = set.result else { continue }
            if case .reps = self.plan.blocks[position.block].sets[position.set].target, let reps = result.reps, reps > 0 {
                self.plan.blocks[position.block].sets[position.set].target = .reps(reps)
            }
            if let weight = result.weight, weight.isFinite, weight >= 0 {
                self.plan.blocks[position.block].sets[position.set].weight = weight
            }
        }
    }

    mutating func applyCorrection(for logged: LoggedSet, repsChanged: Bool, weightChanged: Bool) {
        let position = logged.position
        guard plan.blocks.indices.contains(position.block),
              plan.blocks[position.block].exerciseID == logged.exerciseID,
              plan.blocks[position.block].sets.indices.contains(position.set) else { return }
        if repsChanged, case .reps = logged.target {
            if let reps = logged.result?.reps, reps > 0 {
                plan.blocks[position.block].sets[position.set].target = .reps(reps)
            } else {
                plan.blocks[position.block].sets[position.set].target = logged.target
            }
        }
        if weightChanged {
            plan.blocks[position.block].sets[position.set].weight = logged.result?.weight
        }
    }

    func plan(in currentUnits: UnitSystem) -> WorkoutPlan {
        var repeatPlan = plan
        for block in repeatPlan.blocks.indices {
            for set in repeatPlan.blocks[block].sets.indices {
                guard let weight = repeatPlan.blocks[block].sets[set].weight else { continue }
                if let units {
                    guard units != currentUnits else { continue }
                    let factor = units == .imperial ? 0.45359237 : 1 / 0.45359237
                    repeatPlan.blocks[block].sets[set].weight = (weight * factor * 10).rounded() / 10
                } else {
                    repeatPlan.blocks[block].sets[set].weight = nil
                }
            }
        }
        return repeatPlan
    }
}

struct RecentWorkout: Identifiable {
    let workout: CompletedWorkout
    let replay: WorkoutReplay
    let reconstructed: Bool

    var id: UUID { workout.id }

    init?(_ workout: CompletedWorkout) {
        guard workout.kind != .benchmark, let replay = workout.replay ?? Self.reconstruct(workout) else { return nil }
        self.workout = workout
        self.replay = replay
        reconstructed = workout.replay == nil
    }

    static func list(_ workouts: [CompletedWorkout], limit: Int = 20) -> [Self] {
        guard limit > 0 else { return [] }
        var sources = Set<WorkoutCatalogID>()
        var titles = Set<String>()
        var result: [Self] = []
        for workout in workouts.sorted(by: { $0.date > $1.date }) {
            guard let recent = Self(workout) else { continue }
            if let source = recent.replay.source, source.canFavorite {
                guard sources.insert(source).inserted else { continue }
            } else {
                guard titles.insert(workout.title.lowercased()).inserted else { continue }
            }
            result.append(recent)
            if result.count == limit { break }
        }
        return result
    }

    private static func reconstruct(_ workout: CompletedWorkout) -> WorkoutReplay? {
        let blocks = workout.log.compactMap { set -> PlannedBlock? in
            guard !set.skipped else { return nil }
            let target: SetTarget
            if let reps = set.result?.reps, reps > 0 { target = .reps(reps) }
            else if let duration = set.result?.durationSeconds, duration > 0 { target = .duration(seconds: duration) }
            else { return nil }
            return PlannedBlock(set.exerciseID, sets: [PlannedSet(target)])
        }
        guard !blocks.isEmpty else { return nil }
        return WorkoutReplay(plan: WorkoutPlan(id: workout.id, title: workout.title, blocks: blocks),
                             log: [], source: nil, units: nil)
    }
}
