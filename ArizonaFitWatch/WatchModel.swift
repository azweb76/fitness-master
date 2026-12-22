import Foundation
import HealthKit
import WatchConnectivity
import WatchKit
import WidgetKit

/// The watch side of the phone link: keeps the latest workouts offered by the phone
/// and sends finished workouts back (queued by the system until the phone is reachable).
@MainActor
final class WatchModel: NSObject, ObservableObject {
    @Published private(set) var context: WatchContext?
    @Published var active: WatchWorkoutOption?
    /// Workouts finished on the watch since the phone's last update (shown on the goal ring right away).
    @Published private var localWorkouts: [CompletedWorkout] = []

    private static let contextKey = "watchContext"

    /// One instance for the app and the background heart-rate launch (which can happen before any view exists).
    static let shared = WatchModel()

    private override init() {
        super.init()
        if let saved = UserDefaults.standard.data(forKey: Self.contextKey) {
            context = try? JSONFileStore<WatchContext>.decode(saved)
        }
        activateIfNeeded()
    }

    /// Sets up the phone link. Safe to call more than once.
    func activateIfNeeded() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate !== self { session.delegate = self }
        if session.activationState != .activated { session.activate() }
    }

    /// Workouts to offer: the next plan session first, then quick workouts.
    var options: [WatchWorkoutOption] {
        guard let context else { return [] }
        return todaysProgramWorkouts + context.quick
    }

    var todaysProgramWorkouts: [WatchWorkoutOption] {
        context?.programWorkouts(on: Date()).compactMap { $0.applyingLocalWorkouts(localWorkouts) } ?? []
    }

    var units: UnitSystem { context?.units ?? .imperial }

    /// Today's goal progress and streak, including workouts done here that the phone hasn't counted yet.
    func today(now: Date = Date()) -> WatchToday? {
        guard let today = context?.today else { return nil }
        let extra = localWorkouts.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }.reduce(0) { $0 + $1.minutes }
        return today.adding(minutes: extra, now: now)
    }

    /// Exercises for quick log: what the phone says the person can do, or the bodyweight ones.
    var quickLogExercises: [Exercise] {
        let library = ExerciseLibrary.bundled
        let ids = context?.exerciseIDs ?? []
        return ids.isEmpty ? library.available(with: []) : ids.compactMap { library.exercise(id: $0) }
    }

    func send(_ workout: CompletedWorkout) {
        localWorkouts.append(workout)
        defer { updateComplication() }
        guard WCSession.isSupported(), let message = try? WatchWorkoutTransfer.message(for: workout) else { return }
        WCSession.default.transferUserInfo(message)
    }

    /// Writes what the complication shows into the shared App Group and asks WidgetKit to redraw.
    func updateComplication() {
        WatchWidgetSnapshot(today: today(), nextTitle: todaysProgramWorkouts.first?.title)
            .save(to: UserDefaults(suiteName: WatchWidgetSnapshot.appGroup))
        WidgetCenter.shared.reloadAllTimelines()
    }

    fileprivate func receive(_ message: [String: Any]) {
        guard let context = WatchContext(message: message) else { return }
        self.context = context
        // Rebuild pending workout credit from the system queue, including after relaunch.
        let pending = WCSession.isSupported() ? WCSession.default.outstandingUserInfoTransfers : []
        localWorkouts = pending.compactMap { WatchWorkoutTransfer.workout(from: $0.userInfo) }
        updateComplication()
        if let data = try? JSONFileStore<WatchContext>.encode(context) {
            UserDefaults.standard.set(data, forKey: Self.contextKey)
        }
    }
}

extension WatchModel: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let message = session.receivedApplicationContext
        Task { @MainActor in self.receive(message) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let activity = message[HeartRateRelay.startKey] as? UInt {
            let location = message[HeartRateRelay.locationKey] as? Int ?? HKWorkoutSessionLocationType.indoor.rawValue
            Task { @MainActor in HeartRateRelaySession.shared.start(activityType: activity, locationType: location) }
        }
        if let exerciseID = message[RepCountRelay.startKey] as? String {
            Task { @MainActor in HeartRateRelaySession.shared.startCounting(exerciseID: exerciseID) }
        }
        if message[RepCountRelay.stopKey] != nil {
            Task { @MainActor in HeartRateRelaySession.shared.stopCounting() }
        }
        if let raw = message[WatchTapRelay.key] as? String, let kind = WatchTapRelay.Kind(rawValue: raw) {
            Task { @MainActor in WKInterfaceDevice.current().play(kind.haptic) }
        }
        guard message[HeartRateRelay.stopKey] != nil else { return }
        Task { @MainActor in HeartRateRelaySession.shared.stop() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard userInfo[HeartRateRelay.stopKey] != nil else { return }
        Task { @MainActor in HeartRateRelaySession.shared.stop() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.receive(applicationContext) }
    }
}

extension WatchTapRelay.Kind {
    /// The tap the watch plays for each change of a phone interval workout.
    var haptic: WKHapticType {
        switch self {
        case .start: return .start
        case .rest: return .stop
        case .tick: return .click
        case .finish: return .success
        case .up: return .directionUp
        case .down: return .directionDown
        }
    }
}
