import Foundation

/// An estimate of how old your body acts, from Apple Health, in years.
///
/// It starts at your real age and adds or takes away years for each measure, compared with
/// typical values for your age:
/// - VO2 max: your "fitness age", the age at which your VO2 max would be average (the biggest weight),
/// - resting heart rate, heart rate variability, sleep, daily steps, weekly exercise,
/// - waist or body fat.
/// Measures with no data are skipped. It's a motivator, not a medical test.
struct HealthAge: Hashable, Sendable {
    enum Sex: String, Codable, Sendable { case female, male }

    struct Inputs: Hashable, Sendable {
        var age: Int
        var sex: Sex?
        var vo2Max: Double?
        var restingHeartRate: Double?
        /// SDNN, ms: 30-day median.
        var hrv: Double?
        /// Average hours asleep per night over the last 30 days.
        var sleepHours: Double?
        /// Average steps per day over the last 30 days.
        var dailySteps: Double?
        /// Average exercise minutes per week over the last 4 weeks.
        var weeklyExerciseMinutes: Double?
        var waistCm: Double?
        /// Fraction (0.22).
        var bodyFat: Double?
        /// Shows the waist in inches.
        var imperial = false
    }

    struct Factor: Hashable, Identifiable, Sendable {
        enum Kind: String, CaseIterable, Sendable {
            case vo2Max, restingHeartRate, hrv, sleep, steps, exercise, body

            var title: String {
                switch self {
                case .vo2Max: return "Cardio fitness"
                case .restingHeartRate: return "Resting heart rate"
                case .hrv: return "Heart rate variability"
                case .sleep: return "Sleep"
                case .steps: return "Daily steps"
                case .exercise: return "Weekly exercise"
                case .body: return "Body composition"
                }
            }

            var symbol: String {
                switch self {
                case .vo2Max: return "lungs"
                case .restingHeartRate: return "heart"
                case .hrv: return "waveform.path.ecg"
                case .sleep: return "bed.double"
                case .steps: return "figure.walk"
                case .exercise: return "dumbbell"
                case .body: return "figure.arms.open"
                }
            }
        }

        var kind: Kind
        /// Years added (positive) or taken away (negative).
        var years: Double
        /// The measure, in words ("VO2 max 44").
        var value: String
        /// What would move it ("Raise it with zone 2 walks or runs").
        var tip: String
        var id: Kind { kind }
    }

    var age: Int
    var healthAge: Int
    var factors: [Factor]

    /// Positive: older than your age.
    var difference: Int { healthAge - age }

    var summary: String {
        switch difference {
        case 0: return "Right at your age"
        case ..<0: return "\(-difference) \(-difference == 1 ? "year" : "years") younger than your age"
        default: return "\(difference) \(difference == 1 ? "year" : "years") older than your age"
        }
    }

    /// The factor that costs you the most years, for "what to work on".
    var biggestLever: Factor? {
        factors.filter { $0.years > 0 }.max { $0.years < $1.years }
    }

    /// Nil without an age or with fewer than two measures.
    static func estimate(_ inputs: Inputs) -> HealthAge? {
        let age = inputs.age
        guard (18...100).contains(age) else { return nil }
        var factors: [Factor] = []

        if let vo2 = inputs.vo2Max, vo2 > 10 {
            let fitnessAge = Self.fitnessAge(vo2Max: vo2, sex: inputs.sex)
            // Half the gap between fitness age and real age, up to 8 years either way.
            let years = clamp((fitnessAge - Double(age)) * 0.5, 8)
            factors.append(Factor(kind: .vo2Max, years: years, value: String(format: "VO2 max %.0f", vo2),
                                  tip: "Zone 2 walks or runs and one interval session a week raise VO2 max fastest."))
        }
        if let rhr = inputs.restingHeartRate, rhr > 30 {
            // Every 5 bpm away from 62 is about a year.
            let years = clamp((rhr - 62) / 5, 4)
            factors.append(Factor(kind: .restingHeartRate, years: years, value: "\(Int(rhr.rounded())) bpm",
                                  tip: "Regular cardio, good sleep and less alcohol bring resting heart rate down."))
        }
        if let hrv = inputs.hrv, hrv > 0 {
            let typical = typicalHRV(age: age)
            let change = hrv / typical - 1
            // Each 20% above or below typical for your age is about a year.
            let years = clamp(-change / 0.2, 3)
            factors.append(Factor(kind: .hrv, years: years, value: "\(Int(hrv.rounded())) ms (typical \(Int(typical.rounded())))",
                                  tip: "Consistent sleep, easy cardio and recovery days raise HRV."))
        }
        if let sleep = inputs.sleepHours, sleep > 0 {
            let years: Double
            switch sleep {
            case ..<7: years = min((7 - sleep) * 1.5, 3)
            case ...9: years = -0.5
            default: years = min(sleep - 9, 1.5)
            }
            factors.append(Factor(kind: .sleep, years: years, value: String(format: "%.1f h a night", sleep),
                                  tip: "Aim for 7 to 9 hours with a steady bedtime."))
        }
        if let steps = inputs.dailySteps, steps > 0 {
            // 8,000 a day is neutral; each 2,000 is about a year.
            let years = clamp((8000 - steps) / 2000, 3)
            factors.append(Factor(kind: .steps, years: years, value: "\(Int(steps.rounded()).formatted()) a day",
                                  tip: "Short walks after meals add steps quickly."))
        }
        if let minutes = inputs.weeklyExerciseMinutes {
            let years: Double
            switch minutes {
            case ..<60: years = 2
            case ..<150: years = 0.5
            case ..<300: years = -1
            default: years = -2
            }
            factors.append(Factor(kind: .exercise, years: years, value: "\(Int(minutes.rounded())) min a week",
                                  tip: "150 minutes a week, including two strength sessions, is the target."))
        }
        if let body = bodyFactor(waistCm: inputs.waistCm, bodyFat: inputs.bodyFat, sex: inputs.sex, imperial: inputs.imperial) {
            factors.append(body)
        }

        guard factors.count >= 2 else { return nil }
        let total = clamp(factors.reduce(0) { $0 + $1.years }, 20)
        let estimate = max(Int((Double(age) + total).rounded()), 18)
        return HealthAge(age: age, healthAge: estimate,
                         factors: factors.sorted { abs($0.years) > abs($1.years) })
    }

    /// The age at which this VO2 max is average. Norms fall about 0.35 (men) or 0.3 (women) ml/kg/min a year after 25.
    static func fitnessAge(vo2Max: Double, sex: Sex?) -> Double {
        let (atTwentyFive, perYear): (Double, Double)
        switch sex {
        case .male: (atTwentyFive, perYear) = (46, 0.35)
        case .female: (atTwentyFive, perYear) = (39, 0.30)
        case nil: (atTwentyFive, perYear) = (42.5, 0.325)
        }
        let years = 25 + (atTwentyFive - vo2Max) / perYear
        return min(max(years, 18), 90)
    }

    /// Typical Apple Watch SDNN for an age (ms).
    static func typicalHRV(age: Int) -> Double {
        max(55 - 0.5 * Double(age - 25), 20)
    }

    private static func bodyFactor(waistCm: Double?, bodyFat: Double?, sex: Sex?, imperial: Bool) -> Factor? {
        let tip = "Strength training and protein keep muscle while fat comes down."
        if let fat = bodyFat, fat > 0 {
            let (lean, high) = sex == .female ? (0.24, 0.33) : sex == .male ? (0.16, 0.25) : (0.20, 0.29)
            let years: Double = fat < lean ? -1 : fat > high ? min((fat - high) * 20 + 1, 3) : 0
            return Factor(kind: .body, years: years, value: String(format: "%.0f%% body fat", fat * 100), tip: tip)
        }
        if let waist = waistCm, waist > 40 {
            let (healthy, high) = sex == .female ? (80.0, 88.0) : sex == .male ? (94.0, 102.0) : (87.0, 95.0)
            let years: Double = waist <= healthy ? -0.5 : waist <= high ? 1 : 2.5
            return Factor(kind: .body, years: years, value: imperial ? String(format: "%.1f in waist", waist / 2.54) : String(format: "%.0f cm waist", waist),
                          tip: tip)
        }
        return nil
    }

    private static func clamp(_ x: Double, _ limit: Double) -> Double { min(max(x, -limit), limit) }
}
