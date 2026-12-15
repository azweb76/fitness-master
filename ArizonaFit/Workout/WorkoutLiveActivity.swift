import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Starts, updates and ends the workout Live Activity. Does nothing when Live Activities are off.
@MainActor
final class WorkoutLiveActivity {
    #if canImport(ActivityKit)
    private var activity: Activity<WorkoutActivityAttributes>?
    #endif
    private var lastSnapshot: WorkoutActivitySnapshot?

    private var lastHeartRate: Int?

    func update(engine: WorkoutEngine, heartRate: Double? = nil, now: Date = Date()) {
        #if canImport(ActivityKit)
        guard let snapshot = WorkoutActivitySnapshot(engine: engine, now: now) else {
            if engine.isFinished { end() }
            return
        }
        // Timer ends drift by fractions of a second between ticks; only push real changes.
        // Heart rate updates at most when it moves by 3 bpm, to stay within Live Activity update budgets.
        let bpm = heartRate.map { Int($0.rounded()) }
        let heartChanged = { () -> Bool in
            switch (bpm, self.lastHeartRate) {
            case (nil, nil): return false
            case let (a?, b?): return abs(a - b) >= 3
            default: return true
            }
        }()
        if let last = lastSnapshot, last.sameMoment(as: snapshot), !heartChanged { return }
        lastSnapshot = snapshot
        lastHeartRate = bpm
        var state = WorkoutActivityAttributes.ContentState(snapshot)
        state.heartRate = bpm
        if let activity {
            Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            activity = try? Activity.request(
                attributes: WorkoutActivityAttributes(workoutTitle: engine.plan.title),
                content: ActivityContent(state: state, staleDate: nil))
        }
        #endif
    }

    func end() {
        #if canImport(ActivityKit)
        guard let activity else { return }
        self.activity = nil
        lastSnapshot = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
        #endif
    }
}

private extension WorkoutActivitySnapshot {
    /// Same screen content, with timer ends within a second of each other.
    func sameMoment(as other: WorkoutActivitySnapshot) -> Bool {
        guard exerciseName == other.exerciseName, detail == other.detail, isResting == other.isResting,
              isPaused == other.isPaused, setsDone == other.setsDone else { return false }
        switch (timerEnd, other.timerEnd) {
        case (nil, nil): return true
        case let (a?, b?): return abs(a.timeIntervalSince(b)) < 1
        default: return false
        }
    }
}

#if canImport(ActivityKit)
extension WorkoutActivityAttributes.ContentState {
    init(_ snapshot: WorkoutActivitySnapshot) {
        self.init(exerciseName: snapshot.exerciseName, symbol: snapshot.symbol, detail: snapshot.detail,
                  isResting: snapshot.isResting, isPaused: snapshot.isPaused, timerEnd: snapshot.timerEnd,
                  pausedRemaining: snapshot.pausedRemaining, setsDone: snapshot.setsDone, setsTotal: snapshot.setsTotal)
    }
}
#endif
