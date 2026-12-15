import Foundation

/// Rep speed from the watch's vertical acceleration (velocity-based training).
/// The wrist moves with the weight in curls, presses, rows, squats and deadlifts, so the wrist's
/// upward speed approximates bar speed. Push-ups (hands planted) can't be measured this way.
enum BarSpeed {
    /// One vertical-acceleration reading: seconds from the set start, and m/s² upward (gravity removed).
    struct Sample: Hashable, Sendable {
        var time: Double
        var acceleration: Double
    }

    static let gravity = 9.80665

    /// Peak upward speed (m/s) of each rep. `repTimes` are when reps were counted (seconds from set start).
    /// Velocity is integrated from acceleration, then drift is removed by subtracting a moving average
    /// one rep long (the wrist ends each rep where it started, so average velocity is about zero).
    static func peakVelocities(_ samples: [Sample], repTimes: [Double]) -> [Double] {
        let sorted = samples.sorted { $0.time < $1.time }
        let reps = repTimes.sorted()
        guard sorted.count > 10, reps.count >= 2 else { return [] }
        var velocity = [Double](repeating: 0, count: sorted.count)
        for i in 1..<sorted.count {
            let dt = min(sorted[i].time - sorted[i - 1].time, 0.1)
            velocity[i] = velocity[i - 1] + (sorted[i].acceleration + sorted[i - 1].acceleration) / 2 * dt
        }
        let repLength = (reps.last! - reps.first!) / Double(reps.count - 1)
        let detrended = subtractMovingAverage(velocity, times: sorted.map(\.time), window: max(repLength, 0.5))

        // Each rep owns the time from halfway after the previous rep to halfway before the next.
        var result: [Double] = []
        for (index, rep) in reps.enumerated() {
            let start = index == 0 ? rep - repLength : (reps[index - 1] + rep) / 2
            let end = index == reps.count - 1 ? rep + repLength / 2 : (rep + reps[index + 1]) / 2
            let peak = zip(sorted, detrended).filter { $0.0.time >= start && $0.0.time < end }.map(\.1).max() ?? 0
            result.append(max(peak, 0))
        }
        return result
    }

    /// Drop from the fastest of the first two reps to the last rep (0.2 = 20% slower): a fatigue marker.
    static func velocityLoss(_ velocities: [Double]) -> Double? {
        guard velocities.count >= 3, let best = velocities.prefix(2).max(), best > 0, let last = velocities.last else { return nil }
        return max(0, 1 - last / best)
    }

    private static func subtractMovingAverage(_ values: [Double], times: [Double], window: Double) -> [Double] {
        var result = values
        var low = 0, high = 0
        var sum = 0.0
        for i in values.indices {
            while high < values.count, times[high] <= times[i] + window / 2 { sum += values[high]; high += 1 }
            while times[low] < times[i] - window / 2 { sum -= values[low]; low += 1 }
            result[i] = values[i] - sum / Double(high - low)
        }
        return result
    }
}
