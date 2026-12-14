import Foundation
import WatchConnectivity

/// The phone side of the Apple Watch link: sends the next session and quick workouts to the watch,
/// and records workouts finished on the watch (the watch already saved them to Apple Health).
@MainActor
final class WatchConnector: NSObject {
    private let store: TrainingStore
    /// The owner's daily goal and Apple Health workouts, for the watch's goal ring and streak (set by AppModel).
    var ownerGoalMinutes: () -> Int = { 30 }
    var ownerExternalWorkouts: () -> [ExternalWorkout] = { [] }
    /// Live heart rate streamed from the watch during a phone workout.
    var onHeartRate: (Double) -> Void = { _ in }

    init(store: TrainingStore) {
        self.store = store
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Sends the latest options. Only the newest context is kept by the system, so this is cheap to call often.
    func pushContext() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
              let message = try? WatchContext.make(from: store.primaryData(), goalMinutes: ownerGoalMinutes(),
                                                 external: ownerExternalWorkouts()).message() else { return }
        try? session.updateApplicationContext(message)
    }

    /// Tells the watch to stop streaming heart rate (the phone workout ended).
    func stopHeartRateRelay() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let message: [String: Any] = [HeartRateRelay.stopKey: true]
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(message, replyHandler: nil)
        } else {
            WCSession.default.transferUserInfo(message)
        }
    }

    fileprivate func receive(_ message: [String: Any]) {
        guard let workout = WatchWorkoutTransfer.workout(from: message) else { return }
        store.recordForPrimary(workout)   // the watch is the owner's; ignores duplicates
        pushContext()           // the next session moved on
    }
}

extension WatchConnector: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.pushContext() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()   // switching to another watch
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.pushContext() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let bpm = message[HeartRateRelay.bpmKey] as? Double else { return }
        Task { @MainActor in self.onHeartRate(bpm) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        Task { @MainActor in self.receive(userInfo) }
    }
}
