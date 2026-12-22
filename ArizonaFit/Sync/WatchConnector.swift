import Foundation
import OSLog
import WatchConnectivity

/// The phone side of the Apple Watch link: sends the next session and quick workouts to the watch,
/// and records workouts finished on the watch (the watch already saved them to Apple Health).
@MainActor
final class WatchConnector: NSObject {
    private static let logger = Logger(subsystem: "com.danclayton.ArizonaFit", category: "WatchConnectivity")
    private let store: TrainingStore
    /// The owner's daily goal and Apple Health workouts, for the watch's goal ring and streak (set by AppModel).
    var ownerGoalMinutes: () -> Int = { 30 }
    var ownerExternalWorkouts: () -> [ExternalWorkout] = { [] }
    /// Live heart rate streamed from the watch during a phone workout.
    var onHeartRate: (Double) -> Void = { _ in }
    /// The watch app started measuring heart rate.
    var onHeartRateRelayStarted: () -> Void = {}
    /// Reps the watch has counted in the current set.
    var onRepCount: (Int, [Double], [Double]) -> Void = { _, _, _ in }
    var onRepStatus: (String) -> Void = { _ in }

    /// A live message for the open watch app (dropped if the watch isn't reachable).
    func sendLive(_ message: [String: Any]) {
        let isRepStart = message[RepCountRelay.startKey] != nil
        guard WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isReachable else {
            if isRepStart { onRepStatus("not reachable from the phone (is Arizona Fit open on the watch?)") }
            return
        }
        WCSession.default.sendMessage(message, replyHandler: nil) { [weak self] error in
            guard isRepStart else { return }
            let text = error.localizedDescription
            Task { @MainActor in self?.onRepStatus("message failed: \(text)") }
        }
    }

    /// The watch app became reachable (for example, it was just opened).
    var onReachable: () -> Void = {}

    /// Why the watch can't stream heart rate right now, or nil when it should be able to.
    var heartRateRelayProblem: String? {
        guard WCSession.isSupported() else { return "This iPhone doesn't support Apple Watch." }
        let session = WCSession.default
        guard session.activationState == .activated else { return nil }   // not known yet
        if !session.isPaired { return "No Apple Watch is paired with this iPhone." }
        if !session.isWatchAppInstalled { return "Arizona Fit isn't installed on your Apple Watch. Install it from the Watch app on iPhone." }
        return nil
    }

    /// Asks an open (reachable) watch app to start measuring. The launch path is HKHealthStore.startWatchApp.
    func requestHeartRateRelay(activityType: UInt, locationType: Int) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isReachable else { return }
        WCSession.default.sendMessage([HeartRateRelay.startKey: activityType, HeartRateRelay.locationKey: locationType],
                                      replyHandler: nil, errorHandler: nil)
    }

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
              let owner = store.primaryData(),
              let message = try? WatchContext.make(from: owner, goalMinutes: ownerGoalMinutes(),
                                                 external: ownerExternalWorkouts(), includesBuiltInWorkouts: false).message() else { return }
        do {
            try session.updateApplicationContext(message)
        } catch {
            let failure = error as NSError
            Self.logger.error("Could not update Watch application context (\(failure.domain, privacy: .public) \(failure.code)).")
        }
    }

    /// Tells the watch to stop streaming heart rate (the phone workout ended).
    func stopHeartRateRelay() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        let message: [String: Any] = [HeartRateRelay.stopKey: true]
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil)
        } else {
            session.transferUserInfo(message)
        }
    }

    fileprivate func receive(_ message: [String: Any]) {
        guard let workout = WatchWorkoutTransfer.workout(from: message) else { return }
        if store.recordForPrimary(workout) { pushContext() }
    }
}

extension WatchConnector: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            if let failure = error as NSError? {
                Self.logger.error("Could not activate Watch session (\(failure.domain, privacy: .public) \(failure.code)).")
            }
            if state == .activated { self.pushContext() }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()   // switching to another watch
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.pushContext() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let reps = message[RepCountRelay.repsKey] as? Int {
            let times = message[RepCountRelay.repTimesKey] as? [Double] ?? []
            let speeds = message[RepCountRelay.repSpeedsKey] as? [Double] ?? []
            Task { @MainActor in self.onRepCount(reps, times, speeds) }
        }
        if let status = message[RepCountRelay.statusKey] as? String {
            Task { @MainActor in self.onRepStatus(status) }
        }
        if message[HeartRateRelay.startedKey] != nil {
            Task { @MainActor in self.onHeartRateRelayStarted() }
        }
        guard let bpm = message[HeartRateRelay.bpmKey] as? Double else { return }
        Task { @MainActor in self.onHeartRate(bpm) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in self.onReachable() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        Task { @MainActor in self.receive(userInfo) }
    }
}
