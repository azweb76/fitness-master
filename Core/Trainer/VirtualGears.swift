import Foundation

enum Shift: Hashable, Sendable {
    case easier, harder
}

/// Gears made by the trainer's resistance, for a frame with one real gear.
///
/// There are 21, as on a bike with three chainrings and seven cogs. Every shift changes the resistance by the same
/// amount: gear 1 and gear 21 push back as real ones do, and the gears between them divide the difference evenly.
struct VirtualGears: Hashable, Sendable {
    static let count = 21
    /// Turns of the wheel for each turn of the pedals in the first gear and the last.
    static let easiest = 0.8, hardest = 5.0
    /// Easy enough to start in, with most of the gears still above it.
    static let start = 5

    /// From 1, the easiest.
    private(set) var number = start

    /// Returns false at the last gear on that side.
    @discardableResult
    mutating func shift(_ shift: Shift) -> Bool {
        let next = (number + (shift == .harder ? 1 : -1)).clamped(to: 1...Self.count)
        defer { number = next }
        return next != number
    }
}

/// How one person has set up the resistance, in percent of the usual.
struct BikeCalibration: Hashable, Sendable {
    static let levels = 30...250, gearOnes = 50...300, shiftSizes = 50...200, pushes = 0...3
    /// The share of a real road's resistance that felt right on a NEO 2T. It's what a level of 100% stands for.
    static let usualRoad = 60

    /// Every gear, lighter or heavier.
    var level = 100
    /// Gear 1 alone. The other gears move along with it.
    var gearOne = 100
    /// What one shift changes.
    var shiftSize = 100
    /// The extra push while a shift is fresh, in gears.
    var push = 1
    /// The share of a real road's resistance that a level of 100% stands for, in percent.
    var road = usualRoad

    /// Newtons at the trainer's wheel for a gear, from what the road gives the first and the last one.
    func force(gear: Int, easiest: Double, hardest: Double, shift: Shift? = nil) -> Double {
        // Never less than nothing: a downhill that pushes would leave the trainer spinning its own wheel.
        let least = max(easiest, 0), most = max(hardest, least)
        let step = (most - least) / Double(VirtualGears.count - 1) * Double(shiftSize) / 100
        var force = least * Double(gearOne) / 100 + Double(gear - 1) * step
        if let shift { force += (shift == .harder ? 1 : -1) * Double(push) * step }
        return max(force, 0) * Double(level) / 100 * Double(road) / 100
    }
}

/// The short extra push that makes a shift something you feel, and hurries the trainer to its new resistance.
enum ShiftKick {
    static let duration: TimeInterval = 0.4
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

    /// Newtons at the trainer's wheel that this gear asks for on this road.
    ///
    /// The trainer only knows its own wheel, which turns at the frame's one real gear. The work has to come out the same,
    /// so its force is the road's force at the speed of the virtual gear, times the virtual gear over the real one.
    static func trainerForce(road: Double, gear: Int, realRatio: Double, wheelSpeed: Double, kilograms: Double,
                             calibration: BikeCalibration = BikeCalibration(), shift: Shift? = nil) -> Double {
        func force(_ ratio: Double) -> Double {
            let lever = ratio / realRatio, wind = wheelSpeed * lever
            return (kilograms * gravity * (road + rolling) + 0.5 * drag * wind * wind) * lever
        }
        return calibration.force(gear: gear, easiest: force(VirtualGears.easiest), hardest: force(VirtualGears.hardest), shift: shift)
    }

    /// The slope that makes the trainer push back like that.
    static func trainerGrade(road: Double, gear: Int, realRatio: Double, wheelSpeed: Double, kilograms: Double,
                             calibration: BikeCalibration = BikeCalibration(), shift: Shift? = nil) -> Double {
        let force = trainerForce(road: road, gear: gear, realRatio: realRatio, wheelSpeed: wheelSpeed, kilograms: kilograms,
                                 calibration: calibration, shift: shift)
        let grade = (force - 0.5 * drag * wheelSpeed * wheelSpeed) / (kilograms * gravity) - rolling
        return grade.isFinite ? grade.clamped(to: grades) : 0
    }
}
