import Foundation
import Combine
import HealthKit
import SwiftUI

/// Live heart rate during a phone workout, from a Bluetooth strap or streamed from the Apple Watch.
/// Readings are kept and saved with the workout (and to Apple Health).
@MainActor
final class LiveHeartRate: ObservableObject {
    @Published var source: HeartRateSource {
        didSet { defaults.set(source.rawValue, forKey: Self.sourceKey) }
    }
    @Published private(set) var bpm: Double?
    @Published private(set) var isRunning = false

    let bluetooth: BluetoothHeartRateMonitor
    private var recorder = HeartRateRecorder()
    private let defaults: UserDefaults
    private let healthStore = HKHealthStore()
    private static let sourceKey = "heartRateSource"
    /// Sends "stop" to the watch (set by AppModel through the watch connection).
    var stopWatchRelay: () -> Void = {}

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.source = defaults.string(forKey: Self.sourceKey).flatMap(HeartRateSource.init(rawValue:)) ?? .off
        self.bluetooth = BluetoothHeartRateMonitor(defaults: defaults)
        bluetooth.onReading = { [weak self] value in self?.receive(value) }
    }

    /// At the start of a workout: connect the strap, or open the watch app in heart-rate mode.
    func start(kind: SessionKind?) {
        guard source != .off else { return }
        recorder = HeartRateRecorder()
        bpm = nil
        isRunning = true
        switch source {
        case .off:
            break
        case .bluetooth:
            bluetooth.connect()
        case .appleWatch:
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = HealthService.activityType(for: kind)
            configuration.locationType = kind == .cardio || kind == .easy ? .outdoor : .indoor
            healthStore.startWatchApp(with: configuration) { _, _ in }
        }
    }

    /// A reading from either source.
    func receive(_ value: Double, at date: Date = Date()) {
        guard isRunning else { return }
        bpm = value
        recorder.add(value, at: date)
    }

    /// At the end of a workout: disconnects and returns what was recorded.
    @discardableResult
    func stop() -> [HeartRateSample] {
        guard isRunning else { return [] }
        isRunning = false
        bpm = nil
        bluetooth.disconnect()
        if source == .appleWatch { stopWatchRelay() }
        return recorder.samples
    }
}

/// "♥ 132 bpm" on the workout screen while a heart-rate source is on.
struct LiveHeartRateBadge: View {
    @ObservedObject var heartRate: LiveHeartRate

    var body: some View {
        if heartRate.isRunning {
            HStack(spacing: DesignTokens.spaceXS) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(.red)
                    .symbolEffect(.pulse, isActive: heartRate.bpm != nil)
                if let bpm = heartRate.bpm {
                    Text("\(Int(bpm.rounded())) bpm").monospacedDigit()
                } else {
                    Text(heartRate.source == .appleWatch ? "Waiting for Apple Watch…" : "Connecting to sensor…")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityElement(children: .combine)
        }
    }
}
