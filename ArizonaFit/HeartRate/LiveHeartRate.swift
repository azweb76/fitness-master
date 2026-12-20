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
    /// Count reps with Apple Watch motion during phone workouts (needs the Apple Watch source).
    @Published var countRepsWithWatch: Bool {
        didSet { defaults.set(countRepsWithWatch, forKey: Self.countRepsKey) }
    }
    /// Reps the watch has counted in the current set; nil when the watch isn't counting.
    @Published private(set) var watchReps: Int?
    /// Seconds from the set start to each rep the watch counted.
    private(set) var watchRepTimes: [Double] = []
    /// Peak speed of each rep the watch measured (m/s).
    private(set) var watchRepSpeeds: [Double] = []
    /// What the watch's rep counter last reported ("counting at 200 Hz", or why it can't count).
    @Published private(set) var watchRepStatus: String?
    /// What's happening with the watch before the first reading (or why nothing arrives).
    @Published private(set) var status: String? {
        didSet { if let status, status != oldValue { DiagnosticLog.shared.record("heart rate: \(status)") } }
    }

    let bluetooth: BluetoothHeartRateMonitor
    private var recorder = HeartRateRecorder()
    var workoutSamples: [HeartRateSample] { isRunning ? recorder.samples : [] }
    private let defaults: UserDefaults
    private let healthStore = HKHealthStore()
    private static let sourceKey = "heartRateSource"
    private static let countRepsKey = "countRepsWithWatch"
    /// Sends a live message to the watch app (set by AppModel).
    var sendToWatch: ([String: Any]) -> Void = { _ in }
    /// Sends "stop" to the watch (set by AppModel through the watch connection).
    var stopWatchRelay: () -> Void = {}
    /// Why the watch can't stream (not paired, app not installed), set by AppModel.
    var watchRelayProblem: () -> String? = { nil }
    /// Asks an already-open watch app to start measuring (activity type, location type), set by AppModel.
    var requestWatchRelay: (UInt, Int) -> Void = { _, _ in }
    private var watchConfiguration: HKWorkoutConfiguration?
    private var lastReading: Date?
    private var watchdog: Task<Void, Never>?
    /// The watch app is running and talking to us in this workout.
    private var watchLive = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.source = defaults.string(forKey: Self.sourceKey).flatMap(HeartRateSource.init(rawValue:)) ?? .off
        self.countRepsWithWatch = defaults.object(forKey: Self.countRepsKey) as? Bool ?? true
        self.bluetooth = BluetoothHeartRateMonitor(defaults: defaults)
        bluetooth.onReading = { [weak self] value in self?.receive(value) }
    }

    /// At the start of a workout: connect the strap, or open the watch app in heart-rate mode.
    func start(kind: SessionKind?) {
        guard source != .off else { return }
        recorder = HeartRateRecorder()
        watchLive = false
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
            watchConfiguration = configuration
            lastReading = nil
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

    /// If no reading arrives, retry once and then say what to check.
    private func startWatchdog() {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            for attempt in 0..<2 {
                try? await Task.sleep(for: .seconds(HeartRateRelay.patience))
                guard !Task.isCancelled, let self, self.isRunning, self.source == .appleWatch else { return }
                if let last = self.lastReading, Date().timeIntervalSince(last) < HeartRateRelay.patience { continue }
                if let problem = self.watchRelayProblem() {
                    self.status = problem
                    return
                }
                if attempt == 0 {
                    self.launchWatchApp()
                } else {
                    self.status = "No heart rate from Apple Watch. Open Arizona Fit on your watch and make sure it's unlocked and on your wrist."
                }
            }
        }
    }

    /// The watch app confirmed it's measuring.
    func watchDidStart() {
        guard isRunning, source == .appleWatch else { return }
        watchLive = true
        guard bpm == nil else { return }
        status = "Apple Watch is measuring…"
    }

    /// The watch app was opened during a workout: ask it to start if nothing is coming in.
    func watchBecameReachable() {
        guard isRunning, source == .appleWatch, bpm == nil else { return }
        launchWatchApp()
    }

    /// True when this exercise's reps can be counted by the watch right now.
    func canCountReps(exerciseID: String) -> Bool {
        guard isRunning, source == .appleWatch, countRepsWithWatch, watchLive,
              let exercise = ExerciseLibrary.bundled.exercise(id: exerciseID) else { return false }
        return RepCountProfile.forExercise(exercise) != nil
    }

    /// A rep set started on the phone: ask the watch to count it.
    func beginRepSet(exerciseID: String) {
        guard canCountReps(exerciseID: exerciseID) else { endRepSet(); return }
        watchReps = 0
        watchRepTimes = []
        watchRepSpeeds = []
        watchRepStatus = nil
        DiagnosticLog.shared.record("phone asked watch to count \(exerciseID)")
        sendToWatch([RepCountRelay.startKey: exerciseID])
    }

    /// The set ended (done, skipped, rest or pause).
    func endRepSet() {
        guard watchReps != nil else { return }
        watchReps = nil
        sendToWatch([RepCountRelay.stopKey: true])
    }

    func receiveRepStatus(_ status: String) {
        watchRepStatus = status
        DiagnosticLog.shared.record("watch reps: \(status)")
    }

    func receiveRepCount(_ count: Int, times: [Double] = [], speeds: [Double] = []) {
        guard watchReps != nil else { return }   // a late count from a set that already ended
        watchReps = count
        watchRepTimes = times
        watchRepSpeeds = speeds
    }

    /// A reading from either source.
    func receive(_ value: Double, at date: Date = Date()) {
        guard isRunning else { return }
        bpm = value
        lastReading = date
        if source == .appleWatch { watchLive = true }
        status = nil
        recorder.add(value, at: date)
    }

    /// At the end of a workout: disconnects and returns what was recorded.
    @discardableResult
    func stop() -> [HeartRateSample] {
        guard isRunning else { return [] }
        endRepSet()
        watchLive = false
        isRunning = false
        bpm = nil
        status = nil
        watchdog?.cancel()
        watchdog = nil
        watchConfiguration = nil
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
