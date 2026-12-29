import Foundation
import Combine
import HealthKit
import SwiftUI

/// Live heart rate during a phone workout, from a Bluetooth strap or streamed from the Apple Watch.
/// Readings are kept and saved with the workout (and to Apple Health).
@MainActor
final class LiveHeartRate: NSObject, ObservableObject {
    @Published var source: HeartRateSource {
        didSet { defaults.set(source.rawValue, forKey: Self.sourceKey) }
    }
    @Published private(set) var bpm: Double?
    @Published private(set) var isRunning = false
    /// What's happening with the watch before the first reading (or why nothing arrives).
    @Published private(set) var status: String? {
        didSet { if let status, status != oldValue { DiagnosticLog.shared.record("heart rate: \(status)") } }
    }

    let bluetooth: BluetoothHeartRateMonitor
    private var recorder = HeartRateRecorder()
    private let sampleSubject = PassthroughSubject<HeartRateSample, Never>()
    var receivedSamples: AnyPublisher<HeartRateSample, Never> { sampleSubject.eraseToAnyPublisher() }
    var workoutSamples: [HeartRateSample] { isRunning ? recorder.samples : [] }
    var latestWorkoutSample: HeartRateSample? {
        guard isRunning, let bpm, let lastReading else { return nil }
        return HeartRateSample(date: lastReading, bpm: bpm)
    }
    private let defaults: UserDefaults
    private let healthStore = HKHealthStore()
    private static let sourceKey = "heartRateSource"
    /// Sends a live message to the watch app (set by AppModel).
    var sendToWatch: ([String: Any]) -> Void = { _ in }
    /// Sends "stop" to the watch (set by AppModel through the watch connection).
    var stopWatchRelay: () -> Void = {}
    /// Why the watch can't stream (not paired, app not installed), set by AppModel.
    var watchRelayProblem: () -> String? = { nil }
    /// Asks an already-open watch app to start measuring (activity type, location type), set by AppModel.
    var requestWatchRelay: (UInt, Int) -> Void = { _, _ in }
    private var watchConfiguration: HKWorkoutConfiguration?
    private var mirroredWorkout: HKWorkoutSession?
    private var startedAt: Date?
    private var lastReading: Date?
    private var watchdog: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.source = defaults.string(forKey: Self.sourceKey).flatMap(HeartRateSource.init(rawValue:)) ?? .off
        self.bluetooth = BluetoothHeartRateMonitor(defaults: defaults)
        super.init()
        bluetooth.onReading = { [weak self] value in self?.receive(value) }
        healthStore.workoutSessionMirroringStartHandler = { [weak self] session in
            Task { @MainActor in
                guard let self, self.isRunning, self.source == .appleWatch else { return }
                self.mirroredWorkout = session
                session.delegate = self
            }
        }
    }

    /// At the start of a workout: connect the strap, or open the watch app in heart-rate mode.
    func start(kind: SessionKind?) {
        guard source != .off else { return }
        recorder = HeartRateRecorder()
        bpm = nil
        startedAt = Date()
        lastReading = nil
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
            watchConfiguration = configuration
            if let problem = watchRelayProblem() {
                status = problem
                return
            }
            status = "Opening Arizona Fit on Apple Watch…"
            launchWatchApp()
            startWatchdog()
        }
    }

    /// Opens the watch app in heart-rate mode (and asks it directly if it's already open).
    private func launchWatchApp() {
        guard let configuration = watchConfiguration else { return }
        requestWatchRelay(configuration.activityType.rawValue, configuration.locationType.rawValue)
        healthStore.startWatchApp(with: configuration) { [weak self] success, error in
            guard !success else { return }
            let reason = error?.localizedDescription ?? "Unknown error"
            Task { @MainActor in
                guard let self, self.isRunning, self.lastReading == nil else { return }
                self.status = "Couldn't open Arizona Fit on Apple Watch (\(reason)). Open it on your watch."
            }
        }
    }

    private var hasRecentReading: Bool {
        lastReading.map { Date().timeIntervalSince($0) < HeartRateRelay.patience } ?? false
    }

    /// Retry once per dropout during the workout, including after the initial connection.
    private func startWatchdog() {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            var requestedRetry = false
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(HeartRateRelay.patience))
                guard !Task.isCancelled, let self, self.isRunning, self.source == .appleWatch else { return }
                if self.hasRecentReading {
                    requestedRetry = false
                    continue
                }
                self.bpm = nil
                if let problem = self.watchRelayProblem() {
                    self.status = problem
                    continue
                }
                if !requestedRetry {
                    requestedRetry = true
                    self.status = "Reconnecting to Apple Watch…"
                    self.launchWatchApp()
                } else {
                    self.status = "No recent heart rate from Apple Watch. Keep it unlocked, on your wrist, and near your iPhone."
                }
            }
        }
    }

    /// The watch app confirmed it's measuring.
    func watchDidStart() {
        guard isRunning, source == .appleWatch else { return }
        guard !hasRecentReading else { return }
        status = "Apple Watch is measuring…"
    }

    /// The watch app was opened during a workout: ask it to start if nothing is coming in.
    func watchBecameReachable() {
        guard isRunning, source == .appleWatch, !hasRecentReading, let configuration = watchConfiguration else { return }
        requestWatchRelay(configuration.activityType.rawValue, configuration.locationType.rawValue)
    }

    func receiveWatchSample(_ sample: HeartRateSample) {
        guard source == .appleWatch else { return }
        receive(sample.bpm, at: sample.date)
    }

    /// A reading from either source.
    func receive(_ value: Double, at date: Date = Date()) {
        guard isRunning, let startedAt, date >= startedAt, HeartRateStats.plausible.contains(value),
              lastReading.map({ date > $0 }) ?? true else { return }
        lastReading = date
        if hasRecentReading {
            bpm = value
            status = nil
        }
        recorder.add(value, at: date)
        sampleSubject.send(HeartRateSample(date: date, bpm: value))
    }

    /// At the end of a workout: disconnects and returns what was recorded.
    @discardableResult
    func stop() -> [HeartRateSample] {
        guard isRunning else { return [] }
        isRunning = false
        bpm = nil
        status = nil
        watchdog?.cancel()
        watchdog = nil
        watchConfiguration = nil
        mirroredWorkout = nil
        startedAt = nil
        bluetooth.disconnect()
        if source == .appleWatch { stopWatchRelay() }
        return recorder.samples
    }
}

extension LiveHeartRate: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {}

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            if mirroredWorkout === workoutSession { mirroredWorkout = nil }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                                    didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        let samples = data.compactMap { try? JSONDecoder().decode(HeartRateSample.self, from: $0) }
            .sorted { $0.date < $1.date }
        Task { @MainActor in
            guard mirroredWorkout === workoutSession else { return }
            for sample in samples { receiveWatchSample(sample) }
        }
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
                    Text(heartRate.status ?? (heartRate.source == .appleWatch ? "Waiting for Apple Watch…" : "Connecting to sensor…"))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityElement(children: .combine)
        }
    }
}
