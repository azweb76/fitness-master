import Foundation

/// Read on demand for a single imported workout. None of these series are persisted by Arizona Fit.
struct HealthWorkoutMetrics {
    struct Reading {
        let interval: DateInterval
        let value: Double
    }

    struct Point {
        let date: Date
        let value: Double
        let segment: Int
    }

    let heartRate: [HeartRateSample]
    let activeIntervals: [DateInterval]
    let distance: [CardioDistanceInterval]
    let speed: [Point]
    let power: [Point]
    let cadence: [Point]
    let averagePower: Double?
    let peakPower: Double?

    init(heartRate: [Reading], distance: [Reading], speed: [Reading], power: [Reading],
         activeIntervals: [DateInterval], cadence: [Reading] = [], averagePower: Double? = nil, peakPower: Double? = nil) {
        self.activeIntervals = activeIntervals
        var beats: [Date: Double] = [:]
        for sample in heartRate where HeartRateStats.plausible.contains(sample.value) && sample.interval.duration <= 60 {
            if activeIntervals.contains(where: { $0.contains(sample.interval.start) && $0.contains(sample.interval.end) }) {
                beats[sample.interval.end] = sample.value
            }
        }
        self.heartRate = beats.map { HeartRateSample(date: $0.key, bpm: $0.value) }.sorted { $0.date < $1.date }

        var lastEnd = Date.distantPast
        let intervals: [CardioDistanceInterval] = distance.sorted { $0.interval.start < $1.interval.start }.compactMap { sample in
            guard sample.value.isFinite, sample.value > 0, sample.interval.duration > 0, sample.interval.duration <= 60,
                  sample.interval.start >= lastEnd,
                  let index = activeIntervals.firstIndex(where: { $0.contains(sample.interval.start) && $0.contains(sample.interval.end) })
            else { return nil }
            lastEnd = sample.interval.end
            return .init(start: sample.interval.start, end: sample.interval.end, meters: sample.value,
                         position: .init(block: index, set: 0), heartRate: nil)
        }
        // A recording with one distance total does not provide a distance timeline.
        self.distance = intervals.count > 1 ? intervals : []
        let recordedSpeed = Self.points(speed, activeIntervals: activeIntervals)
        self.speed = recordedSpeed.isEmpty ? Self.distancePoints(self.distance) { $0.meters / $0.seconds } : recordedSpeed
        self.power = Self.points(power, activeIntervals: activeIntervals)
        self.cadence = Self.points(cadence, activeIntervals: activeIntervals)
        self.averagePower = averagePower ?? (self.power.isEmpty ? nil : self.power.reduce(0) { $0 + $1.value } / Double(self.power.count))
        self.peakPower = peakPower ?? self.power.map(\.value).max()
    }

    var distanceTimeline: [Point] {
        Self.distanceTimeline(distance)
    }

    static func distanceTimeline(_ distance: [CardioDistanceInterval]) -> [Point] {
        var meters = 0.0
        return Self.distancePoints(distance) { interval in
            meters += interval.meters
            return meters
        }
    }

    static func heartRateTimeline(_ groups: [[HeartRateSample]]) -> [Point] {
        let intervals = groups.compactMap { group -> DateInterval? in
            guard let first = group.first, let last = group.last else { return nil }
            return DateInterval(start: first.date, end: last.date)
        }
        let readings = groups.flatMap { $0 }.map { Reading(interval: DateInterval(start: $0.date, duration: 0), value: $0.bpm) }
        return points(readings, activeIntervals: intervals)
    }

    var cardioScore: (points: [CardioDistanceScore.Sample], value: Double?) {
        CardioDistanceScore.timeline(distance: distance, heartRates: heartRate, continuityTolerance: 2)
    }

    func zones(maxHeartRate: Double?) -> HeartRateSummary? {
        guard let maxHeartRate, maxHeartRate.isFinite, maxHeartRate > 0 else { return nil }
        var totals: [Int: Double] = [:]
        for interval in activeIntervals {
            let readings = heartRate.filter { interval.contains($0.date) }
            for (zone, seconds) in HeartRateAnalysis.timeInZones(readings, maxHeartRate: maxHeartRate) {
                totals[zone, default: 0] += seconds
            }
        }
        return totals.isEmpty ? nil : HeartRateSummary(zoneSeconds: totals, recoveryBpm: nil)
    }

    private static func points(_ readings: [Reading], activeIntervals: [DateInterval]) -> [Point] {
        var last: (date: Date, interval: Int)?
        var segment = -1
        return readings.sorted { $0.interval.end < $1.interval.end }.compactMap { reading in
            let date = reading.interval.end
            guard reading.value.isFinite, reading.value >= 0, reading.interval.duration <= 60,
                  date != last?.date,
                  let index = activeIntervals.firstIndex(where: { $0.contains(reading.interval.start) && $0.contains(date) })
            else { return nil }
            if last.map({ $0.interval != index || date.timeIntervalSince($0.date) > 15 }) ?? true { segment += 1 }
            last = (date, index)
            return Point(date: date, value: reading.value, segment: segment)
        }
    }

    static func distancePoints(_ distance: [CardioDistanceInterval], value: (CardioDistanceInterval) -> Double) -> [Point] {
        var previous: CardioDistanceInterval?
        var segment = -1
        return distance.sorted { $0.end < $1.end }.map { interval in
            let continues = previous.map { $0.position == interval.position && interval.start.timeIntervalSince($0.end) <= 2 } ?? false
            if !continues { segment += 1 }
            previous = interval
            return Point(date: interval.end, value: value(interval), segment: segment)
        }
    }
}
