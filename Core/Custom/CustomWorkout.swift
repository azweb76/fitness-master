import Foundation

/// One exercise in a workout the person built: sets of reps or a time, with rest after each set.
struct CustomItem: Codable, Hashable, Identifiable, Sendable {
    enum Goal: Codable, Hashable, Sendable {
        case reps(Int)
        case seconds(Int)
    }

    enum SupersetEffort: Codable, Hashable, Sendable {
        case any
        case rpe(Int)

        var rpe: Int? {
            if case .rpe(let value) = self, PlannedSet.rpeRange.contains(value) { return value }
            return nil
        }
    }

    var id: UUID = UUID()
    var exerciseID: String
    var sets: Int
    var goal: Goal
    var weight: Double?
    var restSeconds: Int
    /// Done back to back with the next exercise as a superset (optional so older saves decode).
    var supersetWithNext: Bool?
    /// Warm-up, main or cool-down (optional so older saves decode as main).
    var section: WorkoutSection?
    /// Targets by set index. Missing entries leave effort open.
    var targetRPEBySet: [Int: Int]?
    var supersetEffort: SupersetEffort?
    var targetHeartRateZone: Int?
    /// Watts to hold, on an Echo machine or an air bike.
    var wattTarget: WattTarget?
    var weightBySet: [Int: Double]?
    var repsBySet: [Int: Int]?

    var isSupersetWithNext: Bool { supersetWithNext ?? false }
    var resolvedSection: WorkoutSection { section ?? .main }

    static let setRange = 1...10
    static let repRange = 1...100
    static let secondsRange = 5...3600
    static let customDurationRange = 1...Int(Int32.max)
    static let restRange = 0...600

    /// Sensible starting values from the exercise: 3 × 10, or 3 × 30 s holds, its default rest.
    init(exercise: Exercise) {
        exerciseID = exercise.id
        sets = exercise.kind == .cardio ? 1 : 3
        switch (exercise.metric, exercise.kind) {
        case (.reps, _): goal = .reps(10)
        case (.duration, .cardio): goal = .seconds(10 * 60)
        case (.duration, _): goal = .seconds(30)
        }
        restSeconds = exercise.defaultRestSeconds
    }

    init(exerciseID: String, sets: Int, goal: Goal, weight: Double? = nil, restSeconds: Int,
         section: WorkoutSection? = nil) {
        self.section = section
        self.exerciseID = exerciseID
        self.sets = sets
        self.goal = goal
        self.weight = weight
        self.restSeconds = restSeconds
    }

    /// Values pulled into their allowed ranges.
    var clamped: CustomItem { clamped(setsIn: Self.setRange) }

    func clamped(setsIn setRange: ClosedRange<Int>) -> CustomItem {
        var item = self
        item.sets = sets.clamped(to: setRange)
        switch goal {
        case .reps(let n): item.goal = .reps(n.clamped(to: Self.repRange))
        case .seconds(let n): item.goal = .seconds(n.clamped(to: Self.customDurationRange))
        }
        item.restSeconds = restSeconds.clamped(to: Self.restRange)
        if let weight { item.weight = weight > 0 ? weight : nil }
        item.targetRPEBySet = targetRPEBySet?.filter { (0..<item.sets).contains($0.key) && PlannedSet.rpeRange.contains($0.value) }
        item.targetHeartRateZone = targetHeartRateZone.flatMap { HeartRateRange.zones.contains($0) ? $0 : nil }
        if WattTarget.machine(for: exerciseID) == nil { item.wattTarget = nil }
        item.weightBySet = weightBySet?.filter { item.sets > $0.key && $0.key >= 0 && (0...1000).contains($0.value) }
        item.repsBySet = target.prescribedReps == nil ? nil
            : repsBySet?.filter { item.sets > $0.key && $0.key >= 0 && Self.repRange.contains($0.value) }
        return item
    }

    var target: SetTarget {
        switch goal {
        case .reps(let n): return .reps(n)
        case .seconds(let n): return .duration(seconds: n)
        }
    }
}

/// A workout the person built from the exercise library. Runs in the same guided workout screen
/// and counts toward the daily goal and streak like any other workout.
struct CustomWorkout: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var name: String
    var items: [CustomItem]
    var updatedAt: Date = Date()
    var equipmentLocationID: String?
    var kind: SessionKind?
    var supersets: [CustomSuperset]?

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !items.isEmpty
    }

    /// Items in workout order: warm-up, main, cool-down, keeping their order within each.
    var orderedItems: [CustomItem] {
        WorkoutSection.ordered.flatMap { section in items.filter { $0.resolvedSection == section } }
    }

    /// Puts `items` in workout order.
    mutating func normalize() { items = orderedItems }

    mutating func clampItems() {
        let configured = configuredSupersetsByExercise
        items = items.map { item in
            item.clamped(setsIn: configured[item.id] == nil ? CustomItem.setRange : CustomSuperset.roundRange)
        }
    }

    /// The exercise a block of a scheduled copy came from. Falls back to the exercise itself when the copy has no
    /// link to it, or the link is out of date.
    func itemID(for block: PlannedBlock) -> UUID? {
        items.first { $0.id == block.customItemID }?.id ?? items.first { $0.exerciseID == block.exerciseID }?.id
    }

    /// A scheduled copy with each block linked to its exercise here. Link the copy before exercises are swapped for
    /// low impact, sore spots or equipment: the link survives the swap, and the swapped exercise isn't in this workout.
    func linking(_ plan: WorkoutPlan) -> WorkoutPlan {
        var linked = plan
        let ids = Set(items.map(\.id))
        var used = Set(plan.blocks.compactMap(\.customItemID)).intersection(ids)
        for index in plan.blocks.indices {
            let block = plan.blocks[index]
            if let id = block.customItemID, ids.contains(id) { continue }
            let exerciseID = block.movementSourceID ?? block.exerciseID
            let matches = items.filter { $0.exerciseID == exerciseID }
            let match = matches.first { !used.contains($0.id) } ?? matches.first
            linked.blocks[index].customItemID = match?.id
            if let match { used.insert(match.id) }
        }
        return linked
    }

    func items(in section: WorkoutSection) -> [CustomItem] {
        items.filter { $0.resolvedSection == section }
    }

    /// Superset group for each item: items linked with "superset with next" share a number.
    /// A superset never crosses from one section into the next.
    var supersetGroups: [Int?] {
        var groups: [Int?] = Array(repeating: nil, count: items.count)
        let configured = configuredSupersetsByExercise
        var next = 1
        var index = 0
        while index < items.count {
            var end = index
            while end < items.count - 1, items[end].resolvedSection == items[end + 1].resolvedSection {
                let first = configured[items[end].id]?.id
                let second = configured[items[end + 1].id]?.id
                guard first != nil ? first == second : second == nil && items[end].isSupersetWithNext else { break }
                end += 1
            }
            if end > index {
                for member in index...end { groups[member] = next }
                next += 1
            }
            index = end + 1
        }
        return groups
    }

    /// No rest after the very last set. In a superset, the rest after each round is the last exercise's rest.
    var plan: WorkoutPlan {
        var ordered = self
        ordered.normalize()
        let items = ordered.items
        let groups = ordered.supersetGroups
        let configured = ordered.configuredSupersetsByExercise
        let blocks = items.enumerated().map { index, raw -> PlannedBlock in
            var item = raw
            let group = configured[item.id]
            if let group {
                item.sets = group.rounds
                let followingGroupID = items.indices.contains(index + 1) ? configured[items[index + 1].id]?.id : nil
                item.restSeconds = followingGroupID == group.id ? 0 : group.restSeconds
            }
            item = item.clamped(setsIn: group == nil ? CustomItem.setRange : CustomSuperset.roundRange)
            var block = PlannedBlock.straightSets(item.exerciseID, count: item.sets, target: item.target,
                                                  weight: item.weight, recovery: .rest(item.restSeconds),
                                                  section: item.resolvedSection)
            block.supersetGroup = groups[index]
            block.unlimitedRounds = group?.unlimitedRounds
            block.customItemID = item.id
            let isCardio = ExerciseLibrary.bundled.exercise(id: item.exerciseID)?.kind == .cardio
            let supersetEffort = group != nil || block.supersetGroup != nil ? item.supersetEffort : nil
            if isCardio { block.heartRateTarget = item.targetHeartRateZone.map(PlannedBlock.HeartRateTarget.zone) }
            block.wattTarget = item.wattTarget
            for index in block.sets.indices {
                if isCardio {
                    if let supersetEffort {
                        block.sets[index].targetRPE = supersetEffort.rpe
                    } else {
                        block.sets[index].targetRPE = item.targetRPEBySet?[index]
                    }
                }
                block.sets[index].customSetIndex = index
                if let weight = item.weightBySet?[index] {
                    block.sets[index].weight = weight
                    block.sets[index].usesSetWeight = true
                }
                if let reps = item.repsBySet?[index] {
                    block.sets[index].target = .reps(reps)
                    block.sets[index].usesSetReps = true
                }
            }
            if index == items.count - 1, block.unlimitedRounds != true, !block.sets.isEmpty {
                block.sets[block.sets.count - 1].recovery = .none
            }
            return block
        }
        return WorkoutPlan(id: id, title: name.trimmingCharacters(in: .whitespacesAndNewlines), blocks: blocks)
    }
}

extension CustomWorkout {
    /// Weighted sets per muscle (main muscles a full set, helpers half), biggest first.
    func muscleSets(library: ExerciseLibrary = .bundled) -> [(muscle: Muscle, sets: Double)] {
        PlannedMuscleWorkload(workout: plan, library: library).ranked
    }

    /// Indices of the superset containing `index` (just `index` when it isn't in one).
    func supersetRange(containing index: Int) -> ClosedRange<Int> {
        let groups = supersetGroups
        guard items.indices.contains(index), let group = groups[index] else { return index...index }
        var start = index, end = index
        while start > 0, groups[start - 1] == group { start -= 1 }
        while end < items.count - 1, groups[end + 1] == group { end += 1 }
        return start...end
    }

    /// Rounds of a superset: every exercise in it does this many sets.
    func rounds(ofSupersetContaining index: Int) -> Int {
        supersetRange(containing: index).map { items[$0].sets }.max() ?? 1
    }

    mutating func setRounds(_ rounds: Int, ofSupersetContaining index: Int) {
        guard items.indices.contains(index) else { return }
        if let group = configuredSupersetsByExercise[items[index].id] {
            updateSuperset(group.id, rounds: rounds)
        } else {
            for member in supersetRange(containing: index) { items[member].sets = rounds }
        }
    }

    /// A copy with a new identity, for "Duplicate".
    func duplicated(name: String) -> CustomWorkout {
        var copy = self
        copy.id = UUID()
        copy.name = name
        let newIDs = Dictionary(items.map { ($0.id, UUID()) }, uniquingKeysWith: { first, _ in first })
        copy.items = items.map { original in
            var item = original
            item.id = newIDs[original.id] ?? UUID()
            return item
        }
        copy.supersets = supersets?.map {
            CustomSuperset(exerciseIDs: $0.exerciseIDs.compactMap { newIDs[$0] }, rounds: $0.rounds,
                           restSeconds: $0.restSeconds, unlimitedRounds: $0.unlimitedRounds)
        }
        copy.updatedAt = Date()
        return copy
    }
}

extension WorkoutSection {
    static let ordered: [WorkoutSection] = [.warmUp, .main, .coolDown]
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
