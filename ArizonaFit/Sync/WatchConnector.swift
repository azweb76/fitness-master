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
    var ownerMaxHeartRate: () -> Double? = { nil }
    var fastingSnapshot: () -> WatchFastingSnapshot? = { nil }
    var applyFastingCommand: (WatchFastingCommand) -> Bool = { _ in false }
    /// Live heart rate streamed from the watch during a phone workout.
    var onHeartRate: (HeartRateSample) -> Void = { _ in }
    /// The watch app started measuring heart rate.
    var onHeartRateRelayStarted: () -> Void = {}
    private var workoutID: UUID?
    private var phoneWorkout: WatchPhoneWorkout?
    private var workoutHandlers: PhoneWorkoutHandlers?

    /// What the open workout does for the watch.
    struct PhoneWorkoutHandlers {
        let command: (WatchPhoneWorkout.Command) -> Bool
        let change: (WatchPhoneWorkout.Request) -> Bool
        /// Catches the workout up with the clock before the watch reads it.
        let refresh: () -> Void
    }

    func updatePhoneWorkout(_ workout: WatchPhoneWorkout?, id: UUID, handlers: PhoneWorkoutHandlers) {
        workoutID = id
        workoutHandlers = handlers
        guard phoneWorkout != workout else { return }
        phoneWorkout = workout
        sendLive(WatchPhoneWorkout.statusMessage(workout))
    }

    func clearPhoneWorkout(id: UUID) {
        guard workoutID == id else { return }
        workoutID = nil
        workoutHandlers = nil
        phoneWorkout = nil
        sendLive(WatchPhoneWorkout.statusMessage(nil))
    }
    /// A live message for the open watch app (dropped if the watch isn't reachable).
    func sendLive(_ message: [String: Any]) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(message, replyHandler: nil, errorHandler: nil)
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
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        do {
            if let message = try contextMessage() { try session.updateApplicationContext(message) }
        } catch {
            let failure = error as NSError
            Self.logger.error("Could not update Watch application context (\(failure.domain, privacy: .public) \(failure.code)).")
        }
    }

    private func contextMessage() throws -> [String: Any]? {
        guard let owner = store.primaryData() else { return nil }
        var context = WatchContext.make(from: owner, goalMinutes: ownerGoalMinutes(),
                                        external: ownerExternalWorkouts(), includesBuiltInWorkouts: false)
        context.fasting = fastingSnapshot()
        context.maxHeartRate = ownerMaxHeartRate()
        return try context.message()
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
        if message[HeartRateRelay.startedKey] != nil {
            Task { @MainActor in self.onHeartRateRelayStarted() }
        }
        guard let sample = HeartRateRelay.sample(from: message) else { return }
        Task { @MainActor in self.onHeartRate(sample) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in self.onReachable() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        Task { @MainActor in self.receive(userInfo) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        if message[WatchContext.requestKey] as? Bool == true {
            Task { @MainActor in replyHandler((try? self.contextMessage()) ?? [:]) }
            return
        }
        if message[WatchPhoneWorkout.requestKey] != nil {
            Task { @MainActor in
                self.workoutHandlers?.refresh()
                replyHandler(WatchPhoneWorkout.statusMessage(self.phoneWorkout))
            }
            return
        }
        if let data = message[WatchPhoneWorkout.changeKey] as? Data,
           let request = try? JSONDecoder().decode(WatchPhoneWorkout.Request.self, from: data) {
            Task { @MainActor in
                let accepted = self.workoutHandlers?.change(request) == true
                // The reply carries the workout as it is now, so the watch shows what the iPhone kept.
                var reply = WatchPhoneWorkout.statusMessage(self.phoneWorkout)
                reply[WatchPhoneWorkout.acceptedKey] = accepted
                replyHandler(reply)
            }
            return
        }
        if let data = message[WatchPhoneWorkout.commandKey] as? Data,
           let command = try? JSONDecoder().decode(WatchPhoneWorkout.Command.self, from: data) {
            Task { @MainActor in
                let accepted = self.workoutHandlers?.command(command) == true
                replyHandler([WatchPhoneWorkout.acceptedKey: accepted])
            }
            return
        }
        guard let command = WatchFastingCommand(message: message) else {
            replyHandler([:])
            return
        }
        Task { @MainActor in
            let accepted = self.applyFastingCommand(command)
            var reply: [String: Any] = [WatchFastingCommand.acceptedKey: accepted]
            if let snapshot = self.fastingSnapshot(), let data = try? JSONEncoder().encode(snapshot) {
                reply[WatchFastingCommand.snapshotKey] = data
            }
            replyHandler(reply)
        }
    }
}
