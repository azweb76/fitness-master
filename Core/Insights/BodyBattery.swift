import Foundation

/// A live 0–100 energy level for today.
///
/// It charges overnight (the morning charge comes from readiness: sleep, HRV and resting heart rate
/// against your own normal) and drains through the day:
/// - a steady trickle for every hour awake,
/// - workouts, harder the higher the heart rate,
/// - time outside workouts with a clearly raised heart rate (busy, on your feet or stressed).
///
/// Apple Health has no all-day stress reading, so the drain is an estimate.
struct BodyBattery: Hashable, Sendable {
    /// A workout from any source, for the drain.
    struct Activity: Hashable, Sendable {
        var title: String
        var start: Date
        var end: Date
        var averageHeartRate: Double?
    }

    /// Something that used energy, for the breakdown list.
    struct Drain: Hashable, Identifiable, Sendable {
        enum Kind: String, Sendable { case awake, workout, raisedHeartRate }
        var kind: Kind
        var title: String
        var date: Date
        var amount: Int
        var id: String { "\(kind.rawValue)-\(title)-\(date.timeIntervalSince1970)" }
    }

    struct Point: Hashable, Sendable {
        var date: Date
        var level: Double
    }

    enum Level: String, Sendable {
        case low, medium, high

        var title: String {
            switch self {
            case .low: return "Running low"
            case .medium: return "Train as planned"
            case .high: return "Plenty left"
            }
        }

        var advice: String {
            switch self {
            case .low: return "Keep today light: a walk, mobility or an easy session. Sleep is what recharges you."
            case .medium: return "Enough in the tank for today's plan."
            case .high: return "A good time for a hard session or a record attempt."
            }
        }
    }

    /// Where you started the day.
    var morningCharge: Int
    /// Where you are now.
    var current: Int
    var drains: [Drain]
    /// The level from waking up until now, every 15 minutes.
    var timeline: [Point]
    /// What set the morning charge ("HRV 12% above your normal").
    var chargeFactors: [String]

    var level: Level { Self.level(for: current) }
    var used: Int { max(morningCharge - current, 0) }

    static func level(for value: Int) -> Level {
        value < 35 ? .low : value >= 65 ? .high : .medium
    }

    // MARK: Tuning

    /// Points per hour awake.
    static let awakeDrainPerHour = 2.5
    /// Points per workout minute at the easiest and the hardest effort.
    static let workoutDrainRange = 0.1...0.6
    /// Points per workout minute when the heart rate is unknown.
    static let workoutDrainNoHeartRate = 0.3
    /// Points per minute with the heart rate this far above resting, outside workouts.
    static let raisedDrainPerMinute = 0.12
    static let raisedThresholdAboveResting = 30.0
    static let floor = 5.0

    /// Morning charge from readiness. A normal morning (readiness 50) starts at 70; a great one at 100.
    static func morningCharge(readiness: Readiness?) -> Int {
        guard let readiness else { return 70 }
        return Int((40 + Double(readiness.score) * 0.6).rounded())
    }

    /// Points per minute of a workout at `averageHeartRate`, using heart-rate reserve.
    static func workoutDrainPerMinute(averageHeartRate: Double?, restingHeartRate: Double?, maxHeartRate: Double?) -> Double {
        guard let average = averageHeartRate, average > 0 else { return workoutDrainNoHeartRate }
        let rest = restingHeartRate ?? 60
        let top = maxHeartRate ?? 185
        guard top > rest + 20 else { return workoutDrainNoHeartRate }
        let reserve = min(max((average - rest) / (top - rest), 0), 1)
        return workoutDrainRange.lowerBound + reserve * (workoutDrainRange.upperBound - workoutDrainRange.lowerBound)
    }

    /// Today's battery. `wake` is when you woke (nil: 7 AM); readings before it are ignored.
    static func compute(readiness: Readiness?, wake: Date?, now: Date, activities: [Activity],
                        heartRate: [HeartRateSample], restingHeartRate: Double?, maxHeartRate: Double?,
                        calendar: Calendar = .current) -> BodyBattery {
        let start = min(wake ?? calendar.date(bySettingHour: 7, minute: 0, second: 0, of: now) ?? now, now)
        let charge = Double(morningCharge(readiness: readiness))
        let todays = activities
            .filter { $0.end > start && $0.start < now }
            .sorted { $0.start < $1.start }

        // Drain per minute, as (start, end, points per minute) spans.
        var spans: [(start: Date, end: Date, rate: Double)] = []
        var drains: [Drain] = []

        for activity in todays {
            let from = max(activity.start, start), to = min(activity.end, now)
            let rate = workoutDrainPerMinute(averageHeartRate: activity.averageHeartRate,
                                             restingHeartRate: restingHeartRate, maxHeartRate: maxHeartRate)
            spans.append((from, to, rate))
            let amount = Int((to.timeIntervalSince(from) / 60 * rate).rounded())
            if amount > 0 { drains.append(Drain(kind: .workout, title: activity.title, date: from, amount: amount)) }
        }

        // Raised heart rate outside workouts: each reading counts until the next one, at most 10 minutes.
        let threshold = (restingHeartRate ?? 65) + raisedThresholdAboveResting
        let readings = heartRate.filter { $0.date >= start && $0.date <= now }.sorted { $0.date < $1.date }
        var raisedMinutes = 0.0
        for (index, sample) in readings.enumerated() where sample.bpm >= threshold {
            guard !todays.contains(where: { sample.date >= $0.start && sample.date <= $0.end }) else { continue }
            let next = index + 1 < readings.count ? readings[index + 1].date : now
            let end = min(next, sample.date.addingTimeInterval(600))
            guard end > sample.date else { continue }
            spans.append((sample.date, end, raisedDrainPerMinute))
            raisedMinutes += end.timeIntervalSince(sample.date) / 60
        }
        let raisedAmount = Int((raisedMinutes * raisedDrainPerMinute).rounded())
        if raisedAmount > 0 {
            drains.append(Drain(kind: .raisedHeartRate, title: "Raised heart rate, \(Int(raisedMinutes.rounded())) min",
                                date: start, amount: raisedAmount))
        }

        let awakeHours = now.timeIntervalSince(start) / 3600
        let awakeAmount = Int((awakeHours * awakeDrainPerHour).rounded())
        if awakeAmount > 0 {
            drains.append(Drain(kind: .awake, title: String(format: "Awake %.1f h", awakeHours), date: start, amount: awakeAmount))
        }

        // Walk the day in 15-minute steps.
        func drained(until date: Date) -> Double {
            var total = date.timeIntervalSince(start) / 3600 * awakeDrainPerHour
            for span in spans where span.start < date {
                total += min(span.end, date).timeIntervalSince(span.start) / 60 * span.rate
            }
            return total
        }
        var timeline: [Point] = []
        var step = start
        while step < now {
            timeline.append(Point(date: step, level: max(charge - drained(until: step), floor)))
            step = step.addingTimeInterval(900)
        }
        let current = max(charge - drained(until: now), floor)
        timeline.append(Point(date: now, level: current))

        return BodyBattery(morningCharge: Int(charge), current: Int(current.rounded()),
                           drains: drains.sorted { $0.amount > $1.amount },
                           timeline: timeline, chargeFactors: readiness?.factors ?? [])
    }
}
