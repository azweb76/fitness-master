import Foundation

/// Walks and runs: how far you go per heartbeat, and VO2 max from Apple Health.
struct CardioFitness: Sendable {
    struct EfficiencyPoint: Hashable, Identifiable, Sendable {
        var date: Date
        var isRun: Bool
        /// Meters per minute.
        var speed: Double
        var averageHeartRate: Double
        /// Meters per heartbeat: rises as aerobic fitness improves.
        var metersPerBeat: Double { averageHeartRate > 0 ? speed / averageHeartRate : 0 }
        var id: Date { date }
    }

    /// Walks and runs with distance and heart rate (at least 10 minutes and 1 km), oldest first.
    static func efficiency(_ workouts: [ExternalWorkout]) -> [EfficiencyPoint] {
        workouts.compactMap { workout in
            guard let meters = workout.distanceMeters, meters >= 1000, workout.durationSeconds >= 600,
                  let heart = workout.averageHeartRate, heart > 60,
                  workout.isRun || workout.activityName.localizedCaseInsensitiveContains("walk") else { return nil }
            return EfficiencyPoint(date: workout.startDate, isRun: workout.isRun,
                                   speed: meters / (workout.durationSeconds / 60), averageHeartRate: heart)
        }
        .sorted { $0.date < $1.date }
    }

    /// Change in meters per beat between the first and last quarter of points (0.05 = 5% more efficient).
    static func efficiencyChange(_ points: [EfficiencyPoint]) -> Double? {
        guard points.count >= 4 else { return nil }
        let quarter = max(points.count / 4, 1)
        let early = points.prefix(quarter).map(\.metersPerBeat).reduce(0, +) / Double(quarter)
        let late = points.suffix(quarter).map(\.metersPerBeat).reduce(0, +) / Double(quarter)
        return early > 0 ? late / early - 1 : nil
    }

    /// Rough VO2 max rating (ml/kg/min) for adults, ignoring sex: from Apple Health's estimate.
    static func vo2Rating(_ vo2: Double, age: Int?) -> String {
        let shift = Double(max((age ?? 35) - 30, 0)) * 0.25   // norms fall about 1 point every 4 years
        switch vo2 + shift {
        case ..<30: return "Below average"
        case ..<38: return "Average"
        case ..<45: return "Above average"
        case ..<52: return "Good"
        default: return "Excellent"
        }
    }
}

/// Weight, body fat, lean mass and waist from Apple Health (or entered in the app and saved there).
struct BodyMeasurement: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case weight, bodyFat, leanMass, waist

        var title: String {
            switch self {
            case .weight: return "Weight"
            case .bodyFat: return "Body fat"
            case .leanMass: return "Lean mass"
            case .waist: return "Waist"
            }
        }
    }

    var kind: Kind
    var date: Date
    /// kg for weight and lean mass, fraction (0.2) for body fat, cm for waist.
    var value: Double
    var id: String { "\(kind.rawValue)-\(date.timeIntervalSince1970)" }

    /// "182.4 lb", "21.5%", "34.0 in".
    func formatted(units: UnitSystem) -> String {
        switch kind {
        case .weight, .leanMass:
            let shown = units == .imperial ? value * BodyComposition.poundsPerKilogram : value
            return String(format: "%.1f %@", shown, units.weightUnit)
        case .bodyFat:
            return String(format: "%.1f%%", value * 100)
        case .waist:
            let shown = units == .imperial ? value / 2.54 : value
            return String(format: "%.1f %@", shown, units == .imperial ? "in" : "cm")
        }
    }
}

enum BodyComposition {
    static let poundsPerKilogram = 2.204_622_6

    /// Recomposition read-out: weight steady or down while strength goes up, or lean mass up while fat goes down.
    static func summary(measurements: [BodyMeasurement], strengthChange: Double?, since: Date) -> String? {
        func change(_ kind: BodyMeasurement.Kind) -> Double? {
            let values = measurements.filter { $0.kind == kind && $0.date >= since }.sorted { $0.date < $1.date }
            guard let first = values.first?.value, let last = values.last?.value, values.count > 1 else { return nil }
            return last - first
        }
        let weight = change(.weight), fat = change(.bodyFat), lean = change(.leanMass)
        if let fat, let lean, fat < 0, lean > 0 {
            return "Recomposition: lean mass up and body fat down."
        }
        if let weight, let strengthChange, abs(weight) < 1.5, strengthChange > 0.03 {
            return String(format: "Weight steady while strength rose %.0f%%: you're getting stronger for your size.", strengthChange * 100)
        }
        if let weight, let strengthChange, weight < -1.5, strengthChange >= 0 {
            return "Losing weight while keeping your strength."
        }
        return nil
    }

    /// Strength index for a lift divided by bodyweight (e.g. a 1.2× bodyweight squat).
    static func relativeStrength(oneRepMax: Double, bodyweightKg: Double, units: UnitSystem) -> Double? {
        guard bodyweightKg > 0 else { return nil }
        let liftKg = units == .imperial ? oneRepMax / poundsPerKilogram : oneRepMax
        return liftKg / bodyweightKg
    }
}
