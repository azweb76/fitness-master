import Foundation

/// The inputs the workout screen and its connected Watch need to display the same score.
enum LiveWorkoutScore: Codable, Equatable, Sendable {
    case cardio(wattsPerBPM: Double, validThrough: Date)
    case strength(weight: Double, units: UnitSystem, startedAt: Date)

    static func cardio(watts: Int, powerDate: Date, heartRate: HeartRateSample) -> Self? {
        guard watts >= 0, HeartRateStats.plausible.contains(heartRate.bpm) else { return nil }
        let validThrough = min(powerDate + 5, heartRate.date + 10)
        guard max(powerDate, heartRate.date) < validThrough else { return nil }
        return .cardio(wattsPerBPM: Double(watts) / heartRate.bpm, validThrough: validThrough)
    }

    func value(at now: Date) -> Double? {
        switch self {
        case .cardio(let wattsPerBPM, let validThrough):
            return now < validThrough ? wattsPerBPM : nil
        case .strength(let weight, _, let startedAt):
            let elapsed = now.timeIntervalSince(startedAt)
            guard weight.isFinite, weight > 0, elapsed >= 1 else { return nil }
            return weight / (elapsed / 60)
        }
    }

    var title: String {
        switch self {
        case .cardio: String(localized: "Cardio score")
        case .strength: String(localized: "Strength score")
        }
    }

    func displayValue(at now: Date) -> String? {
        guard let value = value(at: now) else { return nil }
        switch self {
        case .cardio:
            return Self.cardioDisplayValue(value)
        case .strength(_, let units, _):
            return Self.strengthDisplayValue(value, units: units)
        }
    }

    static func cardioDisplayValue(_ value: Double) -> String {
        String(localized: "\(value, format: .number.precision(.fractionLength(2))) W/bpm")
    }

    static func strengthDisplayValue(_ value: Double, units: UnitSystem) -> String {
        String(localized: "\(value, format: .number.precision(.fractionLength(1))) \(units.weightUnit)/min")
    }
}
