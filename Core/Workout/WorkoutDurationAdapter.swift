import Foundation

struct WorkoutDurationSelection: Codable, Hashable, Sendable {
    enum Reason: String, Codable, Hashable, Sendable {
        case fullFits, strength, cardio, intervals

        var isShortened: Bool { self != .fullFits }
    }

    let originalPlanID: UUID
    let originalSeconds: Int
    let selectedMinutes: Int
    let reason: Reason

    func record(for engine: WorkoutEngine, prescription: WorkoutPlan) -> WorkoutDurationRecord {
        let completed: Bool
        if let cap = prescription.interval?.capSeconds, let summary = engine.summary {
            completed = summary.activeSeconds >= cap && !summary.endedEarly && summary.skippedSets == 0
        } else {
            completed = Set(prescription.setOrder).isSubset(of: Self.completedPositions(in: engine, prescription: prescription))
        }
        return WorkoutDurationRecord(selection: self, completion: completed ? .completed : .partial)
    }

    static func completedPositions(in engine: WorkoutEngine, prescription: WorkoutPlan) -> Set<WorkoutPosition> {
        Set(engine.log.compactMap { entry in
            guard !entry.skipped else { return nil }
            let position = entry.position
            if prescription.blocks.indices.contains(position.block),
               prescription.blocks[position.block].sets.indices.contains(position.set),
               case .duration(let target) = prescription.blocks[position.block].sets[position.set].target,
               (entry.result?.durationSeconds ?? 0) < target { return nil }
            return position
        })
    }
}

struct WorkoutDurationRecord: Codable, Hashable, Sendable {
    enum Completion: String, Codable, Hashable, Sendable { case completed, partial }
    let selection: WorkoutDurationSelection
    let completion: Completion
}

struct WorkoutDurationOption {
    let plan: WorkoutPlan
    let selection: WorkoutDurationSelection
    /// Each retained set's original index, in the same block/position order as the preview.
    let sourcePositions: [[WorkoutPosition]]

    func applying(to original: ProgramWorkoutTargets) -> ProgramWorkoutTargets {
        guard selection.reason.isShortened else { return original }
        let retained = Set(sourcePositions.flatMap { $0 })
        var mapped = original
        mapped.adapted = true
        for (block, positions) in original.positionsByBlock.enumerated() {
            for (set, position) in positions.enumerated() where !retained.contains(WorkoutPosition(block: block, set: set)) {
                mapped.waivedPositions.append(position)
            }
        }
        mapped.positionsByBlock = sourcePositions.map { positions in
            positions.map { original.positionsByBlock[$0.block][$0.set] }
        }
        return mapped
    }
}

enum WorkoutDurationAdapter {
    static let minutes = [5, 10, 15, 20, 30]

    static func option(for original: WorkoutPlan, minutes selected: Int,
                       library: ExerciseLibrary = .bundled) -> WorkoutDurationOption? {
        guard minutes.contains(selected), original.totalSets > 0,
              original.setOrder.allSatisfy({ position in
                  switch original.blocks[position.block].sets[position.set].target {
                  case .reps, .duration: true
                  case .maxReps, .maxDuration, .repsInTime: false
                  }
              }) else { return nil }
        let budget = TimeInterval(selected * 60)
        let originalSeconds = WorkoutEstimate.seconds(for: original)
        let main = original.blocks.indices.filter { original.blocks[$0].section == .main }
        var draft = Draft(original)
        let reason: WorkoutDurationSelection.Reason
        if originalSeconds <= budget {
            reason = .fullFits
        } else if let interval = original.interval {
            guard shortenIntervals(&draft, interval: interval, budget: budget) else { return nil }
            reason = .intervals
        } else if !main.isEmpty && main.allSatisfy({ index in
            let block = original.blocks[index]
            return library.exercise(id: block.exerciseID)?.kind == .cardio &&
                block.supersetGroup == nil && block.sets.allSatisfy {
                    if case .duration = $0.target { true } else { false }
                }
        }) {
            guard shortenCardio(&draft, main: main, budget: budget) else { return nil }
            reason = .cardio
        } else {
            guard shortenStrength(&draft, main: Set(main), budget: budget, library: library) else { return nil }
            reason = .strength
        }

        let output = draft.render()
        return WorkoutDurationOption(
            plan: reason == .fullFits ? original : output.plan,
            selection: WorkoutDurationSelection(originalPlanID: original.id, originalSeconds: Int(ceil(originalSeconds)),
                                                selectedMinutes: selected, reason: reason),
            sourcePositions: output.positions)
    }

    private struct Draft {
        let original: WorkoutPlan
        var counts: [Int]
        var durations: [WorkoutPosition: Int] = [:]
        var cap: Int?
        let groups: [Range<Int>]

        init(_ original: WorkoutPlan) {
            self.original = original
            counts = original.blocks.map { $0.sets.count }
            var groups: [Range<Int>] = []
            var index = 0
            while index < original.blocks.count {
                let group = original.blockRange(containing: index)
                groups.append(group)
                index = group.upperBound
            }
            self.groups = groups
        }

        var estimate: TimeInterval { WorkoutEstimate.seconds(for: render().plan) }

        func render() -> (plan: WorkoutPlan, positions: [[WorkoutPosition]]) {
            var result = original
            if let cap {
                result.interval?.capSeconds = cap
                return (result, original.blocks.enumerated().map { index, block in
                    block.sets.indices.map { WorkoutPosition(block: index, set: $0) }
                })
            }
            result.blocks = []
            var positions: [[WorkoutPosition]] = []
            for (groupID, group) in groups.enumerated() {
                let retained = group.filter { counts[$0] > 0 }
                for index in retained {
                    var block = original.blocks[index]
                    block.sets = Array(block.sets.prefix(counts[index]))
                    block.supersetGroup = retained.count > 1 ? groupID : nil
                    let source = block.sets.indices.map { WorkoutPosition(block: index, set: $0) }
                    for position in source {
                        if let seconds = durations[position] { block.sets[position.set].target = .duration(seconds: seconds) }
                    }
                    positions.append(source)
                    result.blocks.append(block)
                }
            }
            if result.interval?.format == .tabata, let block = result.blocks.indices.last,
               let set = result.blocks[block].sets.indices.last {
                result.blocks[block].sets[set].recovery = .none
            }
            return (result, positions)
        }
    }

    private static func shortenStrength(_ draft: inout Draft, main: Set<Int>, budget: TimeInterval,
                                        library: ExerciseLibrary) -> Bool {
        let groups = draft.groups.filter { $0.allSatisfy { main.contains($0) } }
        guard !groups.isEmpty else { return false }
        var patterns = Set<MovementPattern>()
        var accessory: [Range<Int>] = []
        var essential: [Range<Int>] = []
        for group in groups {
            let known = group.compactMap { library.exercise(id: draft.original.blocks[$0].exerciseID)?.pattern }
            if known.count == group.count && known.allSatisfy({ patterns.contains($0) }) { accessory.append(group) }
            else { essential.append(group) }
            patterns.formUnion(known)
        }

        func removeRounds(_ draft: inout Draft, groups: [Range<Int>]) {
            for group in groups.reversed() {
                while draft.estimate > budget {
                    guard let rounds = group.map({ draft.counts[$0] }).max(), rounds > 1 else { break }
                    for index in group where draft.counts[index] == rounds { draft.counts[index] -= 1 }
                }
            }
        }
        removeRounds(&draft, groups: accessory)
        for group in accessory.reversed() where draft.estimate > budget {
            for index in group { draft.counts[index] = 0 }
        }
        removeRounds(&draft, groups: essential)
        return draft.estimate <= budget
    }

    private static func shortenCardio(_ draft: inout Draft, main: [Int], budget: TimeInterval) -> Bool {
        let minimum = draft.original.targetZone == nil ? 60 : 300
        var headroom: [WorkoutPosition: Int] = [:]
        for index in main {
            for (offset, set) in draft.original.blocks[index].sets.enumerated() {
                guard case .duration(let seconds) = set.target else { continue }
                let position = WorkoutPosition(block: index, set: offset)
                let shortest = min(seconds, minimum)
                draft.durations[position] = shortest
                headroom[position] = seconds - shortest
            }
        }

        while draft.estimate > budget {
            guard let index = main.max(by: { draft.counts[$0] < draft.counts[$1] }),
                  draft.counts[index] > 1 else { return false }
            draft.counts[index] -= 1
        }

        let remaining = Int(budget - draft.estimate)
        let positions = draft.original.setOrder.filter { main.contains($0.block) && $0.set < draft.counts[$0.block] }
        let capacity = positions.reduce(0) { $0 + (headroom[$1] ?? 0) }
        if capacity > 0 {
            for position in positions {
                let extra = (headroom[position] ?? 0) * min(remaining, capacity) / capacity
                draft.durations[position, default: 0] += extra
            }
        }
        return draft.estimate <= budget
    }

    private static func shortenIntervals(_ draft: inout Draft, interval: IntervalSpec, budget: TimeInterval) -> Bool {
        let original = draft.original
        let order = original.setOrder
        if interval.format == .amrap {
            // Keep the whole circuit and change its time cap. A partial final round still scores normally.
            let round = order.prefix(interval.roundSize ?? original.blocks.count)
            let oneRound = round.reduce(0) { total, position in
                total + WorkoutEstimate.workSeconds(for: original.blocks[position.block].sets[position.set].target)
            }
            guard budget >= max(oneRound, Double(IntervalWorkouts.minuteRange.lowerBound * 60)) else { return false }
            draft.cap = Int(budget)
            return true
        }

        let slotCount = interval.roundSize ?? inferredCycle(in: original)
        guard slotCount > 0 else { return false }
        let minimum = interval.format == .emom ? IntervalWorkouts.minuteRange.lowerBound : IntervalWorkouts.tabataRoundRange.lowerBound
        var count = order.count / slotCount * slotCount
        while count >= minimum {
            draft.counts = Array(repeating: 0, count: original.blocks.count)
            for position in order.prefix(count) { draft.counts[position.block] += 1 }
            if draft.estimate <= budget { return true }
            count -= slotCount
        }
        return false
    }

    private static func inferredCycle(in plan: WorkoutPlan) -> Int {
        let order = plan.setOrder
        func matches(_ first: WorkoutPosition, _ second: WorkoutPosition) -> Bool {
            let a = plan.blocks[first.block], b = plan.blocks[second.block]
            return a.exerciseID == b.exerciseID && a.sets[first.set].target == b.sets[second.set].target
        }
        return (1...order.count).first { length in
            order.indices.dropFirst(length).allSatisfy { matches(order[$0], order[$0 % length]) }
        } ?? order.count
    }
}
