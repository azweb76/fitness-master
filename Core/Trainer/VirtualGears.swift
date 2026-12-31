import Foundation

enum Shift: Hashable, Sendable {
    case easier, harder
}

/// Gears made by the trainer's resistance, for a frame with one real gear.
struct VirtualGears: Hashable, Sendable {
    /// Turns of the wheel for each turn of the pedals. From gear 12 up they're the steps riders know from Zwift.
    /// Below that they reach further down, so that gear 1 is light.
    static let ratios = [0.50, 0.64, 0.78, 0.93, 1.08, 1.24, 1.41, 1.59, 1.78, 1.98, 2.19, 2.40,
                         2.61, 2.82, 3.03, 3.24, 3.49, 3.74, 3.99, 4.24, 4.54, 4.84, 5.14, 5.49]

    private var index = 11

    /// From 1, the easiest.
    var number: Int { index + 1 }
    var ratio: Double { Self.ratios[index] }

    /// Returns false at the last gear on that side.
    @discardableResult
    mutating func shift(_ shift: Shift) -> Bool {
        let next = (index + (shift == .harder ? 1 : -1)).clamped(to: 0...(Self.ratios.count - 1))
        defer { index = next }
        return next != index
    }
}

/// How hard every gear is, in percent of the real road. Each person sets their own.
enum BikeResistance {
    static let standard = 100
    static let range = 40...150
    static let step = 10
}

/// The short extra push that makes a shift something you feel, and hurries the trainer to its new resistance.
enum ShiftKick {
    static let duration: TimeInterval = 0.4
    /// Newtons at the trainer's wheel: half of what's there, but always enough to notice and never a jolt.
    static let newtons = 5.0...20.0

    /// The force while a shift is fresh: past the new gear's, on the side you shifted to.
    static func force(_ force: Double, after shift: Shift?) -> Double {
        guard let shift else { return force }
        let kick = (force / 2).clamped(to: newtons)
        return max(shift == .harder ? force + kick : force - kick, 0)
    }
}

/// The one real gear of the frame, worked out from how fast the pedals and the trainer's wheel turn,
/// so the size of the chainring and the cog never has to be entered.
struct RealGear: Hashable, Sendable {
    /// A usual one-gear frame, until there's something to go by.
    private(set) var ratio = 3.0

    mutating func observe(cadence: Double, wheelSpeed: Double, dt: TimeInterval) {
        // Coasting tells nothing: the wheel runs on without the pedals.
        guard cadence >= 40, wheelSpeed >= 1 else { return }
        let seen = wheelSpeed / (cadence / 60 * TrainerRoad.wheelMetres)
        guard (1...7).contains(seen) else { return }
        ratio += (seen - ratio) * (1 - exp(-dt / 3))
    }
}

extension TrainerRoad {
    /// Around a 0.70 m wheel once.
    static let wheelMetres = 0.70 * Double.pi

    /// The slope that makes the trainer push back as the road would in this gear.
    ///
    /// The trainer only knows its own wheel, which turns at the frame's one real gear. The work has to come out the same,
    /// so its force is the road's force times the virtual gear over the real one.
    /// - Parameters:
    ///   - roadSpeed: Metres a second in the ride, for the wind. Without it, the speed of the virtual gear.
    ///   - resistance: Percent of the road's force, from `BikeResistance`.
    ///   - shift: A shift made a moment ago, for its kick.
    static func trainerGrade(road: Double, ratio: Double, realRatio: Double, wheelSpeed: Double, roadSpeed: Double? = nil,
                             kilograms: Double, resistance: Int = BikeResistance.standard, shift: Shift? = nil) -> Double {
        let lever = ratio / realRatio, wind = roadSpeed ?? wheelSpeed * lever, weight = kilograms * gravity
        // Never less than nothing: a downhill that pushes would leave the trainer spinning its own wheel.
        let force = max((weight * (road + rolling) + 0.5 * drag * wind * wind) * lever, 0) * Double(resistance) / 100
        let grade = (ShiftKick.force(force, after: shift) - 0.5 * drag * wheelSpeed * wheelSpeed) / weight - rolling
        return grade.isFinite ? grade.clamped(to: grades) : 0
    }
}
