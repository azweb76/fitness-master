import Foundation

/// A mountain road built from a seed: rolling hills, flats, descents and a few steep kickers.
struct HillCourse: Hashable, Sendable {
    static let spacing = 2.0
    let seed: UInt64
    let length: Double
    /// Slope (rise over run) and height every `spacing` metres.
    let grades: [Double]
    let heights: [Double]

    init(seed: UInt64, length: Double) {
        var random = GameRandom(seed: seed)
        // Knots of the slope: (distance, grade). The road blends from one to the next.
        var knots: [(x: Double, grade: Double)] = [(0, 0), (50, 0)]
        var sinceKicker = 0
        while let last = knots.last, last.x < length - 90 {
            let kind = random.value(0...1)
            sinceKicker += 1
            let grade: Double, run: Double
            if sinceKicker >= 5 || (sinceKicker >= 3 && kind < 0.3) {
                grade = random.value(0.10...0.15)
                run = random.value(35...70)
                sinceKicker = 0
            } else if kind < 0.5 {
                grade = random.value(0.03...0.075)
                run = random.value(70...150)
            } else if kind < 0.72 {
                grade = random.value(-0.01...0.012)
                run = random.value(50...110)
            } else {
                grade = random.value(-0.07 ... -0.025)
                run = random.value(50...100)
            }
            knots.append((last.x + 18, grade))
            knots.append((last.x + 18 + run, grade))
        }
        // The last pull up to the summit.
        let finale = max(length - 70, (knots.last?.x ?? 0) + 5)
        knots += [(finale, 0.09), (length - 12, 0.09), (length, 0), (length + 400, 0)]
        self.init(seed: seed, length: length, knots: knots)
    }

    /// A road through knots of (distance, grade), blending from one to the next.
    init(seed: UInt64, length: Double, knots: [(x: Double, grade: Double)]) {
        self.seed = seed
        self.length = length
        let knots = knots.sorted { $0.x < $1.x }
        let count = Int((length + 300) / Self.spacing) + 1
        var grades: [Double] = [], heights: [Double] = []
        var height = 0.0, knot = 0
        for index in 0..<count {
            let x = Double(index) * Self.spacing
            while knot + 1 < knots.count - 1, knots[knot + 1].x <= x { knot += 1 }
            let from = knots[knot], to = knots[knot + 1]
            let t = ((x - from.x) / max(to.x - from.x, 0.001)).clamped(to: 0...1)
            let grade = from.grade + (to.grade - from.grade) * t * t * (3 - 2 * t)
            grades.append(grade)
            heights.append(height)
            height += grade * Self.spacing
        }
        self.grades = grades
        self.heights = heights
    }

    func grade(at x: Double) -> Double { Self.sample(grades, at: x) }
    func height(at x: Double) -> Double { Self.sample(heights, at: x) }

    private static func sample(_ values: [Double], at x: Double) -> Double {
        let position = (x / spacing).clamped(to: 0...Double(values.count - 1))
        let index = min(Int(position), values.count - 2)
        return values[index] + (values[index + 1] - values[index]) * (position - Double(index))
    }

    var climbing: Double { zip(heights, heights.dropFirst()).reduce(0) { $0 + max($1.1 - $1.0, 0) } }
}

/// Your best ride on a course: distance every half second.
struct GhostRide: Codable, Hashable, Sendable {
    static let interval: TimeInterval = 0.5
    var distances: [Double]

    func distance(at time: TimeInterval) -> Double {
        guard let last = distances.last else { return 0 }
        let position = max(time, 0) / Self.interval
        let index = Int(position)
        guard index + 1 < distances.count else { return last }
        return distances[index] + (distances[index + 1] - distances[index]) * (position - Double(index))
    }
}

/// Air bike: climb a mountain road. The steeper it gets, the more watts hold your speed.
struct HillClimbGame: PowerGame {
    static let cruise = 6.0

    let configuration: GameConfiguration
    let course: HillCourse
    private(set) var elapsed: TimeInterval = 0
    private(set) var isOver = false
    var events: [GameEvent] = []
    private(set) var distance = 0.0
    private(set) var speed = 0.0
    private(set) var recording = GhostRide(distances: [0])
    /// Your best ride on this course, to race against.
    var ghost: GhostRide?
    private var wasOnKicker = false
    private var wasAhead: Bool?

    init(configuration: GameConfiguration) {
        self.configuration = configuration
        course = HillCourse(seed: configuration.seed, length: Self.cruise * 60 * Double(configuration.minutes))
    }

    var result: Int? { distance >= course.length ? Int(elapsed.rounded()) : nil }
    var grade: Double { course.grade(at: distance) }
    var targetWatts: Double { Self.effort(grade: grade) * steadyWatts }
    var progress: Double { (distance / course.length).clamped(to: 0...1) }
    var ghostDistance: Double? { ghost?.distance(at: elapsed) }

    /// Effort that holds cruising speed on a slope: about 0.8 on the flat and 1.8 on a 12% kicker.
    static func effort(grade: Double) -> Double { (0.8 + 8 * grade).clamped(to: 0.3...2.2) }

    static func speed(effort: Double, grade: Double) -> Double {
        let goal = cruise * (1 + 1.1 * (effort - Self.effort(grade: grade)))
        // Ease off on a slope and you slide back, but half your steady watts always creeps up it,
        // so nobody gets stuck under a kicker. A descent keeps you rolling.
        let slowest = grade < -0.02 ? 3 + 30 * -grade
            : effort >= 0.5 ? 0.7 + 1.5 * (effort - 0.5)
            : grade > 0.02 ? -min(2.5, grade * 25) : 0
        return min(max(goal, slowest), 15)
    }

    mutating func step(_ dt: TimeInterval, input: GameInput) {
        guard !isOver else { return }
        elapsed += dt
        speed.ease(to: Self.speed(effort: input.watts / steadyWatts, grade: grade), over: 1.1, dt: dt)
        distance += speed * dt
        if distance <= 0 {
            distance = 0
            speed = max(speed, 0)
        }
        while Double(recording.distances.count) * GhostRide.interval <= elapsed { recording.distances.append(distance) }

        let onKicker = grade >= 0.09
        if onKicker, !wasOnKicker { events.append(.warning) }
        wasOnKicker = onKicker
        if let ghostDistance {
            if let wasAhead {
                // A margin keeps a close race from buzzing on every step.
                if !wasAhead, distance > ghostDistance + 2 { self.wasAhead = true; events.append(.overtook) }
                else if wasAhead, distance < ghostDistance - 2 { self.wasAhead = false; events.append(.dropped) }
            } else if elapsed > 5 { wasAhead = distance >= ghostDistance }
        }
        if distance >= course.length {
            recording.distances.append(distance)
            isOver = true
            events.append(.finished)
        }
    }
}
