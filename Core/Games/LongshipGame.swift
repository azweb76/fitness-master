import Foundation

/// Rower: every stroke is an oar pull. Race three rival ships down a river.
struct LongshipGame: PowerGame {
    struct Rival: Hashable, Sendable {
        let id: Int
        /// Average speed, as a multiple of your steady speed.
        let pace: Double
        let phase: Double
        var distance: Double
        var speed = 0.0
    }

    static let cruise = 4.0
    /// Strokes a minute that keep the crew in time.
    static let rhythm = 20.0...30.0

    let configuration: GameConfiguration
    let raceDistance: Double
    private(set) var elapsed: TimeInterval = 0
    private(set) var isOver = false
    var events: [GameEvent] = []
    private(set) var distance = 0.0
    private(set) var speed = 0.0
    private(set) var rivals: [Rival]
    /// Counts strokes; the fraction is where the oars are.
    private(set) var strokes = 0.0
    private(set) var strokeRate = 0.0
    private(set) var place = 4

    init(configuration: GameConfiguration) {
        self.configuration = configuration
        raceDistance = Self.cruise * 60 * Double(configuration.minutes)
        var random = GameRandom(seed: configuration.seed)
        let paces = [random.value(0.90...0.94), random.value(0.97...1.0), random.value(1.02...1.06)]
        rivals = paces.enumerated().map { index, pace in
            Rival(id: index, pace: pace, phase: random.value(0...6), distance: Double(index) * 2)
        }
    }

    var result: Int? { distance >= raceDistance ? Int(elapsed.rounded()) : nil }
    var isInRhythm: Bool { Self.rhythm.contains(strokeRate) }
    var progress: Double { (distance / raceDistance).clamped(to: 0...1) }

    /// Watts that match the ship just ahead, or the one chasing when you lead.
    var targetWatts: Double {
        let ahead = rivals.filter { $0.distance > distance }.min { $0.distance < $1.distance }
        let rival = ahead ?? rivals.max { $0.distance < $1.distance }
        return pow(rival?.pace ?? 1, 3) * steadyWatts
    }

    /// Water pushes back with the cube of speed, so doubling your watts makes the ship about a quarter faster.
    static func speed(effort: Double) -> Double { cruise * cbrt(max(effort, 0)) }

    mutating func step(_ dt: TimeInterval, input: GameInput) {
        guard !isOver else { return }
        elapsed += dt
        // Without a stroke rate from the monitor, the crew rows at an easy rhythm.
        let rate = input.watts < 5 ? 0 : input.strokeRate.flatMap { $0 > 0 ? $0 : nil } ?? 24
        strokeRate.ease(to: rate, over: 0.6, dt: dt)
        strokes += strokeRate / 60 * dt
        let crew = isInRhythm ? 1.03 : 1.0
        speed.ease(to: Self.speed(effort: input.watts / steadyWatts) * crew, over: 1.6, dt: dt)
        distance += speed * dt

        for index in rivals.indices {
            let rival = rivals[index]
            // Rivals surge and tire, and stay close enough to race.
            let surge = 0.05 * sin(elapsed / 11 + rival.phase) + 0.03 * sin(elapsed / 5 + rival.phase * 2)
            let chase = ((distance - rival.distance) / 400).clamped(to: -0.05...0.05)
            rivals[index].speed.ease(to: Self.cruise * (rival.pace + surge + chase), over: 1.6, dt: dt)
            rivals[index].distance += rivals[index].speed * dt
        }

        // A length of clear water settles a place, so two level ships don't keep swapping.
        let before = place
        let ahead = rivals.filter { $0.distance > distance }.count + 1
        if ahead < before, !rivals.contains(where: { $0.distance <= distance && $0.distance > distance - 1.5 }) { place = ahead }
        if ahead > before, !rivals.contains(where: { $0.distance > distance && $0.distance < distance + 1.5 }) { place = ahead }
        if elapsed > 8, place != before { events.append(place < before ? .overtook : .dropped) }

        if distance >= raceDistance {
            place = ahead
            isOver = true
            events.append(.finished)
        }
    }
}
