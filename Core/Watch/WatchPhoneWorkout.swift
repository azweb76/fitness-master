import Foundation

struct WatchPhoneWorkout: Codable, Equatable, Sendable {
    struct Command: Codable, Equatable, Sendable {
        enum Action: String, Codable, Sendable { case completeSet, saveReps, endEarly, stopHold, skipRest }

        let workoutID: UUID
        let position: WorkoutPosition
        let boundary: Date
        let action: Action

        static func current(in engine: WorkoutEngine, workoutID: UUID) -> Self? {
            guard !engine.isPaused else { return nil }
            switch engine.phase {
            case .working(let position, let since):
                guard let target = engine.currentSet?.target else { return nil }
                let action: Action
                switch target {
                case .reps, .maxReps: action = .completeSet
                case .repsInTime: action = .saveReps
                case .duration: action = .endEarly
                case .maxDuration: action = .stopHold
                }
                return Self(workoutID: workoutID, position: position, boundary: since, action: action)
            case .resting(let next, let until, _):
                return Self(workoutID: workoutID, position: next, boundary: until, action: .skipRest)
            case .notStarted, .finished:
                return nil
            }
        }
    }

    /// The iPhone's ready screen: weights and reps to check, and whether Start can be pressed.
    struct Setup: Codable, Equatable, Sendable {
        var exercises: [SetupExercise]
        var canStart: Bool
    }

    /// Something else the watch asks the iPhone to do. Values are absolute, so a repeated or late one does no harm.
    struct Request: Codable, Equatable, Sendable {
        enum Change: Codable, Equatable, Sendable {
            case start
            case inputs(WorkoutPosition, SetInputs, WorkoutEngine.InputScope)
            /// More or less rest, for the rest that ends at this time.
            case addRest(seconds: Int, until: Date)
        }

        let workoutID: UUID
        let change: Change

        /// Applies a change of values or rest. Start is the screen's to do. False when it no longer fits.
        func apply(to engine: inout WorkoutEngine, at now: Date) -> Bool {
            switch change {
            case .start:
                return false
            case .inputs(let position, let inputs, let scope):
                return engine.changeInputs(at: position, reps: inputs.reps, weight: inputs.weight, scope: scope)
            case .addRest(let seconds, let until):
                guard case .resting(_, until, _) = engine.phase else { return false }
                engine.adjustRest(by: TimeInterval(seconds), at: now)
                return true
            }
        }
    }

    static let statusKey = "phoneWorkoutStatus"
    static let requestKey = "phoneWorkoutRequest"
    static let commandKey = "phoneWorkoutCommand"
    static let acceptedKey = "phoneWorkoutAccepted"
    static let changeKey = "phoneWorkoutChange"

    let exercise: String
    var preparingSeconds: Int?
    var isPaused = false
    var command: Command?
    var reps: Int?
    var weight: String?
    var liveScore: LiveWorkoutScore?
    var repTempo: RepTempo?
    // Separate from liveScore so an older Watch can still decode the rest of the workout.
    var distanceScore: LiveWorkoutScore?
    var strengthTimeScore: LiveWorkoutScore?
    // Everything below is newer. An older Watch ignores it, and an older iPhone leaves it out.
    var workoutID: UUID?
    var setup: Setup?
    var moment: WorkoutMoment?
    var units: UnitSystem?
    /// The watch taps the last seconds of a rest by itself. Off when the iPhone sends its own taps.
    var tapsRest: Bool?

    static func statusMessage(_ workout: Self?) -> [String: Any] {
        if let workout, let data = try? JSONEncoder().encode(workout) { return [statusKey: data] }
        return [statusKey: false]
    }
}
