import Foundation

extension UnitSystem {
    var waterVolumeUnit: UnitVolume { self == .imperial ? .fluidOunces : .milliliters }
    var waterPresets: [Double] { self == .imperial ? [8, 16] : [250, 500] }

    func displayWater(milliliters: Double) -> Double {
        Measurement(value: milliliters, unit: UnitVolume.milliliters).converted(to: waterVolumeUnit).value
    }

    func waterMilliliters(fromDisplay amount: Double) -> Double {
        Measurement(value: amount, unit: waterVolumeUnit).converted(to: .milliliters).value
    }
}

enum WaterGoal {
    // An editable product estimate. Individual needs vary, and dietary water includes food and beverages.
    // https://www.nationalacademies.org/read/10925/chapter/6
    static func estimate(weightKg: Double?) -> Int? {
        guard let weightKg, weightKg.isFinite, weightKg > 0 else { return nil }
        return wholeMilliliters(weightKg * 30)
    }

    static func editorAmount(milliliters: Int, units: UnitSystem) -> Double {
        max(0.1, (units.displayWater(milliliters: Double(milliliters)) * 10).rounded() / 10)
    }

    static func milliliters(input: Double?, reference: Int, units: UnitSystem) -> Int? {
        guard let input, input.isFinite, input > 0 else { return nil }
        // Opening and saving the rounded editor value must keep the original physical amount.
        if reference > 0, input == editorAmount(milliliters: reference, units: units) {
            return reference
        }
        return wholeMilliliters(units.waterMilliliters(fromDisplay: input))
    }

    private static func wholeMilliliters(_ amount: Double) -> Int? {
        guard let whole = Int(exactly: amount.rounded()), whole > 0 else { return nil }
        return whole
    }
}
