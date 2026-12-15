import Foundation

/// Time in each heart-rate zone and how fast heart rate falls after effort.
enum HeartRateAnalysis {
    /// Seconds in zones 1–5 (see HeartRateZones). Each sample counts until the next one (gaps over 30 s are cut to 5 s).
    static func timeInZones(_ samples: [HeartRateSample], maxHeartRate: Double) -> [Int: Double] {
        let sorted = samples.filter { HeartRateStats.plausible.contains($0.bpm) }.sorted { $0.date < $1.date }
        guard maxHeartRate > 0, sorted.count > 1 else { return [:] }
        var seconds: [Int: Double] = [:]
        for (sample, next) in zip(sorted, sorted.dropFirst()) {
            var gap = next.date.timeIntervalSince(sample.date)
            if gap > 30 { gap = 5 }
            let zone = HeartRateZones.zone(averageHeartRate: sample.bpm, maxHeartRate: maxHeartRate)
            seconds[zone, default: 0] += gap
        }
        return seconds
    }

    /// Heart-rate recovery: average drop in bpm during the first `window` seconds after each effort ends.
    /// Efforts are set end times; drops are only measured when the peak (last 15 s of the set) was at least 100 bpm.
    static func recovery(_ samples: [HeartRateSample], effortEnds: [Date], window: TimeInterval = 60) -> Double? {
        let sorted = samples.filter { HeartRateStats.plausible.contains($0.bpm) }.sorted { $0.date < $1.date }
        guard !sorted.isEmpty else { return nil }
        var drops: [Double] = []
        for end in effortEnds {
            let peak = sorted.filter { $0.date <= end && $0.date >= end.addingTimeInterval(-15) }.map(\.bpm).max()
            let after = sorted.filter { $0.date > end.addingTimeInterval(window - 15) && $0.date <= end.addingTimeInterval(window + 15) }
            guard let peak, peak >= 100, let low = after.map(\.bpm).min() else { continue }
            drops.append(peak - low)
        }
        guard !drops.isEmpty else { return nil }
        return drops.reduce(0, +) / Double(drops.count)
    }
}

/// What's saved with a workout so trends don't need to re-read every heart-rate sample.
struct HeartRateSummary: Codable, Hashable, Sendable {
    /// Seconds per zone, keys 1–5.
    var zoneSeconds: [Int: Double]
    /// Average bpm drop 60 s after a set, when measurable.
    var recoveryBpm: Double?

    init(zoneSeconds: [Int: Double], recoveryBpm: Double?) {
        self.zoneSeconds = zoneSeconds
        self.recoveryBpm = recoveryBpm
    }

    init?(samples: [HeartRateSample], maxHeartRate: Double?, setEnds: [Date]) {
        guard let maxHeartRate else { return nil }
        let zones = HeartRateAnalysis.timeInZones(samples, maxHeartRate: maxHeartRate)
        let recovery = HeartRateAnalysis.recovery(samples, effortEnds: setEnds)
        guard !zones.isEmpty || recovery != nil else { return nil }
        self.init(zoneSeconds: zones, recoveryBpm: recovery)
    }
}
