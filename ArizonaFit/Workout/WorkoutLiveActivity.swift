import Foundation
import Combine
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
    private var lastZoneExpiry: Date?
    private var sampleSubscription: AnyCancellable?
    private var workoutContext: (engine: WorkoutEngine, targetRange: HeartRateRange?)?

    func observeHeartRate(_ heartRate: LiveHeartRate?) {
        sampleSubscription = heartRate?.receivedSamples.sink { [weak self] sample in
            guard let self, let context = self.workoutContext else { return }
            let now = Date()
            guard now.timeIntervalSince(sample.date) < HeartRateRelay.patience else { return }
            self.update(engine: context.engine, heartRate: sample, targetRange: context.targetRange, now: now)
        }
    }

    func update(engine: WorkoutEngine, heartRate: HeartRateSample?, targetRange: HeartRateRange?, now: Date) {
        #if canImport(ActivityKit)
        guard let snapshot = WorkoutActivitySnapshot(engine: engine, now: now, heartRate: heartRate, targetRange: targetRange) else {
            if engine.isFinished { end() }
            return
        }
        workoutContext = (engine, targetRange)
        // Timer ends drift by fractions of a second between ticks; only push real changes.
        // Heart rate updates at most when it moves by 3 bpm, to stay within Live Activity update budgets.
        let freshReading = heartRate.flatMap { sample in
            now.timeIntervalSince(sample.date) < HeartRateRelay.patience && HeartRateStats.plausible.contains(sample.bpm) ? sample : nil
        }
        let bpm = freshReading.map { Int($0.bpm.rounded()) }
        let zoneExpiry = snapshot.zoneStatus == nil ? nil : freshReading.map {
            let signalExpiry = $0.date + HeartRateRelay.patience
            return min(signalExpiry, snapshot.timerEnd ?? signalExpiry)
        }
        let renewZone = if let lastZoneExpiry, let zoneExpiry {
            lastZoneExpiry.timeIntervalSince(now) <= 5 && zoneExpiry > lastZoneExpiry
        } else { false }
        let heartChanged = { () -> Bool in
            switch (bpm, self.lastHeartRate) {
            case (nil, nil): return false
            case let (a?, b?): return abs(a - b) >= 3
            default: return true
            }
        }()
        if let last = lastSnapshot, last.sameMoment(as: snapshot), !heartChanged, !renewZone { return }
        lastSnapshot = snapshot
        lastHeartRate = bpm
        lastZoneExpiry = zoneExpiry
        var state = WorkoutActivityAttributes.ContentState(snapshot)
        state.heartRate = bpm
        let content = ActivityContent(state: state, staleDate: zoneExpiry)
        if let activity {
            Task { await activity.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            activity = try? Activity.request(
                attributes: WorkoutActivityAttributes(workoutTitle: engine.plan.title),
                content: content)
        }
        #endif
    }

    func end() {
        workoutContext = nil
        sampleSubscription = nil
        #if canImport(ActivityKit)
        guard let activity else { return }
        self.activity = nil
        lastSnapshot = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
        #endif
    }

    /// ActivityKit can keep showing a workout after the app process that ran it has exited.
    static func endOrphanedActivities() {
        #if canImport(ActivityKit)
        let activities = Activity<WorkoutActivityAttributes>.activities
        guard !activities.isEmpty else { return }
        Task {
            for activity in activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        #endif
    }
}

private extension WorkoutActivitySnapshot {
    /// Same screen content, with timer ends within a second of each other.
    func sameMoment(as other: WorkoutActivitySnapshot) -> Bool {
        guard exerciseName == other.exerciseName, detail == other.detail, isResting == other.isResting,
              isPaused == other.isPaused, setsDone == other.setsDone, setsTotal == other.setsTotal,
              targetZone == other.targetZone, zoneStatus == other.zoneStatus else { return false }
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
                  pausedRemaining: snapshot.pausedRemaining, setsDone: snapshot.setsDone, setsTotal: snapshot.setsTotal,
                  openRound: snapshot.openRound)
        if let zone = snapshot.targetZone {
            let level: Zone.Level? = switch snapshot.zoneStatus {
            case .below: .below
            case .inZone: .inZone
            case .above: .above
            case nil: nil
            }
            targetZone = Zone(number: zone, level: level)
        }
    }
}
#endif
