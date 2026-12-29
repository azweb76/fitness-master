import Foundation

enum CardioDistanceScore {
    struct Sample {
        let date: Date
        let beatsPerKilometer: Double
        let segment: Int
    }

    /// Estimated heartbeats per kilometer, stored in metric for consistent calculations.
    static func value(bpm: Double, seconds: TimeInterval, meters: Double) -> Double? {
        guard HeartRateStats.plausible.contains(bpm), seconds.isFinite, seconds > 0,
              meters.isFinite, meters > 0 else { return nil }
        return bpm * (seconds / 60) / (meters / 1000)
    }

    static func displayValue(_ beatsPerKilometer: Double, units: UnitSystem) -> String {
        let value = beatsPerKilometer * (units.splitMeters / 1000)
        return String(localized: "\(value, format: .number.precision(.fractionLength(0))) beats/\(units.distanceUnit)")
    }

    static func timeline(distance: [CardioDistanceInterval], heartRates: [HeartRateSample],
                         continuityTolerance: TimeInterval = 0) -> ([Sample], Double?) {
        var nextHeartRate = 0
        var scores: [Sample] = []
        var previous: CardioDistanceInterval?
        var segment = -1
        var weightedTotal = 0.0
        var pairedMeters = 0.0
        for sample in distance.sorted(by: { $0.end < $1.end }) {
            while nextHeartRate < heartRates.count, heartRates[nextHeartRate].date <= sample.end {
                nextHeartRate += 1
            }
            let prior = nextHeartRate > 0 ? heartRates[nextHeartRate - 1] : nil
            let upcoming = nextHeartRate < heartRates.count ? heartRates[nextHeartRate] : nil
            guard let score = prior.flatMap(sample.score(pairedWith:)) ?? upcoming.flatMap(sample.score(pairedWith:)) else {
                previous = nil
                continue
            }
            let continues = previous.map {
                $0.position == sample.position && abs(sample.start.timeIntervalSince($0.end)) <= continuityTolerance
            } ?? false
            if !continues { segment += 1 }
            scores.append(.init(date: sample.end, beatsPerKilometer: score, segment: segment))
            weightedTotal += score * sample.meters
            pairedMeters += sample.meters
            previous = sample
        }
        return (scores, pairedMeters > 0 ? weightedTotal / pairedMeters : nil)
    }
}

struct CardioDistanceInterval: Codable, Hashable, Sendable {
    let start: Date
    let end: Date
    let meters: Double
    let position: WorkoutPosition
    let heartRate: HeartRateSample?

    var seconds: TimeInterval { end.timeIntervalSince(start) }

    func score(pairedWith sample: HeartRateSample) -> Double? {
        let age = end.timeIntervalSince(sample.date)
        guard age < 10, age > -5 else { return nil }
        return CardioDistanceScore.value(bpm: sample.bpm, seconds: seconds, meters: meters)
    }
}

/// Converts cumulative machine or Watch readings into distance covered within one active set.
struct CardioDistanceRecorder {
    private(set) var intervals: [CardioDistanceInterval] = []
    private var previous: (meters: Double, date: Date, position: WorkoutPosition)?

    init(intervals: [CardioDistanceInterval] = []) { self.intervals = intervals }

    mutating func breakContinuity() { previous = nil }

    mutating func record(meters: Double, at date: Date, position: WorkoutPosition,
                         heartRate: HeartRateSample?, maximumGap: TimeInterval) {
        guard meters.isFinite, meters >= 0, previous.map({ date > $0.date }) ?? true else { return }
        if let previous, previous.position == position, meters >= previous.meters {
            let elapsed = date.timeIntervalSince(previous.date)
            if elapsed < 2 { return }
            if elapsed <= maximumGap, meters > previous.meters {
                intervals.append(.init(start: previous.date, end: date, meters: meters - previous.meters,
                                       position: position, heartRate: heartRate))
            }
        }
        previous = (meters, date, position)
    }

    func liveScore(position: WorkoutPosition, startedAt: Date, now: Date, heartRate: HeartRateSample?,
                   units: UnitSystem, maximumAge: TimeInterval = 5) -> LiveWorkoutScore? {
        guard let latest = intervals.last, latest.position == position, latest.start >= startedAt,
              let heartRate, heartRate.date.timeIntervalSince(latest.end) < maximumAge else { return nil }
        let validThrough = min(latest.end + maximumAge, heartRate.date + 10)
        guard now < validThrough else { return nil }
        var start = latest.end
        var meters = 0.0
        for interval in intervals.reversed() {
            guard interval.position == position, interval.end == start, interval.start >= startedAt else { break }
            meters += interval.meters
            start = interval.start
            if latest.end.timeIntervalSince(start) >= 10 { break }
        }
        guard let value = CardioDistanceScore.value(bpm: heartRate.bpm, seconds: latest.end.timeIntervalSince(start), meters: meters)
        else { return nil }
        return .distanceCardio(beatsPerKilometer: value, units: units, validThrough: validThrough)
    }
}
