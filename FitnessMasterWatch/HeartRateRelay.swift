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
        cancellable = health.$heartRate
            .compactMap { $0 }
            .sink { bpm in
                guard WCSession.isSupported(), WCSession.default.isReachable else { return }
                WCSession.default.sendMessage([HeartRateRelay.bpmKey: bpm], replyHandler: nil)
            }
        Task { await health.start(configuration: configuration, at: Date()) }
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
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in HeartRateRelaySession.shared.start(configuration: workoutConfiguration) }
    }
}

/// Shown while heart rate is being sent to the phone.
struct HeartRateRelayView: View {
    @ObservedObject var relay: HeartRateRelaySession
    @ObservedObject var health: WatchHealthSession

    init(relay: HeartRateRelaySession) {
        self.relay = relay
        self.health = relay.health
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "heart.fill")
                .font(.largeTitle)
                .foregroundStyle(.red)
                .symbolEffect(.pulse, isActive: health.heartRate != nil)
            Text(health.heartRate.map { "\(Int($0)) bpm" } ?? "Measuring…")
                .font(.system(.title, design: .rounded).monospacedDigit())
            Text("Sending to iPhone").font(.footnote).foregroundStyle(.secondary)
            Button("Stop") { relay.stop() }
        }
    }
}
