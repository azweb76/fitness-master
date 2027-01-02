import Foundation

/// The work and rest of an interval ride. Each piece of work is a climb, and each rest is the way down.
enum RideIntervals: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case punches, climbs, longClimbs

    var id: Self { self }

    /// How long a climb and the rest after it take, at the effort they ask for.
    var workSeconds: TimeInterval {
        switch self {
        case .punches: 45
        case .climbs: 180
        case .longClimbs: 480
        }
    }

    var restSeconds: TimeInterval {
        switch self {
        case .punches: 75
        case .climbs: 150
        case .longClimbs: 240
        }
    }

    /// The effort of the work, as a multiple of steady power.
    var effort: Double {
        switch self {
        case .punches: 1.35
        case .climbs: 1.10
        case .longClimbs: 0.95
        }
    }

    /// How steep the climbs are. Short ones are steeper.
    var grades: ClosedRange<Double> {
        switch self {
        case .punches: 0.06...0.10
        case .climbs: 0.045...0.075
        case .longClimbs: 0.035...0.06
        }
    }
}

enum RideGoal: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    /// Hard climbs with easy ground between them, by watts.
    case intervals
    /// Easy and steady, by heart rate.
    case zoneTwo
    /// Hills as they come, with nothing asked of you.
    case freeRide

    var id: Self { self }
}

/// How a ride is drawn.
enum RideLook: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    /// From behind the bike, with the trail coming toward you. You steer.
    case ahead
    /// From the side.
    case side

    var id: Self { self }
}

enum RideGround: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case road
    /// Dirt, with rollers and jumps.
    case mountainBike

    var id: Self { self }

    /// How much the ground holds the wheels back.
    var rolling: Double { self == .road ? 0.004 : 0.009 }
}

/// Everything that decides a ride. The same plan always makes the same trail.
struct RidePlan: Codable, Hashable, Sendable {
    static let steadyWattsRange = 50...450
    /// The shortest ride there's room to warm up in, and one longer than anybody rides, so a slip of the finger
    /// can't ask for more time than a clock can show.
    static let metresRange = 500.0...10_000_000

    /// A length there can be a ride for.
    static func rideable(_ metres: Double) -> Double { metres.isFinite ? metres.clamped(to: metresRange) : metresRange.lowerBound }

    var goal = RideGoal.zoneTwo
    var intervals = RideIntervals.climbs
    var ground = RideGround.mountainBike
    var metres = 16_093.44
    /// Watts you can hold for the best part of an hour.
    var steadyWatts = 150
    var riderKilograms = TrainerRoad.defaultRiderKilograms
    /// Which trail the generator makes.
    var seed: UInt64 = 0

    /// The steady power of a rider to keep up with. Nil for no pacer. Optional, like `look`, because plans saved before
    /// them don't have either.
    var pacerWatts: Int?
    var look: RideLook?

    /// From behind unless you chose the side.
    var isAhead: Bool { look != .side }
    /// Watts to hold that you picked yourself, for each kind of ride: on the climbs of an interval ride, and all
    /// through the steady part of the others. Optional, like `look`.
    private(set) var wattTargets: [RideGoal: WattTarget]?
    /// The one for this kind of ride. Nil leaves the climbs at their share of steady power, and the others without one.
    var wattTarget: WattTarget? {
        get { wattTargets?[goal] }
        set {
            var targets = wattTargets ?? [:]
            targets[goal] = newValue
            wattTargets = targets.isEmpty ? nil : targets
        }
    }

    /// Off to ride without anything to steer for. Nil is on.
    var obstacles: Bool?
    /// Forks, and rocks on a mountain bike trail. From the side there's no telling left from right, so there are none.
    var hasObstacles: Bool { isAhead && obstacles != false }

    var kilograms: Double { riderKilograms + TrainerRoad.bikeKilograms }

    /// About how long it takes. Hills cost more time going up than they give back going down, and more on a hard ride
    /// or a free one, because zone 2 hills are eased.
    var estimatedSeconds: TimeInterval {
        let (usual, pace) = goal == .intervals ? (0.72, 0.84) : goal == .freeRide ? (0.68, 0.8) : (0.68, 1.0)
        // A climb target of your own moves the average by the part of the ride spent climbing.
        let climbing = intervals.workSeconds / (intervals.workSeconds + intervals.restSeconds)
        let target = wattTarget.map { $0.average / Double(steadyWatts) }
        let effort = goal == .intervals ? max(usual + ((target ?? intervals.effort) - intervals.effort) * climbing, 0.3) : target ?? usual
        return Self.rideable(metres) / (pace * RidePhysics.steadySpeed(watts: effort * Double(steadyWatts), grade: 0, kilograms: kilograms, rolling: ground.rolling))
    }
}

/// How a bike moves: your watts against the hill, the ground and the air.
enum RidePhysics {
    /// Newtons that hold the bike back at a speed.
    static func drag(speed: Double, grade: Double, kilograms: Double, rolling: Double) -> Double {
        kilograms * TrainerRoad.gravity * (grade + rolling) + 0.5 * TrainerRoad.drag * speed * speed
    }

    /// One short step. A bike never rolls back down.
    static func step(speed: Double, watts: Double, grade: Double, kilograms: Double, rolling: Double, dt: TimeInterval) -> Double {
        // From a standstill the push is limited by what legs can do, not by power over no speed.
        let push = max(watts, 0) / max(speed, 0.6)
        let change = (push - drag(speed: speed, grade: grade, kilograms: kilograms, rolling: rolling)) / kilograms
        // Any real pedaling creeps up the steepest slope, so nobody gets stuck on a climb.
        return (speed + change * dt).clamped(to: (watts > 15 ? 0.7 : 0)...22)
    }

    /// The speed these watts settle at.
    static func steadySpeed(watts: Double, grade: Double, kilograms: Double, rolling: Double) -> Double {
        var low = 0.3, high = 22.0
        for _ in 0..<40 {
            let speed = (low + high) / 2
            if drag(speed: speed, grade: grade, kilograms: kilograms, rolling: rolling) * speed < watts { low = speed } else { high = speed }
        }
        return low
    }
}
