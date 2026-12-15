import Foundation
@preconcurrency import CoreMotion
import WatchKit

/// Counts reps and measures rep speed from the watch's motion sensors during a set.
/// Uses high-rate batched motion (200 Hz, Apple Watch Series 8 / Ultra and later) when available,
/// otherwise 50 Hz device motion. Runs while a workout session is active, so it keeps going with the wrist down.
@MainActor
final class MotionRepTracker: ObservableObject {
    /// Reps counted in the current set; nil when not counting.
    @Published private(set) var count: Int?
    /// Seconds from the start of the set to each counted rep (for tempo and fatigue).
    private(set) var repTimes: [Double] = []
    /// Peak upward speed of each rep (m/s), for exercises that move the wrist with the weight.
    private(set) var repSpeeds: [Double] = []
    /// Called on each new rep with the count, rep times and rep speeds (the relay sends them to the phone).
    var onRep: (Int, [Double], [Double]) -> Void = { _, _, _ in }

    private let manager = CMMotionManager()
    private var batchedTask: Task<Void, Never>?
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "RepCounting"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    /// Per-set state, touched only on `queue`.
    private final class SetState: @unchecked Sendable {
        var counter: RepCounter
        let measuresSpeed: Bool
        let downsample: Int
        var sampleIndex = 0
        var firstTimestamp: TimeInterval?
        var samples: [BarSpeed.Sample] = []
        var repTimes: [Double] = []

        init(profile: RepCountProfile, downsample: Int) {
            counter = RepCounter(profile: profile)
            measuresSpeed = profile.signal == .vertical
            self.downsample = downsample
        }
    }

    nonisolated(unsafe) private var state: SetState?

    static var usesHighRateMotion: Bool {
        if #available(watchOS 10.0, *) { return CMBatchedSensorManager.isDeviceMotionSupported }
        return false
    }

    /// Starts counting for an exercise. Returns false when the exercise can't be counted.
    @discardableResult
    func start(exerciseID: String) -> Bool {
        stop()
        guard manager.isDeviceMotionAvailable || Self.usesHighRateMotion,
              let exercise = ExerciseLibrary.bundled.exercise(id: exerciseID),
              let profile = RepCountProfile.forExercise(exercise) else { return false }
        count = 0
        repTimes = []
        repSpeeds = []
        if #available(watchOS 10.0, *), CMBatchedSensorManager.isDeviceMotionSupported {
            let fresh = SetState(profile: profile, downsample: 4)   // 200 Hz in, 50 Hz to the counter
            queue.addOperation { [weak self] in self?.state = fresh }
            let batched = CMBatchedSensorManager()
            let queue = self.queue
            batchedTask = Task.detached { [weak self] in
                do {
                    for try await batch in batched.deviceMotionUpdates() {
                        if Task.isCancelled { break }
                        nonisolated(unsafe) let motions = batch
                        queue.addOperation { [weak self] in
                            for motion in motions { self?.process(motion) }
                        }
                    }
                } catch {
                    // Batched motion stopped (no workout session): nothing more to count.
                }
                batched.stopDeviceMotionUpdates()
            }
        } else {
            let fresh = SetState(profile: profile, downsample: 1)
            queue.addOperation { [weak self] in self?.state = fresh }
            manager.deviceMotionUpdateInterval = 1.0 / 50
            manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
                guard let motion else { return }
                self?.process(motion)
            }
        }
        DiagnosticLog.shared.record("watch counting \(exerciseID) (\(Self.usesHighRateMotion ? "200" : "50") Hz)")
        return true
    }

    /// On `queue`: one motion reading.
    nonisolated private func process(_ motion: CMDeviceMotion) {
        guard let state else { return }
        let first = state.firstTimestamp ?? motion.timestamp
        state.firstTimestamp = first
        let time = motion.timestamp - first
        let reading = MotionReading(
            time: motion.timestamp,
            userAcceleration: MotionVector(x: motion.userAcceleration.x, y: motion.userAcceleration.y, z: motion.userAcceleration.z),
            gravity: MotionVector(x: motion.gravity.x, y: motion.gravity.y, z: motion.gravity.z))
        if state.measuresSpeed, state.samples.count < 60_000 {
            let g = reading.gravity.length
            let up = g > 0.1 ? -reading.userAcceleration.dot(reading.gravity * (1 / g)) : 0
            state.samples.append(BarSpeed.Sample(time: time, acceleration: up * BarSpeed.gravity))
        }
        state.sampleIndex += 1
        guard state.sampleIndex % state.downsample == 0 else { return }
        guard state.counter.add(reading) else { return }
        state.repTimes.append(time)
        let total = state.counter.count
        let times = state.repTimes
        let speeds = state.measuresSpeed ? BarSpeed.peakVelocities(state.samples, repTimes: times) : []
        Task { @MainActor [weak self] in
            guard let self, self.count != nil else { return }
            self.count = total
            self.repTimes = times
            self.repSpeeds = speeds
            self.onRep(total, times, speeds)
        }
    }

    /// Stops counting and returns the reps counted (nil if it wasn't counting).
    @discardableResult
    func stop() -> Int? {
        let total = count
        if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() }
        batchedTask?.cancel()
        batchedTask = nil
        queue.addOperation { [weak self] in self?.state = nil }
        if let total { DiagnosticLog.shared.record("watch counted \(total) reps") }
        count = nil
        return total
    }
}
