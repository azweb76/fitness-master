import Foundation

/// Air bike: a horde shuffles along behind you. Stay above the target watts to keep your distance until sunrise.
struct ZombieChaseGame: PowerGame {
    struct Sprinter: Hashable, Sendable {
        /// Seconds since it was spotted.
        var age: TimeInterval = 0
        var gap = Self.startingGap
        var isShaken = false

        static let startingGap = 20.0
        static let warning: TimeInterval = 4
        static let sprint: TimeInterval = 10

        var isChasing: Bool { age >= Self.warning && !isShaken }
        var secondsLeft: Double { max(Self.warning + Self.sprint - age, 0) }
    }

    static let startingHearts = 3
    static let startingGap = 35.0
    static let widestGap = 70.0
    /// Effort that outruns a sprinter.
    static let sprintEffort = 1.75
    static let sprinterEvery: TimeInterval = 60

    let configuration: GameConfiguration
    private(set) var elapsed: TimeInterval = 0
    private(set) var isOver = false
    var events: [GameEvent] = []
    private(set) var distance = 0.0
    private(set) var speed = 0.0
    private(set) var gap = Self.startingGap
    private(set) var hearts = Self.startingHearts
    private(set) var sprinter: Sprinter?
    private(set) var sprintersShaken = 0
    private(set) var bittenAt: TimeInterval?
    private var nextSprinter: TimeInterval
    private var random: GameRandom

    init(configuration: GameConfiguration) {
        self.configuration = configuration
        random = GameRandom(seed: configuration.seed)
        nextSprinter = 45 + random.value(0...10)
    }

    var result: Int? { Int(distance.rounded()) + sprintersShaken * 250 }
    var survived: Bool { isOver && hearts > 0 }
    var night: Double { (elapsed / timeLimit).clamped(to: 0...1) }

    /// The horde speeds up and slows down, and gets a little faster through the night.
    var hordeEffort: Double { 0.82 + 0.16 * night + 0.08 * sin(elapsed / 17) }
    var targetWatts: Double { (sprinter?.isShaken == false ? Self.sprintEffort : hordeEffort) * steadyWatts }

    mutating func step(_ dt: TimeInterval, input: GameInput) {
        guard !isOver else { return }
        elapsed += dt
        let effort = input.watts / steadyWatts
        speed.ease(to: 6 * max(effort, 0).squareRoot(), over: 0.8, dt: dt)
        distance += speed * dt

        // The first seconds are for getting the fan moving.
        if elapsed > 6 {
            gap += ((effort / hordeEffort - 1) * 7).clamped(to: -5...4) * dt
            gap = min(gap, Self.widestGap)
        }

        if var runner = sprinter {
            runner.age += dt
            if runner.isShaken {
                runner.gap += 9 * dt
                sprinter = runner.gap > 45 ? nil : runner
            } else {
                if runner.isChasing { runner.gap = min(runner.gap + ((effort / Self.sprintEffort - 1) * 9).clamped(to: -6...2) * dt, 24) }
                if runner.gap <= 0 {
                    sprinter = nil
                    bite()
                } else if runner.secondsLeft == 0 {
                    runner.isShaken = true
                    sprintersShaken += 1
                    events.append(.escaped)
                    sprinter = runner
                } else {
                    sprinter = runner
                }
            }
        } else if elapsed >= nextSprinter, timeLimit - elapsed > Sprinter.warning + Sprinter.sprint {
            sprinter = Sprinter()
            nextSprinter = elapsed + Self.sprinterEvery + random.value(-8...8)
            events.append(.warning)
        }

        if !isOver, gap <= 0 { bite() }
        if !isOver, elapsed >= timeLimit {
            isOver = true
            events.append(.finished)
        }
    }

    private mutating func bite() {
        hearts -= 1
        bittenAt = elapsed
        gap = max(gap, 22)
        events.append(.lostLife)
        if hearts == 0 {
            isOver = true
            events.append(.finished)
        }
    }
}
