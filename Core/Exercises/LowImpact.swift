import Foundation

/// Low impact only: no jumping or running. Jumps, hops and runs are swapped for moves that keep a foot
/// on the floor (step jacks, a high-knee march, step-back burpees, squat to calf raise, brisk walking).
/// Sets, times and rests stay the same.
enum LowImpact {
    static let stepJacks = "step-jacks"
    static let march = "high-knee-march"
    static let stepBackBurpee = "step-back-burpee"
    static let squatCalfRaise = "squat-calf-raise"

    /// Each high-impact exercise and its low-impact stand-in.
    static let alternatives: [String: String] = [
        "jumping-jacks": stepJacks,
        "jump-rope": stepJacks,
        "high-knees": march,
        OutdoorCardio.jogInPlace: march,
        "burpee": stepBackBurpee,
        "jump-squat": squatCalfRaise,
        ExerciseLibrary.ID.easyRun: ExerciseLibrary.ID.briskWalk,
    ]

    static func isHighImpact(_ exerciseID: String) -> Bool { alternatives[exerciseID] != nil }

    /// The low-impact version of an exercise, or the exercise itself when it's already low impact.
    static func alternative(for exerciseID: String) -> String { alternatives[exerciseID] ?? exerciseID }

    struct Change: Codable, Hashable, Identifiable, Sendable {
        var id: String { from }
        var from: String
        var to: String
    }

    /// The plan with every high-impact exercise swapped for its low-impact stand-in, and what changed.
    /// The 12-minute run/walk test is left alone: it's a test, and walking it is already allowed.
    static func adjust(_ plan: WorkoutPlan, library: ExerciseLibrary = .bundled) -> (plan: WorkoutPlan, changes: [Change]) {
        var adjusted = plan
        var changes: [Change] = []
        for index in adjusted.blocks.indices {
            let id = adjusted.blocks[index].exerciseID
            guard let to = alternatives[id] else { continue }
            if let old = library.exercise(id: id), let new = library.exercise(id: to) {
                adjusted.blocks[index].sets = adjusted.blocks[index].sets.map { SoreSpotSwap.convert($0, from: old, to: new) }
            }
            adjusted.blocks[index].exerciseID = to
            if !changes.contains(where: { $0.from == id }) { changes.append(Change(from: id, to: to)) }
        }
        if !changes.isEmpty { adjusted.id = UUID() }
        return (adjusted, changes)
    }
}
