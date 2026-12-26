import Foundation
import Combine
import HealthKit
import SwiftUI
import WatchConnectivity
import WatchKit

/// Streams heart rate to the iPhone while a workout runs on the phone.
/// The phone opens this app with a workout configuration (HKHealthStore.startWatchApp);
/// the workout session here only measures heart rate and is discarded at the end,
/// because the phone saves the workout (with these readings) to Apple Health.
@MainActor
final class HeartRateRelaySession: ObservableObject {
    static let shared = HeartRateRelaySession()

    @Published private(set) var isActive = false
    let health = WatchHealthSession()
    private var cancellable: AnyCancellable?
    func start(configuration: HKWorkoutConfiguration) {
        guard !isActive else { return }
        isActive = true
        health.reset()
        WatchModel.shared.activateIfNeeded()
        cancellable = health.$heartRate
            .compactMap { $0 }
            .sink { bpm in Self.send([HeartRateRelay.bpmKey: bpm]) }
        Task {
            await health.start(configuration: configuration, at: Date())
            if health.startError == nil { Self.send([HeartRateRelay.startedKey: true]) }
        }
    }

    /// Starts from a phone message (the watch app was already open).
    func start(activityType: UInt, locationType: Int) {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = HKWorkoutActivityType(rawValue: activityType) ?? .functionalStrengthTraining
        configuration.locationType = HKWorkoutSessionLocationType(rawValue: locationType) ?? .indoor
        start(configuration: configuration)
    }

    /// Live messages only: they need the phone nearby. sendMessage fails fast (and harmlessly) when it isn't.
    private static func send(_ message: [String: Any]) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        WCSession.default.sendMessage(message, replyHandler: nil, errorHandler: nil)
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        cancellable = nil
        Task { await health.end(at: Date(), save: false) }
        WKInterfaceDevice.current().play(.stop)
    }
}

/// Receives the phone's "start a workout" launch.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    /// The app can be launched in the background by the phone, before any view exists:
    /// make sure the phone link is up so heart rate can be sent.
    func applicationDidFinishLaunching() {
        Task { @MainActor in WatchModel.shared.activateIfNeeded() }
    }

    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in HeartRateRelaySession.shared.start(configuration: workoutConfiguration) }
    }
}

/// Controls the workout on iPhone and shows heart rate when streaming is enabled.
struct HeartRateRelayView: View {
    @EnvironmentObject private var model: WatchModel
    @ObservedObject var relay: HeartRateRelaySession
    @ObservedObject var health: WatchHealthSession

    init(relay: HeartRateRelaySession) {
        self.relay = relay
        self.health = relay.health
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if let workout = model.phoneWorkout {
                    Text("Workout on iPhone").font(.footnote).foregroundStyle(.secondary)
                    Text(workout.exercise).font(.headline)
                    if let seconds = workout.preparingSeconds {
                        Text("Get ready")
                        Text(seconds, format: .number)
                            .font(.system(.title, design: .rounded).monospacedDigit())
                    } else if workout.isPaused {
                        Text("Paused").foregroundStyle(.secondary)
                    } else if let command = workout.command {
                        if let reps = workout.reps {
                            Text(Plural.count(reps, "rep")).font(.subheadline)
                        }
                        if let weight = workout.weight { Text(weight).font(.subheadline) }
                        Button(label(command.action)) { model.performPhoneWorkoutCommand(command) }
                            .buttonStyle(.borderedProminent)
                            .disabled(!model.phoneReachable || model.phoneWorkoutCommandPending)
                    }
                    if !model.phoneReachable {
                        Text("iPhone unavailable").font(.footnote).foregroundStyle(.secondary)
                    } else if model.phoneWorkoutCommandFailed {
                        Text("Check the current set before trying again.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if relay.isActive {
                    if let error = health.startError {
                        Text("Couldn't measure: \(error)").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Label(health.heartRate.map { "\(Int($0)) bpm" } ?? "Measuring…", systemImage: "heart.fill")
                            .foregroundStyle(.red)
                            .monospacedDigit()
                    }
                    Button("Stop heart rate") { relay.stop() }.font(.footnote)
                }
            }
            .multilineTextAlignment(.center)
        }
    }

    private func label(_ action: WatchPhoneWorkout.Command.Action) -> LocalizedStringKey {
        switch action {
        case .completeSet: "Done set"
        case .saveReps: "Save reps"
        case .endEarly: "End early"
        case .stopHold: "Stop"
        case .skipRest: "Start next set"
        }
    }
}
