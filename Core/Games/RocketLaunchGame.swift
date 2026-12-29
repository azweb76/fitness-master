import Foundation

/// Air bike: your watts are thrust. Hit the right power to fly through each fuel ring.
struct RocketLaunchGame: PowerGame {
    struct Ring: Hashable, Sendable {
        enum State: Hashable, Sendable { case ahead, caught(at: TimeInterval), missed }
        let index: Int
        /// Seconds of flight until the rocket reaches it, from launch.
        let time: TimeInterval
        /// The effort that flies at this ring's altitude.
        let effort: Double
        var state = State.ahead
    }

    /// Seconds of flight visible ahead of the rocket.
    static let lookAhead: TimeInterval = 7
    /// How far from a ring's centre still counts, in effort.
    static let tolerance = 0.17
    static let tankSeconds = 45.0

    let configuration: GameConfiguration
    private(set) var elapsed: TimeInterval = 0
    private(set) var isOver = false
    var events: [GameEvent] = []
    private(set) var rings: [Ring] = []
    /// Where the rocket flies, on the same scale as the rings: 0 is falling, 1 is steady power, about 2.4 is a sprint.
    private(set) var lift = 0.0
    private(set) var liftRate = 0.0
    private(set) var fuel = 1.0
    private(set) var altitudeKilometers = 0.0
    private(set) var combo = 0
    private(set) var ringsCaught = 0
    private(set) var boostedAt: TimeInterval?
    private var random: GameRandom
    private var nextRingTime: TimeInterval = 10

    init(configuration: GameConfiguration) {
        self.configuration = configuration
        random = GameRandom(seed: configuration.seed)
        addRings(until: Self.lookAhead * 2)
    }

    var result: Int? { Int(altitudeKilometers.rounded()) }
    var nextRing: Ring? { rings.first { $0.state == .ahead && $0.time >= elapsed } }
    var targetWatts: Double { (nextRing?.effort ?? 1) * steadyWatts }

    /// Rings come in patterns: hold one level, climb a ladder, or one high sprint ring with a breather after.
    private mutating func addRings(until time: TimeInterval) {
        while nextRingTime < time {
            let pattern = random.value(0...1)
            func ring(_ effort: Double) -> Ring {
                Ring(index: (rings.last?.index ?? -1) + 1, time: nextRingTime, effort: effort)
            }
            if pattern < 0.4 {
                let level = random.value(0.75...1.35)
                for _ in 0..<4 { rings.append(ring(level)); nextRingTime += 2.2 }
                nextRingTime += 3
            } else if pattern < 0.75 {
                let start = random.value(0.6...0.8), rise = random.value(0.2...0.3)
                for index in 0..<4 { rings.append(ring(start + rise * Double(index))); nextRingTime += 3.4 }
                nextRingTime += 2.5
            } else {
                nextRingTime += 3
                let level = random.value(1.75...2.2)
                for _ in 0..<2 { rings.append(ring(level)); nextRingTime += 2.2 }
                nextRingTime += 3.5
                rings.append(ring(random.value(0.6...0.75)))
                nextRingTime += 4
            }
        }
    }

    mutating func step(_ dt: TimeInterval, input: GameInput) {
        guard !isOver else { return }
        elapsed += dt
        // Thrust lifts quickly; gravity takes its time.
        let gap = (input.watts / steadyWatts).clamped(to: 0...2.6) - lift
        liftRate.ease(to: (gap * 1.9).clamped(to: -0.75...1.7), over: 0.18, dt: dt)
        lift = (lift + liftRate * dt).clamped(to: 0...2.6)

        fuel -= dt / Self.tankSeconds
        altitudeKilometers += lift * 0.4 * dt

        for index in rings.indices where rings[index].state == .ahead && rings[index].time <= elapsed {
            if abs(rings[index].effort - lift) <= Self.tolerance {
                rings[index].state = .caught(at: elapsed)
                ringsCaught += 1
                combo += 1
                fuel = min(fuel + 0.13, 1)
                altitudeKilometers += 2 * Double(min(combo, 5))
                boostedAt = elapsed
                events.append(.collected)
            } else {
                rings[index].state = .missed
                combo = 0
                events.append(.missed)
            }
        }
        rings.removeAll { $0.time < elapsed - 3 }
        addRings(until: elapsed + Self.lookAhead * 2)

        if fuel <= 0 || elapsed >= timeLimit {
            fuel = max(fuel, 0)
            isOver = true
            events.append(.finished)
        }
    }
}
