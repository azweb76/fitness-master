import Foundation
import CoreMotion
import WatchKit

/// Counts reps from the watch's accelerometer and gyroscope (device motion, 50 Hz) during a set.
/// Runs while a workout session is active, so it keeps counting with the wrist down.
@MainActor
final class MotionRepTracker: ObservableObject {
    /// Reps counted in the current set; nil when not counting.
    @Published private(set) var count: Int?
    /// Seconds from the start of the set to each counted rep (for tempo and fatigue).
    private(set) var repTimes: [Double] = []
    /// Called on each new rep with the count and rep times (the relay sends them to the phone).
    var onRep: (Int, [Double]) -> Void = { _, _ in }
    private var setStart = Date()

    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "RepCounting"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    /// Touched only on `queue`.
    nonisolated(unsafe) private var counter: RepCounter?

    static var isAvailable: Bool { CMMotionManager().isDeviceMotionAvailable }

    /// Starts counting for an exercise. Returns false when the exercise can't be counted.
    @discardableResult
    func start(exerciseID: String) -> Bool {
        stop()
        guard manager.isDeviceMotionAvailable,
              let exercise = ExerciseLibrary.bundled.exercise(id: exerciseID),
              let profile = RepCountProfile.forExercise(exercise) else { return false }
        let fresh = RepCounter(profile: profile)
        queue.addOperation { [weak self] in self?.counter = fresh }
        count = 0
        repTimes = []
        setStart = Date()
        manager.deviceMotionUpdateInterval = 1.0 / 50
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
            guard let self, let motion, var counter = self.counter else { return }
            let reading = MotionReading(
                time: motion.timestamp,
                userAcceleration: MotionVector(x: motion.userAcceleration.x, y: motion.userAcceleration.y,
                                               z: motion.userAcceleration.z),
                gravity: MotionVector(x: motion.gravity.x, y: motion.gravity.y, z: motion.gravity.z))
            let counted = counter.add(reading)
            self.counter = counter
            guard counted else { return }
            let total = counter.count
            Task { @MainActor in
                guard self.count != nil else { return }
                self.count = total
                self.repTimes.append(Date().timeIntervalSince(self.setStart))
                self.onRep(total, self.repTimes)
            }
        }
        return true
    }

    /// Stops counting and returns the reps counted (nil if it wasn't counting).
    @discardableResult
    func stop() -> Int? {
        let total = count
        if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() }
        queue.addOperation { [weak self] in self?.counter = nil }
        count = nil
        return total
    }
}
