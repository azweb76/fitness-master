import Foundation

enum Shift: Hashable, Sendable {
    case easier, harder
}

/// Gears made by the trainer's resistance, for a frame with one real gear.
struct VirtualGears: Hashable, Sendable {
    /// Turns of the wheel for each turn of the pedals: the 24 steps riders know from Zwift.
    static let ratios = [0.75, 0.87, 0.99, 1.11, 1.23, 1.38, 1.53, 1.68, 1.86, 2.04, 2.22, 2.40,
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
    /// - Parameter roadSpeed: Metres a second in the ride, for the wind. Without it, the speed of the virtual gear.
    static func trainerGrade(road: Double, ratio: Double, realRatio: Double, wheelSpeed: Double, roadSpeed: Double? = nil,
                             kilograms: Double) -> Double {
        let lever = ratio / realRatio, wind = roadSpeed ?? wheelSpeed * lever, weight = kilograms * gravity
        // Never less than nothing: a downhill that pushes would leave the trainer spinning its own wheel.
        let force = max((weight * (road + rolling) + 0.5 * drag * wind * wind) * lever, 0)
        let grade = (force - 0.5 * drag * wheelSpeed * wheelSpeed) / weight - rolling
        return grade.isFinite ? grade.clamped(to: grades) : 0
    }
}
