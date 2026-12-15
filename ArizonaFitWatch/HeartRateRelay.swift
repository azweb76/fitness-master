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
    /// Counts reps for the phone's current set (the phone says when a set starts and ends).
    let reps = MotionRepTracker()
    private var cancellable: AnyCancellable?

    init() {
        reps.onRep = { count, times, speeds in
            Self.send([RepCountRelay.repsKey: count, RepCountRelay.repTimesKey: times, RepCountRelay.repSpeedsKey: speeds])
        }
        reps.onStatus = { status in Self.send([RepCountRelay.statusKey: status]) }
    }

    /// The phone started a rep set: count it (only while the workout session runs, so the app stays awake).
    func startCounting(exerciseID: String) {
        guard isActive else {
            Self.send([RepCountRelay.statusKey: "the watch isn't in a workout yet; open Arizona Fit on the watch"])
            DiagnosticLog.shared.record("watch reps: start ignored, no relay session")
            return
        }
        reps.start(exerciseID: exerciseID)
    }

    func stopCounting() {
        reps.stop()
    }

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
        reps.stop()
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

/// Shown while heart rate is being sent to the phone.
struct HeartRateRelayView: View {
    @ObservedObject var relay: HeartRateRelaySession
    @ObservedObject var health: WatchHealthSession
    @ObservedObject var reps: MotionRepTracker

    init(relay: HeartRateRelaySession) {
        self.relay = relay
        self.health = relay.health
        self.reps = relay.reps
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "heart.fill")
                .font(.largeTitle)
                .foregroundStyle(.red)
                .symbolEffect(.pulse, isActive: health.heartRate != nil)
            Text(health.heartRate.map { "\(Int($0)) bpm" } ?? "Measuring…")
                .font(.system(.title, design: .rounded).monospacedDigit())
            if let count = reps.count {
                Label(Plural.count(count, "rep"), systemImage: "waveform.path")
                    .font(.headline.monospacedDigit())
            }
            if reps.count == 0, let status = reps.status {
                Text(status).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if let error = health.startError {
                Text("Couldn't measure: \(error)").font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Text("Sending to iPhone").font(.footnote).foregroundStyle(.secondary)
            }
            Button("Stop") { relay.stop() }
        }
    }
}
