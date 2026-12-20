import Foundation

/// Credit is separate from minutes, sets, and volume. Positions always refer to the scheduled plan,
/// so attempts made on different devices can be combined without counting a position twice.
struct ProgramWorkoutCredit: Codable, Hashable, Sendable {
    var requiredSetCount: Int
    var creditedPositions: [WorkoutPosition]
    var adapted: Bool
    var attemptWasPartial: Bool
    var markedCompleteAt: Date?
}

enum ProgramSessionStatus: Equatable {
    case pending
    case partial
    case completed
    case completedAdapted
    case markedComplete

    var isComplete: Bool {
        switch self {
        case .pending, .partial: false
        case .completed, .completedAdapted, .markedComplete: true
        }
    }
}

/// Maps the exercises in this attempt back to the original prescription, including when a
/// continuation has fewer blocks or when a low-impact or indoor exercise replaces a movement.
struct ProgramWorkoutTargets: Codable, Hashable, Sendable {
    var requiredSetCount: Int
    var positionsByBlock: [[WorkoutPosition]]
    var waivedPositions: [WorkoutPosition] = []
    var adapted = false

    init(plan: WorkoutPlan) {
        requiredSetCount = plan.totalSets
        positionsByBlock = plan.blocks.enumerated().map { block, item in
            item.sets.indices.map { WorkoutPosition(block: block, set: $0) }
        }
    }

    /// Use when the user accepts a shorter prescription or an exercise is removed by an adaptation.
    mutating func omitBlocks(_ indices: [Int]) {
        for index in indices.sorted(by: >) {
            waivedPositions += positionsByBlock.remove(at: index)
        }
        adapted = adapted || !indices.isEmpty
    }

    func credit(for engine: WorkoutEngine, timedPrescription: WorkoutPlan? = nil,
                acceptedCappedPrescription: Bool = false) -> ProgramWorkoutCredit {
        if acceptedCappedPrescription {
            return ProgramWorkoutCredit(requiredSetCount: requiredSetCount,
                                        creditedPositions: positionsByBlock.flatMap { $0 } + waivedPositions,
                                        adapted: adapted, attemptWasPartial: false)
        }
        let completed = timedPrescription.map { WorkoutDurationSelection.completedPositions(in: engine, prescription: $0) }
            ?? Set(engine.log.filter { !$0.skipped }.map(\.position))
        var credited: [WorkoutPosition] = []
        var allPrescribedSetsDone = true
        for (block, positions) in positionsByBlock.enumerated() {
            for (set, original) in positions.enumerated() {
                if completed.contains(WorkoutPosition(block: block, set: set)) {
                    credited.append(original)
                } else {
                    allPrescribedSetsDone = false
                }
            }
        }
        // The reduced prescription is accepted only after its remaining work was done.
        if allPrescribedSetsDone { credited += waivedPositions }
        return ProgramWorkoutCredit(requiredSetCount: requiredSetCount, creditedPositions: credited,
                                    adapted: adapted, attemptWasPartial: !allPrescribedSetsDone)
    }
}

struct ProgramPrescription {
    var plan: WorkoutPlan
    var targets: ProgramWorkoutTargets

    init(plan original: WorkoutPlan, mappedTargets: ProgramWorkoutTargets? = nil,
         alreadyDone: Set<WorkoutPosition> = []) {
        plan = original
        let sourceTargets = mappedTargets ?? ProgramWorkoutTargets(plan: original)
        targets = sourceTargets
        guard !alreadyDone.isEmpty else { return }
        plan.blocks = []
        targets.positionsByBlock = []
        targets.waivedPositions.removeAll { alreadyDone.contains($0) }

        func sourcePosition(_ position: WorkoutPosition) -> WorkoutPosition {
            sourceTargets.positionsByBlock[position.block][position.set]
        }

        func append(block index: Int, positions: [WorkoutPosition], group: Int?) {
            guard !positions.isEmpty else { return }
            var block = original.blocks[index]
            block.sets = positions.map { original.blocks[index].sets[$0.set] }
            block.supersetGroup = group
            plan.blocks.append(block)
            targets.positionsByBlock.append(positions.map(sourcePosition))
        }

        var block = 0
        var group = 0
        while block < original.blocks.count {
            let range = original.blockRange(containing: block)
            let originalOrder = range.flatMap { index in
                original.blocks[index].sets.indices.map { WorkoutPosition(block: index, set: $0) }
            }
            let remaining = originalOrder.filter { !alreadyDone.contains(sourcePosition($0)) }
            if range.count == 1 || remaining.count == originalOrder.count {
                for index in range {
                    append(block: index, positions: remaining.filter { $0.block == index },
                           group: range.count > 1 ? group : nil)
                }
                group += 1
            } else {
                // A partial superset can have B1 pending after A1. Keep that order by
                // emitting each remaining round before moving to the next round.
                for round in Set(remaining.map(\.set)).sorted() {
                    let positions = remaining.filter { $0.set == round }
                    for position in positions {
                        append(block: position.block, positions: [position], group: positions.count > 1 ? group : nil)
                    }
                    group += 1
                }
            }
            block = range.upperBound
        }
    }
}
