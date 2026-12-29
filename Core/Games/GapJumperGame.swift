import Foundation

/// Air bike: ride along rooftops. Your watts are your speed, and every gap needs a certain speed to clear.
struct GapJumperGame: PowerGame {
    struct Building: Hashable, Sendable {
        let index: Int
        let start: Double
        let length: Double
        /// Roof height in metres, relative to the first roof.
        let height: Double
        /// The gap after this roof, and how much effort (a multiple of steady watts) clears it.
        let gap: Double
        let effort: Double

        var end: Double { start + length }
        var isBigJump: Bool { effort >= 1.45 }
    }

    enum Motion: Hashable, Sendable {
        case riding
        case airborne(vertical: Double)
        /// Missed the roof: falling between the buildings.
        case falling(since: TimeInterval, vertical: Double)
    }

    static let startingLives = 3
    static let gravity = 20.0
    static let launch = 8.0
    static let respawnSeconds = 1.5

    let configuration: GameConfiguration
    private(set) var elapsed: TimeInterval = 0
    private(set) var isOver = false
    var events: [GameEvent] = []

    private(set) var buildings: [Building] = []
    private(set) var x = 6.0
    private(set) var y = 0.0
    private(set) var speed = 0.0
    private(set) var motion = Motion.riding
    private(set) var lives = Self.startingLives
    private(set) var gapsCleared = 0
    private(set) var points = 0
    private(set) var lastLandingAt: TimeInterval?
    private(set) var respawnedAt: TimeInterval?
    /// Index of the roof under the rider, or the one just left.
    private(set) var current = 0
    private var random: GameRandom

    init(configuration: GameConfiguration) {
        self.configuration = configuration
        random = GameRandom(seed: configuration.seed)
        while buildings.count < 8 { addBuilding() }
    }

    var result: Int? { points }
    var building: Building { buildings[current - buildings[0].index] }
    var targetWatts: Double { building.effort * steadyWatts }
    var distanceToEdge: Double { max(building.end - x, 0) }
    /// Whether the speed right now would clear the next gap.
    var isFastEnough: Bool { speed >= Self.speed(effort: building.effort) }

    static func speed(effort: Double) -> Double { 9 * max(effort, 0).squareRoot() }

    /// Seconds in the air when the next roof is `rise` metres higher.
    static func airTime(rise: Double) -> Double {
        (launch + max(launch * launch - 2 * gravity * rise, 0).squareRoot()) / gravity
    }

    private mutating func addBuilding() {
        let index = (buildings.last?.index ?? -1) + 1
        let start = buildings.last.map { $0.end + $0.gap } ?? 0
        let height = nextHeight
        // Every third to fifth jump is a big one, and jumps get harder as you go.
        let progress = min(Double(index) / 30, 1)
        sinceBig += 1
        let big = index > 1 && (sinceBig >= 5 || (sinceBig >= 3 && random.chance(0.5)))
        if big { sinceBig = 0 }
        let effort = big ? random.value(1.5...1.8) + 0.5 * progress : random.value(0.65...1.0) + 0.2 * progress
        // A big jump comes with a long run-up; the next roof is long enough to recover on.
        let seconds = index == 0 ? 9 : big ? random.value(8.5...10.5) : random.value(4.5...7)
        let rise = index == 0 ? 0 : random.value(-1.4...1.0)
        nextHeight = (height + rise).clamped(to: -4...4)
        let length = seconds * Self.speed(effort: 1)
        buildings.append(Building(index: index, start: start, length: length, height: height,
                                  gap: Self.speed(effort: effort) * Self.airTime(rise: nextHeight - height), effort: effort))
    }

    private var nextHeight = 0.0
    private var sinceBig = 1

    mutating func step(_ dt: TimeInterval, input: GameInput) {
        guard !isOver else { return }
        elapsed += dt
        let goal = Self.speed(effort: input.watts / steadyWatts)
        switch motion {
        case .riding:
            speed.ease(to: goal, over: goal > speed ? 0.7 : 1.3, dt: dt)
            if speed < 0.4, goal < 0.4 { speed = 0 }
            x += speed * dt
            y = building.height
            if x >= building.end {
                motion = .airborne(vertical: Self.launch)
                events.append(.jumped)
            }
        case .airborne(var vertical):
            x += speed * dt
            y += vertical * dt - Self.gravity * dt * dt / 2
            vertical -= Self.gravity * dt
            motion = .airborne(vertical: vertical)
            let next = buildings[current - buildings[0].index + 1]
            // A little forgiveness, so a jump that looks good is good.
            if x >= next.start - 0.35, y <= next.height, y > next.height - 0.9, vertical < 0 {
                land(on: next)
            } else if y < next.height - 0.9 {
                motion = .falling(since: elapsed, vertical: vertical)
                lives -= 1
                events.append(.lostLife)
            }
        case .falling(let since, var vertical):
            let next = buildings[current - buildings[0].index + 1]
            x = min(x + speed * dt * 0.4, next.start - 0.6)
            vertical -= Self.gravity * dt
            y += vertical * dt
            motion = .falling(since: since, vertical: vertical)
            if elapsed - since >= Self.respawnSeconds {
                if lives == 0 { return finish() }
                moveOn(to: next)
                x = next.start + 3
                speed = min(speed, Self.speed(effort: 0.7))
                respawnedAt = elapsed
            }
        }
        if elapsed >= timeLimit, motion == .riding { finish() }
    }

    private mutating func land(on next: Building) {
        let cleared = building
        gapsCleared += 1
        points += Int((cleared.effort * 100).rounded())
        moveOn(to: next)
        x = max(x, next.start + 0.1)
        lastLandingAt = elapsed
        events.append(.landed)
        if cleared.isBigJump { events.append(.escaped) }
    }

    private mutating func moveOn(to next: Building) {
        current = next.index
        y = next.height
        motion = .riding
        addBuilding()
        if buildings.count > 11 { buildings.removeFirst() }
    }

    private mutating func finish() {
        isOver = true
        events.append(.finished)
    }
}
