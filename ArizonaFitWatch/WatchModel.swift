import Foundation
import HealthKit
import WatchConnectivity
import WatchKit
import WidgetKit

/// The watch side of the phone link: keeps the latest workouts offered by the phone
/// and sends finished workouts back (queued by the system until the phone is reachable).
@MainActor
final class WatchModel: NSObject, ObservableObject {
    enum SyncStatus {
        case syncing, synced, failed
    }

    @Published private(set) var context: WatchContext?
    @Published private(set) var syncStatus: SyncStatus?
    @Published var active: WatchWorkoutOption?
    @Published private(set) var fasting: WatchFastingSnapshot?
    @Published private(set) var phoneReachable = false
    @Published private(set) var phoneWorkout: WatchPhoneWorkout?
    @Published private(set) var phoneWorkoutCommandPending = false
    @Published private(set) var phoneWorkoutCommandFailed = false
    /// Reps and weights changed here that the iPhone hasn't confirmed yet, so the crown never waits for it.
    @Published private var unconfirmedInputs: [WorkoutPosition: UnconfirmedInputs] = [:]
    private var sendingInputs = false
    @Published private(set) var fastingRequestPending = false
    @Published private(set) var fastingRequestError: String?
    /// Workouts finished on the watch since the phone's last update (shown on the goal ring right away).
    @Published private var localWorkouts: [CompletedWorkout] = []

    private struct UnconfirmedInputs: Equatable {
        var inputs: SetInputs
        var scope: WorkoutEngine.InputScope
    }

    private static let contextKey = "watchContext"

    /// One instance for the app and the background heart-rate launch (which can happen before any view exists).
    static let shared = WatchModel()

    private override init() {
        super.init()
        if let saved = UserDefaults.standard.data(forKey: Self.contextKey) {
            context = try? JSONFileStore<WatchContext>.decode(saved)
        }
        fasting = WatchFastingSnapshot.load(from: .standard)
        if let fasting {
            updateFastingComplication(fasting)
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
        WidgetCenter.shared.reloadTimelines(ofKind: WatchWidgetSnapshot.complicationKind)
    }

    func changeFast(_ action: WatchFastingCommand.Action, revision: Int) {
        guard phoneReachable, !fastingRequestPending else { return }
        fastingRequestError = nil
        fastingRequestPending = true
        let command = WatchFastingCommand(action: action, revision: revision)
        WCSession.default.sendMessage(command.message) { [weak self] reply in
            let accepted = reply[WatchFastingCommand.acceptedKey] as? Bool ?? false
            let data = reply[WatchFastingCommand.snapshotKey] as? Data
            Task { @MainActor in
                guard let self else { return }
                if let data, let snapshot = try? JSONDecoder().decode(WatchFastingSnapshot.self, from: data) {
                    self.receiveFasting(snapshot)
                }
                if !accepted {
                    self.fastingRequestError = String(localized: "Fasting changed on iPhone. Check the timer and try again.")
                }
                self.fastingRequestPending = false
            }
        } errorHandler: { [weak self] _ in
            Task { @MainActor in
                self?.fastingRequestError = String(localized: "Couldn’t confirm with iPhone. Check the timer before trying again.")
                self?.fastingRequestPending = false
            }
        }
    }

    func refreshPhoneWorkout() {
        guard phoneReachable else { return }
        WCSession.default.sendMessage([WatchPhoneWorkout.requestKey: true]) { [weak self] message in
            Task { @MainActor in self?.receivePhoneWorkout(message) }
        } errorHandler: { _ in }
    }

    func requestMissingContext() {
        guard context == nil else { return }
        syncFromPhone()
    }

    func syncFromPhone() {
        guard syncStatus != .syncing, phoneReachable else { return }
        let previous = context
        syncStatus = .syncing
        WCSession.default.sendMessage([WatchContext.requestKey: true]) { [weak self] message in
            let context = WatchContext(message: message)
            Task { @MainActor in
                guard let self else { return }
                guard let context else {
                    self.syncStatus = .failed
                    return
                }
                if self.context == previous { self.receive(context) }
                self.syncStatus = .synced
            }
        } errorHandler: { [weak self] _ in
            Task { @MainActor in self?.syncStatus = .failed }
        }
    }

    func performPhoneWorkoutCommand(_ command: WatchPhoneWorkout.Command) {
        guard phoneReachable, !phoneWorkoutCommandPending, phoneWorkout?.command == command,
              let data = try? JSONEncoder().encode(command) else { return }
        phoneWorkoutCommandFailed = false
        phoneWorkoutCommandPending = true
        WCSession.default.sendMessage([WatchPhoneWorkout.commandKey: data]) { [weak self] reply in
            let accepted = reply[WatchPhoneWorkout.acceptedKey] as? Bool == true
            Task { @MainActor in
                guard let self else { return }
                if accepted {
                    if self.phoneWorkout?.command == command { self.phoneWorkout?.command = nil }
                    WKInterfaceDevice.current().play(.click)
                }
                self.phoneWorkoutCommandFailed = !accepted
                self.phoneWorkoutCommandPending = false
                self.refreshPhoneWorkout()
            }
        } errorHandler: { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.phoneWorkoutCommandFailed = true
                self.phoneWorkoutCommandPending = false
                self.refreshPhoneWorkout()
            }
        }
    }

    // MARK: Changing the iPhone's workout

    /// The values to show for a set: changed here a moment ago, or as the iPhone last said.
    func phoneInputs(at position: WorkoutPosition, reported: SetInputs) -> SetInputs {
        unconfirmedInputs[position]?.inputs ?? reported
    }

    func changePhoneInputs(at position: WorkoutPosition, to inputs: SetInputs, scope: WorkoutEngine.InputScope) {
        unconfirmedInputs[position] = UnconfirmedInputs(inputs: inputs, scope: scope)
        sendInputs()
    }

    /// One message at a time, always with the newest values, however fast the crown turns.
    private func sendInputs() {
        guard !sendingInputs, let (position, latest) = unconfirmedInputs.first else { return }
        sendingInputs = true
        request(.inputs(position, latest.inputs, latest.scope)) { [weak self] _ in
            guard let self else { return }
            self.sendingInputs = false
            if self.phoneWorkoutCommandFailed { self.unconfirmedInputs = [:] }
            else if self.unconfirmedInputs[position] == latest { self.unconfirmedInputs[position] = nil }
            self.sendInputs()
        }
    }

    func startPhoneWorkout() {
        guard !phoneWorkoutCommandPending else { return }
        phoneWorkoutCommandPending = true
        request(.start) { [weak self] accepted in
            self?.phoneWorkoutCommandPending = false
            if accepted { WKInterfaceDevice.current().play(.click) }
        }
    }

    func addPhoneRest(_ seconds: Int, until: Date) {
        guard !phoneWorkoutCommandPending else { return }
        phoneWorkoutCommandPending = true
        request(.addRest(seconds: seconds, until: until)) { [weak self] accepted in
            self?.phoneWorkoutCommandPending = false
            if accepted { WKInterfaceDevice.current().play(.click) }
        }
    }

    /// Sends a change, then shows the workout as the iPhone has it afterwards.
    private func request(_ change: WatchPhoneWorkout.Request.Change, done: @escaping @MainActor (Bool) -> Void) {
        guard phoneReachable, let id = phoneWorkout?.workoutID,
              let data = try? JSONEncoder().encode(WatchPhoneWorkout.Request(workoutID: id, change: change)) else {
            phoneWorkoutCommandFailed = true
            done(false)
            return
        }
        phoneWorkoutCommandFailed = false
        WCSession.default.sendMessage([WatchPhoneWorkout.changeKey: data]) { [weak self] reply in
            let accepted = reply[WatchPhoneWorkout.acceptedKey] as? Bool == true
            Task { @MainActor in
                self?.receivePhoneWorkout(reply)
                self?.phoneWorkoutCommandFailed = !accepted
                done(accepted)
            }
        } errorHandler: { [weak self] _ in
            Task { @MainActor in
                self?.phoneWorkoutCommandFailed = true
                done(false)
                self?.refreshPhoneWorkout()
            }
        }
    }

    private func receivePhoneWorkout(_ message: [String: Any]) {
        guard message[WatchPhoneWorkout.statusKey] != nil else { return }
        let updated = (message[WatchPhoneWorkout.statusKey] as? Data)
            .flatMap { try? JSONDecoder().decode(WatchPhoneWorkout.self, from: $0) }
        if updated?.command != phoneWorkout?.command { phoneWorkoutCommandFailed = false }
        phoneWorkout = updated
    }

    private func receiveFasting(_ snapshot: WatchFastingSnapshot) {
        guard snapshot.revision >= (fasting?.revision ?? 0), snapshot != fasting else { return }
        fasting = snapshot
        snapshot.save(to: .standard)
        updateFastingComplication(snapshot)
    }

    private func updateFastingComplication(_ snapshot: WatchFastingSnapshot) {
        let shared = UserDefaults(suiteName: WatchWidgetSnapshot.appGroup)
        guard WatchFastingSnapshot.load(from: shared) != snapshot else { return }
        snapshot.save(to: shared)
        WidgetCenter.shared.reloadTimelines(ofKind: WatchFastingSnapshot.complicationKind)
    }

    fileprivate func receive(_ message: [String: Any]) {
        guard let context = WatchContext(message: message) else { return }
        receive(context)
    }

    private func receive(_ context: WatchContext) {
        self.context = context
        if let fasting = context.fasting { receiveFasting(fasting) }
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
        let reachable = state == .activated && session.isReachable
        Task { @MainActor in
            self.phoneReachable = reachable
            self.receive(message)
            self.requestMissingContext()
            self.refreshPhoneWorkout()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.phoneReachable = reachable
            self.requestMissingContext()
            self.refreshPhoneWorkout()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if message[WatchPhoneWorkout.statusKey] != nil {
            Task { @MainActor in self.receivePhoneWorkout(message) }
        }
        if let activity = message[HeartRateRelay.startKey] as? UInt {
            let location = message[HeartRateRelay.locationKey] as? Int ?? HKWorkoutSessionLocationType.indoor.rawValue
            Task { @MainActor in HeartRateRelaySession.shared.start(activityType: activity, locationType: location) }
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
