import Foundation

/// The games you play with your effort on an Echo Bike, Echo Rower or Echo Ski.
enum GameKind: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case expedition, gapJumper, hillClimb, rocketLaunch, zombieChase, longship, slalom

    var id: Self { self }

    /// The machine a game is made for. Nil when each level has its own.
    var machine: RogueEchoMachine? {
        switch self {
        case .expedition: nil
        case .gapJumper, .hillClimb, .rocketLaunch, .zombieChase: .bike
        case .longship: .rower
        case .slalom: .ski
        }
    }

    /// These are timed over a distance, so a lower result is better.
    var isRace: Bool { self == .hillClimb || self == .longship }
}

struct GameConfiguration: Codable, Hashable, Sendable {
    static let minuteOptions = [3, 5, 10, 15]
    static let steadyWattsRange = 40...400

    var kind: GameKind
    var minutes = 5
    /// Watts you can hold for the whole game. Every target in every game is a multiple of it.
    var steadyWatts: Int
    /// The same seed always builds the same course.
    var seed: UInt64
    /// The expedition's level, from 1. Other games have no levels.
    var level: Int?
    /// How long the expedition's levels are. Nil is easy, and other games don't use it.
    var difficulty: ExpeditionDifficulty?

    var machine: RogueEchoMachine { kind.machine ?? ExpeditionLevel.level(level).machine }

    static func defaultSteadyWatts(for machine: RogueEchoMachine) -> Int {
        switch machine {
        case .bike: 150
        case .rower: 120
        case .ski: 100
        }
    }
}

/// Live effort for one step of a game.
struct GameInput: Hashable, Sendable {
    var watts: Double
    /// Strokes per minute, from the rower and the ski trainer.
    var strokeRate: Double?

    init(watts: Double, strokeRate: Double? = nil) {
        self.watts = watts
        self.strokeRate = strokeRate
    }
}

/// Something that just happened, for haptics and announcements.
enum GameEvent: Hashable, Sendable {
    case jumped, landed, lostLife, collected, missed, warning, escaped, overtook, dropped, finished
}

/// Pure game rules: no timers, no drawing, and no idea where the watts come from.
protocol PowerGame: Sendable {
    var configuration: GameConfiguration { get }
    var elapsed: TimeInterval { get }
    var isOver: Bool { get }
    /// Points, seconds for a race, or average watts for an expedition. Nil when a course wasn't finished.
    var result: Int? { get }
    /// The effort the game is asking for right now.
    var targetWatts: Double { get }
    /// Events since the last call to `takeEvents()`.
    var events: [GameEvent] { get set }

    mutating func step(_ dt: TimeInterval, input: GameInput)
}

extension PowerGame {
    var steadyWatts: Double { Double(max(configuration.steadyWatts, 1)) }
    var timeLimit: TimeInterval { TimeInterval(configuration.minutes * 60) }

    mutating func takeEvents() -> [GameEvent] {
        defer { events = [] }
        return events
    }

    /// Advances in short, equal steps so the result doesn't depend on the display's frame rate.
    mutating func advance(_ seconds: TimeInterval, input: GameInput) {
        var left = min(max(seconds, 0), 0.25)
        while left > 0.0001, !isOver {
            let dt = min(left, 1.0 / 60)
            step(dt, input: input)
            left -= dt
        }
    }
}

enum GameFactory {
    static func make(_ configuration: GameConfiguration) -> any PowerGame {
        switch configuration.kind {
        case .expedition: ExpeditionGame(configuration: configuration)
        case .gapJumper: GapJumperGame(configuration: configuration)
        case .hillClimb: HillClimbGame(configuration: configuration)
        case .rocketLaunch: RocketLaunchGame(configuration: configuration)
        case .zombieChase: ZombieChaseGame(configuration: configuration)
        case .longship: LongshipGame(configuration: configuration)
        case .slalom: SlalomGame(configuration: configuration)
        }
    }
}

/// Turns the monitor's readings, about one a second, into effort that moves smoothly on screen.
struct PowerFilter: Sendable {
    /// Without a new reading for this long, the machine counts as stopped.
    static let staleAfter: TimeInterval = 3.5
    private(set) var watts: Double = 0

    mutating func step(_ dt: TimeInterval, latest: Double?, age: TimeInterval) {
        let goal = age <= Self.staleAfter ? max(latest ?? 0, 0) : 0
        watts += (goal - watts) * (1 - exp(-dt / 0.4))
        if watts < 0.5, goal == 0 { watts = 0 }
    }
}

/// SplitMix64: a small generator with the same sequence for the same seed on every device.
struct GameRandom: RandomNumberGenerator, Hashable, Sendable {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func value(_ range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * Double(next() >> 11) / Double(1 << 53)
    }

    mutating func chance(_ probability: Double) -> Bool { value(0...1) < probability }
}

extension Double {
    /// Moves toward a goal, closing about two thirds of the distance every `time` seconds.
    mutating func ease(to goal: Double, over time: TimeInterval, dt: TimeInterval) {
        self += (goal - self) * (1 - exp(-dt / max(time, 0.001)))
    }
}
