import Foundation

/// Tempo and fatigue within a set, from the times the watch counted each rep.
struct RepQuality: Hashable, Sendable {
    /// Average seconds per rep.
    var averageRepSeconds: Double
    /// How much slower the last third of reps were than the first third (0.2 = 20% slower).
    var slowdown: Double
    /// Spread of rep times (coefficient of variation); lower is steadier.
    var variability: Double

    /// `repTimes` are seconds from the start of the set to each counted rep. Needs at least 4 reps.
    init?(repTimes: [Double]) {
        let times = repTimes.sorted()
        guard times.count >= 4 else { return nil }
        let durations = zip(times, times.dropFirst()).map { $1 - $0 }.filter { $0 > 0 }
        guard durations.count >= 3 else { return nil }
        let mean = durations.reduce(0, +) / Double(durations.count)
        let third = max(durations.count / 3, 1)
        let early = durations.prefix(third).reduce(0, +) / Double(third)
        let late = durations.suffix(third).reduce(0, +) / Double(third)
        let variance = durations.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(durations.count)
        averageRepSeconds = mean
        slowdown = early > 0 ? late / early - 1 : 0
        variability = mean > 0 ? variance.squareRoot() / mean : 0
    }

    /// Plain-language read of the set.
    var summary: String {
        let tempo = String(format: "%.1f s per rep", averageRepSeconds)
        switch slowdown {
        case 0.35...: return "\(tempo). Reps slowed a lot by the end: close to failure, or the weight is heavy."
        case 0.15..<0.35: return "\(tempo). Reps slowed toward the end: a good, hard set."
        case ..<(-0.1): return "\(tempo). You sped up as you went: you likely had more reps in you."
        default: return "\(tempo). Steady pace throughout: there's room to add weight or reps."
        }
    }
}
