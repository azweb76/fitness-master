import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// Live Activity for a workout in progress (Lock Screen + Dynamic Island).
/// Compiled into both the app and the widget extension.
struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        struct Zone: Codable, Hashable {
            enum Level: String, Codable, Hashable { case below, inZone, above }
            let number: Int
            let level: Level?
        }

        var exerciseName: String
        var symbol: String
        /// "Set 2 of 3 · 10 reps", "Rest", "Walk".
        var detail: String
        var isResting: Bool
        var isPaused: Bool
        /// End of the current rest or timed set, for a live countdown.
        var timerEnd: Date?
        /// Remaining seconds frozen while paused.
        var pausedRemaining: TimeInterval?
        var setsDone: Int
        var setsTotal: Int
        /// Live heart rate from the watch or a strap, when on.
        var heartRate: Int? = nil
        var targetZone: Zone? = nil
        var openRound: Int? = nil
    }

    var workoutTitle: String
}
#endif
