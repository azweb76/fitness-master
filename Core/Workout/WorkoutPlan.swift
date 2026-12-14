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
    var exerciseID: String
    var section: WorkoutSection
    var sets: [PlannedSet]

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

    var totalSets: Int { blocks.reduce(0) { $0 + $1.sets.count } }
}
