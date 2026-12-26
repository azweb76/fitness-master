import Foundation

/// One heart-rate reading.
struct HeartRateSample: Codable, Hashable, Sendable {
    var date: Date
    var bpm: Double
}

/// Average, highest and lowest heart rate over a workout.
struct HeartRateStats: Codable, Hashable, Sendable {
    var average: Double
    var max: Double
    var min: Double

    /// Ignores impossible readings (sensor glitches). Nil when nothing is left.
    init?(samples: [HeartRateSample]) {
        let values = samples.map(\.bpm).filter { HeartRateStats.plausible.contains($0) }
        guard let low = values.min(), let high = values.max() else { return nil }
        average = values.reduce(0, +) / Double(values.count)
        max = high
        min = low
    }

    init(average: Double, max: Double, min: Double) {
        self.average = average
        self.max = max
        self.min = min
    }

    static let plausible: ClosedRange<Double> = 30...230
}

/// Where live heart rate comes from during a phone workout.
enum HeartRateSource: String, CaseIterable, Codable, Hashable, Sendable {
    case off, appleWatch, bluetooth

    var title: String {
        switch self {
        case .off: return "Off"
        case .appleWatch: return "Apple Watch"
        case .bluetooth: return "Bluetooth sensor"
        }
    }
}

/// Bluetooth LE Heart Rate Measurement (characteristic 0x2A37, service 0x180D).
enum HeartRateMeasurement {
    static let serviceUUID = "180D"
    static let measurementUUID = "2A37"

    /// Flags bit 0: heart rate is UInt16 (little-endian) instead of UInt8.
    static func bpm(from bytes: [UInt8]) -> Int? {
        guard let flags = bytes.first else { return nil }
        if flags & 0x01 == 0 {
            guard bytes.count >= 2 else { return nil }
            return Int(bytes[1])
        }
        guard bytes.count >= 3 else { return nil }
        return Int(bytes[1]) | (Int(bytes[2]) << 8)
    }
}

/// Collects live readings during a workout, keeping one every few seconds.
struct HeartRateRecorder: Sendable {
    private(set) var samples: [HeartRateSample] = []
    var minimumSpacing: TimeInterval = 2

    mutating func add(_ bpm: Double, at date: Date) {
        guard HeartRateStats.plausible.contains(bpm) else { return }
        if let last = samples.last, date.timeIntervalSince(last.date) < minimumSpacing { return }
        samples.append(HeartRateSample(date: date, bpm: bpm))
    }

    var stats: HeartRateStats? { HeartRateStats(samples: samples) }
}

/// Messages between the phone and the watch for streaming heart rate.
enum HeartRateRelay {
    static let bpmKey = "liveHeartRate"
    static let sampleDateKey = "liveHeartRateDate"
    static let stopKey = "stopHeartRateRelay"
    /// Phone -> watch: start measuring (value: HKWorkoutActivityType raw value). Used when the watch app is open
    /// or reachable, in addition to HKHealthStore.startWatchApp.
    static let startKey = "startHeartRateRelay"
    static let locationKey = "heartRateRelayLocation"
    /// Watch -> phone: the watch app has started measuring (so the phone can say so before the first reading).
    static let startedKey = "heartRateRelayStarted"
    /// Seconds without a reading before the phone explains what to check.
    static let patience: TimeInterval = 20

    static func message(for sample: HeartRateSample) -> [String: Any] {
        [bpmKey: sample.bpm, sampleDateKey: sample.date]
    }

    static func sample(from message: [String: Any], receivedAt: Date = Date()) -> HeartRateSample? {
        guard let bpm = message[bpmKey] as? Double else { return nil }
        return HeartRateSample(date: message[sampleDateKey] as? Date ?? receivedAt, bpm: bpm)
    }
}
