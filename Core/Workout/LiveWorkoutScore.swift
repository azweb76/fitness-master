import Foundation

/// The inputs the workout screen and its connected Watch need to display the same score.
enum LiveWorkoutScore: Codable, Equatable, Sendable {
    case cardio(wattsPerBPM: Double, validThrough: Date)
    case distanceCardio(beatsPerKilometer: Double, units: UnitSystem, validThrough: Date)
    case strength(weight: Double, units: UnitSystem, startedAt: Date)
    case strengthTime(weight: Double, units: UnitSystem, startedAt: Date)

    func value(at now: Date) -> Double? {
        switch self {
        case .cardio(let wattsPerBPM, let validThrough):
            return now < validThrough ? wattsPerBPM : nil
        case .distanceCardio(let beatsPerKilometer, _, let validThrough):
            return now < validThrough ? beatsPerKilometer : nil
        case .strength(let weight, _, let startedAt):
            let elapsed = now.timeIntervalSince(startedAt)
            guard weight.isFinite, weight > 0, elapsed >= 1 else { return nil }
            return weight / (elapsed / 60)
        case .strengthTime(let weight, _, let startedAt):
            return ExerciseHistoryScore.weightedTime(weight: weight, seconds: now.timeIntervalSince(startedAt))
        }
    }

    var title: String {
        switch self {
        case .cardio, .distanceCardio: String(localized: "Cardio score")
        case .strength, .strengthTime: String(localized: "Strength score")
        }
    }

    func displayValue(at now: Date) -> String? {
        guard let value = value(at: now) else { return nil }
        switch self {
        case .cardio:
            return Self.cardioDisplayValue(value)
        case .distanceCardio(_, let units, _):
            return CardioDistanceScore.displayValue(value, units: units)
        case .strength(_, let units, _):
            return String(localized: "\(value, format: .number.precision(.fractionLength(1))) \(units.weightUnit)/min")
        case .strengthTime(_, let units, _):
            return ExerciseHistoryScore.strengthDisplayValue(value, units: units)
        }
    }

    static func cardioDisplayValue(_ value: Double) -> String {
        String(localized: "\(value, format: .number.precision(.fractionLength(2))) W/bpm")
    }

}
