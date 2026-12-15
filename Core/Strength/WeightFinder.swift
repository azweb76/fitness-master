import Foundation

/// Finds the right working weight for a lift from a short calibration:
/// one all-out set at a weight you could lift about 10 times, then (optionally) two more sets
/// after 90 seconds of rest at the same weight. The first set estimates your 1-rep max; the
/// drop in reps across sets shows whether the weight suits volume work.
enum WeightFinder {
    struct CalibrationSet: Hashable, Sendable {
        var reps: Int
        /// "How many more could you have done?" 0…3 (3 means 3 or more). Nil when not asked.
        var repsInReserve: Int?
        /// Velocity loss across the set from the watch (0…1), when measured.
        var velocityLoss: Double?
        /// Seconds from the start of the set to each rep the watch counted.
        var repTimes: [Double]?

        init(reps: Int, repsInReserve: Int? = nil, velocityLoss: Double? = nil, repTimes: [Double]? = nil) {
            self.reps = reps
            self.repsInReserve = repsInReserve
            self.velocityLoss = velocityLoss
            self.repTimes = repTimes
        }

        /// Seconds each rep took (the first counts from the start of the set).
        var repDurations: [Double] {
            guard let repTimes, !repTimes.isEmpty else { return [] }
            return zip(repTimes, [0] + repTimes).map { max($0 - $1, 0) }
        }

        /// Average seconds per rep, from the watch.
        var secondsPerRep: Double? {
            guard let repTimes, let last = repTimes.last, !repTimes.isEmpty else { return nil }
            return last / Double(repTimes.count)
        }

        /// How much the reps slowed down: 1 − (fastest of the first two reps ÷ last rep), 0…1.
        /// Needs 4 reps. Rep speed is roughly 1 ÷ rep time, so this tracks bar-speed loss.
        var tempoLoss: Double? {
            let durations = repDurations.dropFirst()   // the first includes getting set
            guard durations.count >= 3, let first = durations.prefix(2).min(), let last = durations.last,
                  first > 0, last > 0 else { return nil }
            return max(0, 1 - first / last)
        }

        /// The watch's measure of fatigue: bar-speed loss when measured, else rep-time slowdown.
        var slowdown: Double? { velocityLoss ?? tempoLoss }
    }

    enum Verdict: String, Hashable, Sendable {
        case tooHeavy, right, tooLight
    }

    struct Result: Hashable, Sendable {
        /// Estimated 1-rep max.
        var estimatedMax: Double
        /// Suggested weight for 8–12 reps (about 75%).
        var hypertrophy: Double
        /// Suggested weight for about 5 reps (about 85%).
        var strength: Double
        /// How the calibration weight itself suited volume work.
        var verdict: Verdict
        /// Reps lost from the first set to the last, 0…1. Nil with one set.
        var repDrop: Double?
        var explanation: String
    }

    /// Rep drop above this means the weight is too heavy for 3 working sets.
    static let heavyDrop = 0.30
    /// Rep drop below this (with reps left in the tank) means it's light.
    static let lightDrop = 0.10

    /// Reps you could have done to failure: reps done plus reps in reserve, or plus a
    /// little when the watch saw the bar barely slow down.
    /// When both are known, the watch's slowdown tempers the reps-left answer: a big slowdown
    /// means you were close to failure; almost none means there was more in the tank.
    static func repsToFailure(_ set: CalibrationSet) -> Int {
        let fromWatch: Int? = set.slowdown.map { loss in
            if loss < 0.15 { return 3 }
            if loss < 0.30 { return 2 }
            if loss < 0.45 { return 1 }
            return 0
        }
        switch (set.repsInReserve.map { min(max($0, 0), 4) }, fromWatch) {
        case let (rir?, watch?):
            // Trust the answer, moved one rep toward what the watch saw.
            if watch > rir { return set.reps + rir + 1 }
            if watch < rir { return set.reps + rir - 1 }
            return set.reps + rir
        case let (rir?, nil): return set.reps + rir
        case let (nil, watch?): return set.reps + watch
        case (nil, nil): return set.reps
        }
    }

    /// Epley estimate from a set; reliable at 3–10 reps, usable up to 15.
    static func estimateMax(weight: Double, set: CalibrationSet) -> Double? {
        let reps = repsToFailure(set)
        guard weight > 0, (1...15).contains(reps) else { return nil }
        return reps == 1 ? weight : weight * (1 + Double(reps) / 30)
    }

    /// The share of the max you can lift for `reps` with about one rep to spare.
    static func percent(forReps reps: Int) -> Double {
        1 / (1 + Double(reps + 1) / 30)
    }

    /// Rounds down to what the plates or dumbbells allow, never below one increment.
    static func round(_ weight: Double, increment: Double) -> Double {
        guard increment > 0 else { return weight }
        return max((weight / increment).rounded(.down) * increment, increment)
    }

    static func repDrop(_ sets: [CalibrationSet]) -> Double? {
        guard sets.count >= 2, let first = sets.first, first.reps > 0, let last = sets.last else { return nil }
        return max(0, Double(first.reps - last.reps) / Double(first.reps))
    }

    /// Nil when the first set can't give an estimate (0 reps, or more than 15 to failure).
    static func analyze(weight: Double, sets: [CalibrationSet], increment: Double, unit: String) -> Result? {
        guard let first = sets.first, let max = estimateMax(weight: weight, set: first) else { return nil }
        var hypertrophy = round(max * percent(forReps: 10), increment: increment)
        let strength = round(max * percent(forReps: 5), increment: increment)
        let drop = repDrop(sets)
        let easy = sets.allSatisfy { ($0.repsInReserve ?? 0) >= 3 }

        var verdict = Verdict.right
        var explanation: String
        if let drop, drop > heavyDrop {
            verdict = .tooHeavy
            hypertrophy = min(hypertrophy, round(weight - increment, increment: increment))
            explanation = "You lost \(Int((drop * 100).rounded()))% of your reps by the last set, so \(number(weight)) \(unit) is too heavy for 3 sets. Start at \(number(hypertrophy)) \(unit)."
        } else if let drop, drop < lightDrop, easy {
            verdict = .tooLight
            hypertrophy = Swift.max(hypertrophy, weight + increment)
            explanation = "Your reps barely dropped and you had reps to spare, so go heavier: \(number(hypertrophy)) \(unit)."
        } else if drop != nil {
            explanation = "Your reps held up well across sets. Train at \(number(hypertrophy)) \(unit) for 8–12 reps."
        } else {
            explanation = "From one set: train at \(number(hypertrophy)) \(unit) for 8–12 reps. Do two more sets next time to check it."
        }
        return Result(estimatedMax: max, hypertrophy: hypertrophy, strength: strength,
                      verdict: verdict, repDrop: drop, explanation: explanation)
    }

    static func number(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    /// Effort answers stored as RPE (10 − reps in reserve), so older RPE logs still read the same.
    static func rpe(repsInReserve: Int) -> Int { 10 - min(max(repsInReserve, 0), 3) }
    static func repsInReserve(rpe: Int) -> Int { min(max(10 - rpe, 0), 3) }
}
