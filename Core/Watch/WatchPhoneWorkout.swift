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

    static let statusKey = "phoneWorkoutStatus"
    static let requestKey = "phoneWorkoutRequest"
    static let commandKey = "phoneWorkoutCommand"
    static let acceptedKey = "phoneWorkoutAccepted"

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

    static func statusMessage(_ workout: Self?) -> [String: Any] {
        if let workout, let data = try? JSONEncoder().encode(workout) { return [statusKey: data] }
        return [statusKey: false]
    }
}
