import Foundation

/// The reps and weight of one set. They start from the plan and can be changed before and during the workout.
struct SetInputs: Codable, Hashable, Sendable {
    static let repRange = 0...500
    static let weightRange = 0.0...1000

    /// Nil when the set doesn't ask for a number of reps.
    var reps: Int?
    /// Nil for an exercise without weights. In the person's units.
    var weight: Double?

    init(reps: Int? = nil, weight: Double? = nil) {
        self.reps = reps
        self.weight = weight
    }

    /// "40" or "17.5".
    static func number(_ weight: Double) -> String {
        weight.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(weight)) : String(format: "%.1f", weight)
    }

    /// "10 × 40 lb", "10 reps" or "40 lb"; empty when there's nothing to enter.
    func text(in units: UnitSystem) -> String {
        let load = weight.map { "\(Self.number($0)) \(units.weightUnit)" }
        guard let reps else { return load ?? "" }
        return load.map { "\(reps) × \($0)" } ?? String(localized: "\(reps) reps")
    }

    /// The same for VoiceOver: "10 reps, 40 lb".
    func spokenText(in units: UnitSystem) -> String {
        [reps.map { String(localized: "\($0) reps") }, weight.map { "\(Self.number($0)) \(units.weightUnit)" }]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

extension UnitSystem {
    /// Where an exercise with weights starts when nothing says what it should be.
    var fallbackWeight: Double { self == .imperial ? 15 : 7.5 }
}

extension WorkoutPlan {
    /// True when any exercise needs weights, so there is something to get ready before the clock starts.
    func usesWeights(library: ExerciseLibrary = .bundled) -> Bool {
        blocks.contains { !$0.sets.isEmpty && library.exercise(id: $0.exerciseID)?.isWeighted == true }
    }
}

/// An exercise on the ready screen, with the reps and weight of each of its sets.
struct SetupExercise: Codable, Hashable, Identifiable, Sendable {
    /// Its first set. Changing that one moves the sets that ask for the same.
    let position: WorkoutPosition
    let exerciseID: String
    let targets: [SetTarget]
    let inputs: [SetInputs]

    var id: WorkoutPosition { position }
    /// Some sets ask for more, fewer or heavier than others.
    var varies: Bool { Set(inputs).count > 1 }

    /// The exercises with reps or weights to check before starting, in order. An exercise that comes back later
    /// for the same reps and weight is listed once, because its sets move together.
    static func list(_ engine: WorkoutEngine, library: ExerciseLibrary = .bundled) -> [SetupExercise] {
        var seen = Set<[String]>()
        return engine.plan.blocks.indices.compactMap { index in
            let block = engine.plan.blocks[index]
            let positions = block.sets.indices.map { WorkoutPosition(block: index, set: $0) }
            let inputs = positions.map { engine.inputs(at: $0, library: library) }
            guard let first = positions.first, inputs.contains(where: { $0.reps != nil || $0.weight != nil }) else { return nil }
            let exercise = SetupExercise(position: first, exerciseID: block.exerciseID,
                                         targets: positions.map(engine.target), inputs: inputs)
            guard exercise.varies || seen.insert([block.exerciseID, String(describing: inputs.first),
                                                  String(describing: exercise.targets.first)]).inserted else { return nil }
            return exercise
        }
    }
}

/// Everything the workout screen shows about this moment. The watch draws its own workout and the iPhone's from it.
struct WorkoutMoment: Codable, Equatable, Sendable {
    struct Rest: Codable, Equatable, Sendable {
        var until: Date
        /// From start to finish, for the bar.
        var length: TimeInterval
        var isWalk: Bool
    }

    /// The set being worked, or the one after this rest.
    let position: WorkoutPosition
    let exerciseID: String
    let setCount: Int
    /// The round, when a superset goes round until the person ends it.
    let openRound: Int?
    let target: SetTarget
    let inputs: SetInputs
    let rest: Rest?
    /// When a timed set ends.
    let setEndsAt: Date?
    /// Seconds left on the rest or timed set, frozen while paused.
    let pausedRemaining: TimeInterval?
    /// The exercise after this one, when it's a different one.
    let nextExerciseID: String?

    init?(_ engine: WorkoutEngine, library: ExerciseLibrary = .bundled) {
        let position: WorkoutPosition
        switch engine.phase {
        case .working(let current, let since):
            position = current
            rest = nil
            setEndsAt = engine.currentSet?.target.timeLimitSeconds.map { since.addingTimeInterval(TimeInterval($0)) }
        case .resting(let next, let until, let kind):
            position = next
            rest = Rest(until: until, length: engine.restLength ?? 0, isWalk: kind == .walk)
            setEndsAt = nil
        case .notStarted, .finished:
            return nil
        }
        self.position = position
        let block = engine.plan.blocks[position.block]
        exerciseID = block.exerciseID
        setCount = block.sets.count
        openRound = engine.isInUnlimitedRounds ? position.set + 1 : nil
        target = engine.target(at: position)
        inputs = engine.inputs(at: position, library: library)
        pausedRemaining = engine.pausedAt.flatMap { engine.remainingSeconds(at: $0) }
        let next = engine.upNext.map { engine.plan.blocks[$0.block].exerciseID }
        nextExerciseID = next == block.exerciseID ? nil : next
    }

    /// Seconds left on the rest or the timed set; nil when nothing counts down.
    func remaining(at now: Date) -> TimeInterval? {
        if let pausedRemaining { return pausedRemaining }
        return (rest?.until ?? setEndsAt).map { max(0, $0.timeIntervalSince(now)) }
    }

    /// The part of the rest that is left, from 1 down to 0.
    func restFraction(at now: Date) -> Double? {
        guard let rest, rest.length > 0, let left = remaining(at: now) else { return nil }
        return min(1, max(0, left / rest.length))
    }

    /// Reps can be entered for this set.
    var takesReps: Bool {
        switch target {
        case .reps: true
        case .maxReps, .repsInTime: rest == nil
        case .duration, .maxDuration: false
        }
    }
}
