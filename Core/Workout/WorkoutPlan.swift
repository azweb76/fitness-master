import Foundation

/// What one set asks for.
enum SetTarget: Codable, Hashable, Sendable {
    case reps(Int)
    case duration(seconds: Int)
    /// As many reps as possible (benchmark max push-ups).
    case maxReps
    /// Hold or go as long as possible (benchmark plank).
    case maxDuration
    /// As many reps as possible inside a time cap (squats in 60 s).
    case repsInTime(seconds: Int)

    var prescribedReps: Int? {
        guard case .reps(let count) = self else { return nil }
        return count
    }

    /// Timed targets end themselves when the clock runs out.
    var timeLimitSeconds: Int? {
        switch self {
        case .duration(let seconds), .repsInTime(let seconds): return seconds
        case .reps, .maxReps, .maxDuration: return nil
        }
    }
}

/// Recovery after a set: standing rest, or an easy walk between run intervals.
struct Recovery: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Hashable, Sendable { case rest, walk }

    var seconds: Int
    var kind: Kind = .rest

    static let none = Recovery(seconds: 0)
    static func rest(_ seconds: Int) -> Recovery { Recovery(seconds: seconds, kind: .rest) }
    static func walk(_ seconds: Int) -> Recovery { Recovery(seconds: seconds, kind: .walk) }
}

struct PlannedSet: Codable, Hashable, Sendable {
    var target: SetTarget
    /// Suggested load in the user's unit, for weighted exercises.
    var weight: Double?
    var recovery: Recovery
    /// EMOM: the set and the rest after it fill this many seconds together (finish early, rest longer).
    var windowSeconds: Int?
    /// Planned effort on a 1–10 scale, independent of what the person logs afterward.
    var targetRPE: Int?
    var customSetIndex: Int?
    var usesSetWeight: Bool?
    var usesSetReps: Bool?

    static let rpeRange = 1...10

    init(_ target: SetTarget, weight: Double? = nil, recovery: Recovery = .none) {
        self.target = target
        self.weight = weight
        self.recovery = recovery
    }
}

enum WorkoutSection: String, Codable, Hashable, Sendable {
    case warmUp, main, coolDown
}

/// One exercise with its sets, in order.
struct PlannedBlock: Codable, Hashable, Sendable {
    enum HeartRateTarget: Codable, Hashable, Sendable {
        case off
        case zone(Int)
    }

    var exerciseID: String
    /// The movement before a stored plan applied its default exercise substitutions.
    var movementSourceID: String?
    var section: WorkoutSection
    var sets: [PlannedSet]
    /// Neighbouring blocks with the same group form a superset: one set of each, back to back,
    /// then the rest of the round's last set. nil = a normal block.
    var supersetGroup: Int?
    /// Repeat the group until the person finishes it.
    var unlimitedRounds: Bool?
    /// A class station this block belongs to ("Cardio 1", "Floor 2", "Finisher"), shown in place of the section.
    var label: String?
    /// Nil inherits the workout's target for main cardio blocks.
    var heartRateTarget: HeartRateTarget?
    /// Watts to hold on a machine that reports them. Read it with `activeWattTarget`.
    var wattTarget: WattTarget?
    var customItemID: UUID?

    init(_ exerciseID: String, section: WorkoutSection = .main, sets: [PlannedSet]) {
        self.exerciseID = exerciseID
        self.section = section
        self.sets = sets
    }

    /// `count` identical sets with the same recovery after each.
    static func straightSets(
        _ exerciseID: String, count: Int, target: SetTarget, weight: Double? = nil,
        recovery: Recovery, section: WorkoutSection = .main
    ) -> PlannedBlock {
        PlannedBlock(exerciseID, section: section,
                     sets: Array(repeating: PlannedSet(target, weight: weight, recovery: recovery), count: max(count, 0)))
    }
}

struct WorkoutPlan: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var title: String
    var blocks: [PlannedBlock]
    /// EMOM, AMRAP or Tabata; nil for an ordinary workout.
    var interval: IntervalSpec?
    /// Heart-rate zone to stay in during the main part (2 for a Zone 2 workout); nil for none.
    var targetZone: Int?

    func heartRateZone(at blockIndex: Int, library: ExerciseLibrary = .bundled) -> Int? {
        guard blocks.indices.contains(blockIndex) else { return nil }
        let block = blocks[blockIndex]
        guard library.exercise(id: block.exerciseID)?.kind == .cardio else { return nil }
        switch block.heartRateTarget {
        case .off: return nil
        case .zone(let zone): return HeartRateRange.zones.contains(zone) ? zone : nil
        case nil: return block.section == .main ? targetZone.flatMap {
            HeartRateRange.zones.contains($0) ? $0 : nil
        } : nil
        }
    }

    var totalSets: Int { blocks.reduce(0) { $0 + $1.sets.count } }
    var hasUnlimitedRounds: Bool { blocks.contains { $0.unlimitedRounds == true } }

    /// The order sets are done in. Normal blocks run all their sets in turn; a superset alternates
    /// between its exercises round by round (A1 B1, A2 B2, …), skipping exercises that ran out of sets.
    var setOrder: [WorkoutPosition] {
        var order: [WorkoutPosition] = []
        var index = 0
        while index < blocks.count {
            var end = index + 1
            if let group = blocks[index].supersetGroup {
                while end < blocks.count, blocks[end].supersetGroup == group { end += 1 }
            }
            let rounds = blocks[index..<end].map(\.sets.count).max() ?? 0
            if end - index == 1 {
                order += (0..<blocks[index].sets.count).map { WorkoutPosition(block: index, set: $0) }
            } else {
                for round in 0..<rounds {
                    for block in index..<end where round < blocks[block].sets.count {
                        order.append(WorkoutPosition(block: block, set: round))
                    }
                }
            }
            index = end
        }
        return order
    }

    /// The blocks of the superset containing `block`, or just that block.
    func blockRange(containing block: Int) -> Range<Int> {
        guard blocks.indices.contains(block) else { return block..<block }
        guard let group = blocks[block].supersetGroup else { return block..<(block + 1) }
        var start = block, end = block + 1
        while start > 0, blocks[start - 1].supersetGroup == group { start -= 1 }
        while end < blocks.count, blocks[end].supersetGroup == group { end += 1 }
        return start..<end
    }

    /// True when `next` follows `position` inside the same superset round (no rest between them).
    func isSupersetContinuation(from position: WorkoutPosition, to next: WorkoutPosition) -> Bool {
        guard let group = blocks[position.block].supersetGroup,
              blocks[next.block].supersetGroup == group,
              next.block > position.block, next.set == position.set else { return false }
        return (position.block..<next.block).allSatisfy { blocks[$0].supersetGroup == group }
            && (position.block...next.block).allSatisfy { blocks[$0].supersetGroup == group }
    }

    /// The other exercises in a block's superset, in order (empty for a normal block).
    func supersetPartners(of blockIndex: Int) -> [Int] {
        guard let group = blocks[blockIndex].supersetGroup else { return [] }
        var start = blockIndex, end = blockIndex
        while start > 0, blocks[start - 1].supersetGroup == group { start -= 1 }
        while end + 1 < blocks.count, blocks[end + 1].supersetGroup == group { end += 1 }
        return (start...end).filter { $0 != blockIndex }
    }
}
