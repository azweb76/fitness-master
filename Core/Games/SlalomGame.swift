import Foundation

/// Ski trainer: every pull pushes you down the slope and through the gates. Faster runs get twistier.
struct SlalomGame: PowerGame {
    struct Gate: Hashable, Sendable {
        enum State: Hashable, Sendable { case ahead, passed(at: TimeInterval), missed }
        let index: Int
        let distance: Double
        /// Centre of the gate, in metres right of the middle of the slope.
        let x: Double
        var state = State.ahead
    }

    static let gateSpacing = 22.0
    static let halfWidth = 1.7
    static let slopeHalfWidth = 7.5
    /// Metres of slope built ahead of the skier.
    static let horizon = 150.0
    static let bestCombo = 5

    let configuration: GameConfiguration
    private(set) var elapsed: TimeInterval = 0
    private(set) var isOver = false
    var events: [GameEvent] = []
    private(set) var distance = 0.0
    private(set) var speed = 0.0
    private(set) var x = 0.0
    private(set) var sideways = 0.0
    private(set) var gates: [Gate] = []
    /// Where the skier has been, for the tracks in the snow.
    private(set) var track: [(distance: Double, x: Double)] = []
    private(set) var points = 0
    private(set) var combo = 0
    private(set) var gatesPassed = 0
    private(set) var gatesMissed = 0
    private(set) var strokes = 0.0
    private var strokeRate = 0.0
    private var direction = 1.0
    private var random: GameRandom

    init(configuration: GameConfiguration) {
        self.configuration = configuration
        random = GameRandom(seed: configuration.seed)
        while (gates.last?.distance ?? 0) < Self.horizon { addGate(effort: 0.6) }
    }

    var result: Int? { points }
    var nextGate: Gate? { gates.first { $0.state == .ahead } }
    var multiplier: Int { min(1 + combo / 5, Self.bestCombo) }

    static func speed(effort: Double) -> Double { 11 * pow(max(effort, 0), 0.4) }
    static func edge(effort: Double) -> Double { 3.4 * max(effort, 0) }

    /// Metres you can cross between two gates at an effort.
    static func reach(effort: Double) -> Double {
        guard effort > 0 else { return 0 }
        return edge(effort: effort) * gateSpacing / speed(effort: effort)
    }

    /// Watts that still make the next two gates.
    var targetWatts: Double {
        var needed = 0.5, from = x, at = distance
        for gate in gates.filter({ $0.state == .ahead }).prefix(2) {
            let across = max(abs(gate.x - from) - Self.halfWidth * 0.6, 0)
            let along = max(gate.distance - at, 4)
            // Solve edge(e) · along / speed(e) = across for the effort.
            needed = max(needed, pow(across * 11 / (3.4 * along), 1 / 0.6))
            from = gate.x
            at = gate.distance
        }
        return min(needed, 2.5) * steadyWatts
    }

    private mutating func addGate(effort: Double) {
        let index = (gates.last?.index ?? -1) + 1
        let from = gates.last?.x ?? 0
        let wanted = Self.reach(effort: max(effort, 0.35)) * random.value(0.7...0.95)
        // Mostly left, right, left; now and then two the same way.
        if !random.chance(0.18) { direction = -direction }
        if abs(from + direction * wanted) > Self.slopeHalfWidth { direction = from > 0 ? -1 : 1 }
        let x = (from + direction * wanted).clamped(to: -Self.slopeHalfWidth...Self.slopeHalfWidth)
        gates.append(Gate(index: index, distance: (gates.last?.distance ?? 38) + Self.gateSpacing, x: index == 0 ? 0 : x))
    }

    mutating func step(_ dt: TimeInterval, input: GameInput) {
        guard !isOver else { return }
        elapsed += dt
        let effort = input.watts / steadyWatts
        let rate = input.watts < 5 ? 0 : input.strokeRate.flatMap { $0 > 0 ? $0 : nil } ?? 32
        strokeRate.ease(to: rate, over: 0.6, dt: dt)
        strokes += strokeRate / 60 * dt

        speed.ease(to: max(Self.speed(effort: effort), 1.5), over: 0.9, dt: dt)
        distance += speed * dt

        if let gate = nextGate {
            let limit = max(Self.edge(effort: effort), 0.3)
            sideways.ease(to: ((gate.x - x) * 3).clamped(to: -limit...limit), over: 0.16, dt: dt)
        }
        x += sideways * dt
        if track.last.map({ distance - $0.distance >= 0.8 }) ?? true { track.append((distance, x)) }
        if track.count > 60 { track.removeFirst(track.count - 60) }

        for index in gates.indices where gates[index].state == .ahead && gates[index].distance <= distance {
            if abs(gates[index].x - x) <= Self.halfWidth {
                gates[index].state = .passed(at: elapsed)
                gatesPassed += 1
                points += 10 * multiplier
                combo += 1
                events.append(.collected)
            } else {
                gates[index].state = .missed
                gatesMissed += 1
                combo = 0
                events.append(.missed)
            }
        }
        gates.removeAll { $0.distance < distance - 25 }
        while (gates.last?.distance ?? 0) < distance + Self.horizon { addGate(effort: effort) }

        if elapsed >= timeLimit {
            isOver = true
            events.append(.finished)
        }
    }
}
