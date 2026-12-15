import Foundation

/// One night or morning of recovery data from Apple Health.
struct RecoveryDay: Codable, Hashable, Sendable {
    var day: Date
    /// Heart rate variability (SDNN, ms), the day's average.
    var hrv: Double?
    var restingHeartRate: Double?
    /// Hours asleep the night before.
    var sleepHours: Double?
}

/// A 0–100 readiness score from HRV, resting heart rate and sleep compared with your own recent normal.
struct Readiness: Hashable, Sendable {
    enum Level: String, Sendable {
        case low, normal, high

        var title: String {
            switch self {
            case .low: return "Take it easier"
            case .normal: return "Train as planned"
            case .high: return "Ready to push"
            }
        }

        var advice: String {
            switch self {
            case .low: return "Your body shows signs of strain. Lighter weights, fewer sets or a walk will help you recover."
            case .normal: return "You're close to your usual. Follow today's plan."
            case .high: return "You're well recovered. A good day to go for a record or add a set."
            }
        }
    }

    var score: Int
    var level: Level
    /// What drove the score, in plain words ("HRV 12% above your normal").
    var factors: [String]

    /// Nil when today has none of the three signals.
    /// `history` is earlier days (up to 30) used as the baseline.
    static func score(today: RecoveryDay, history: [RecoveryDay]) -> Readiness? {
        var parts: [(score: Double, weight: Double)] = []
        var factors: [String] = []

        if let hrv = today.hrv, let normal = median(history.compactMap(\.hrv)), normal > 0 {
            let change = hrv / normal - 1                    // higher HRV = better
            parts.append((50 + clamp(change / 0.3) * 50, 0.4))
            factors.append("HRV \(percentText(change)) your normal")
        }
        if let rhr = today.restingHeartRate, let normal = median(history.compactMap(\.restingHeartRate)), normal > 0 {
            let change = rhr / normal - 1                    // lower resting HR = better
            parts.append((50 - clamp(change / 0.1) * 50, 0.3))
            factors.append("Resting heart rate \(percentText(change)) your normal")
        }
        if let sleep = today.sleepHours {
            // 8 h or more is full marks; 5 h or less is the bottom.
            parts.append((clamp((sleep - 6.5) / 1.5) * 50 + 50, 0.3))
            factors.append(String(format: "%.1f h of sleep", sleep))
        }
        guard !parts.isEmpty else { return nil }
        let totalWeight = parts.reduce(0) { $0 + $1.weight }
        let value = Int((parts.reduce(0) { $0 + $1.score * $1.weight } / totalWeight).rounded())
        let score = min(max(value, 0), 100)
        let level: Level = score < 40 ? .low : score >= 70 ? .high : .normal
        return Readiness(score: score, level: level, factors: factors)
    }

    private static func clamp(_ x: Double) -> Double { min(max(x, -1), 1) }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    private static func percentText(_ change: Double) -> String {
        let percent = Int((abs(change) * 100).rounded())
        if percent == 0 { return "at" }
        return "\(percent)% \(change > 0 ? "above" : "below")"
    }
}
