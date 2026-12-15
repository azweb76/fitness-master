import Foundation

/// A 3-axis value from the watch's motion sensors (device frame).
struct MotionVector: Hashable, Sendable {
    var x: Double
    var y: Double
    var z: Double

    static let zero = MotionVector(x: 0, y: 0, z: 0)

    func dot(_ other: MotionVector) -> Double { x * other.x + y * other.y + z * other.z }
    var length: Double { dot(self).squareRoot() }
    static func + (a: MotionVector, b: MotionVector) -> MotionVector { .init(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    static func - (a: MotionVector, b: MotionVector) -> MotionVector { .init(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
    static func * (a: MotionVector, k: Double) -> MotionVector { .init(x: a.x * k, y: a.y * k, z: a.z * k) }
    subscript(axis: Int) -> Double { axis == 0 ? x : axis == 1 ? y : z }
}

/// One device-motion reading (CMDeviceMotion on the watch): acceleration without gravity, and gravity, in g.
struct MotionReading: Sendable {
    var time: TimeInterval
    var userAcceleration: MotionVector
    var gravity: MotionVector
}

/// How an exercise shows up on the wrist.
enum RepSignal: String, Codable, Sendable {
    /// The wrist moves up and down (squats, curls, presses, rows, swings).
    case vertical
    /// The hands stay planted and the forearm tilts (push-ups): follow the change in gravity's direction.
    case tilt
}

/// Rep detection settings for one exercise.
struct RepCountProfile: Hashable, Sendable {
    var signal: RepSignal
    /// Smallest swing (g for vertical, gravity change for tilt) that can count as a rep.
    var minAmplitude: Double
    /// Reps faster than this are noise.
    var minRepSeconds: Double

    static let vertical = RepCountProfile(signal: .vertical, minAmplitude: 0.06, minRepSeconds: 0.7)
    static let tilt = RepCountProfile(signal: .tilt, minAmplitude: 0.035, minRepSeconds: 0.8)

    /// Nil for exercises the watch can't count (holds, cardio, mobility, most core work).
    static func forExercise(_ exercise: Exercise) -> RepCountProfile? {
        guard exercise.metric == .reps, exercise.kind == .strength || exercise.pattern == .conditioning else { return nil }
        switch exercise.pattern {
        case .push:
            // Floor push-ups keep the hands still; pressing with dumbbells moves the wrist.
            return exercise.isBodyweight ? .tilt : .vertical
        case .pull, .squat, .hinge, .lunge, .conditioning:
            return .vertical
        case .core, .locomotion, .mobility:
            return nil
        }
    }
}

/// Counts reps from a stream of motion readings (about 50 per second).
///
/// The reading is reduced to one number (vertical acceleration, or the forearm's tilt), smoothed,
/// and its slow drift removed. A rep is one full swing: down past a threshold, then up past it.
/// The threshold follows the size of recent swings, so light and heavy movements both count,
/// and small jiggles between reps don't.
struct RepCounter: Sendable {
    let profile: RepCountProfile
    private(set) var count = 0

    private var smoothed = 0.0
    private var baseline = 0.0
    private var amplitude = 0.0
    private var armed = false
    private var lastRep: TimeInterval?
    private var started = false
    // Tilt: the resting gravity direction and the axis that moves the most.
    private var gravityBaseline = MotionVector.zero
    private var axisSpread = MotionVector.zero
    private var axis = 0

    init(profile: RepCountProfile) {
        self.profile = profile
    }

    /// Adds a reading; returns true when it completes a rep.
    @discardableResult
    mutating func add(_ reading: MotionReading) -> Bool {
        let raw = signal(for: reading)
        if !started {
            started = true
            smoothed = raw
            baseline = raw
        }
        smoothed += 0.25 * (raw - smoothed)        // ~4-sample low-pass: removes buzz
        baseline += 0.02 * (smoothed - baseline)   // ~1 s drift
        let value = smoothed - baseline
        amplitude = max(amplitude * 0.995, abs(value))
        let threshold = max(profile.minAmplitude, 0.4 * amplitude)

        if value < -threshold {
            armed = true
        } else if armed, value > threshold {
            armed = false
            if let lastRep, reading.time - lastRep < profile.minRepSeconds { return false }
            lastRep = reading.time
            count += 1
            return true
        }
        return false
    }

    private mutating func signal(for reading: MotionReading) -> Double {
        switch profile.signal {
        case .vertical:
            // Acceleration along "up" (opposite gravity).
            let g = reading.gravity.length
            guard g > 0.1 else { return 0 }
            return -reading.userAcceleration.dot(reading.gravity * (1 / g))
        case .tilt:
            if !started { gravityBaseline = reading.gravity }
            gravityBaseline = gravityBaseline + (reading.gravity - gravityBaseline) * 0.01
            let change = reading.gravity - gravityBaseline
            axisSpread = MotionVector(x: axisSpread.x * 0.99 + abs(change.x) * 0.01,
                                      y: axisSpread.y * 0.99 + abs(change.y) * 0.01,
                                      z: axisSpread.z * 0.99 + abs(change.z) * 0.01)
            let widest = (0..<3).max { axisSpread[$0] < axisSpread[$1] } ?? 0
            // Switch axis only when another is clearly better, so the sign doesn't flip mid-set.
            if axisSpread[widest] > axisSpread[axis] * 1.5 { axis = widest }
            return reading.gravity[axis]
        }
    }
}

/// Live rep-count messages between the phone and the watch during a phone workout.
enum RepCountRelay {
    /// Phone -> watch: a rep set started (value: exercise id).
    static let startKey = "repCountStart"
    /// Phone -> watch: the set ended.
    static let stopKey = "repCountStop"
    /// Watch -> phone: reps counted so far.
    static let repsKey = "repCount"
    /// Watch -> phone: seconds from the set start to each counted rep.
    static let repTimesKey = "repTimes"
    /// Watch -> phone: peak upward speed of each rep (m/s).
    static let repSpeedsKey = "repSpeeds"
    /// Watch -> phone: what the counter is doing ("counting at 200 Hz", or why it can't count).
    static let statusKey = "repCountStatus"
}
