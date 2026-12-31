import Foundation

/// The lands on the map, in the order you travel them. Each one is drawn from its own scenery.
enum Landscape: String, Codable, CaseIterable, Hashable, Sendable {
    case cove, farmland, redwoods, canyon, lanternCity, cavern, icePass, jungle, dunes, volcano, skyIslands, moon
}

/// A test on the way. Pass it to win its relic and a burst of speed.
enum ChallengeKind: Hashable, Sendable {
    /// Go hard past ten flags.
    case sprint
    /// Hold an even effort to light ten lanterns.
    case lanterns
    /// Something is after you. Stay ahead of it.
    case chase
}

/// How the course goes: what its slopes, or its currents, ask of you.
enum CourseShape: Hashable, Sendable {
    case gentle, flat, rollers, steps, climb, descent, ramps, jagged, mixed
}

/// The light and the weather. The same land looks different each time you pass through it.
enum Mood: Hashable, Sendable {
    /// The way the land is painted.
    case day
    case sunset, night, rain, mist
}

/// How long every level is. The climbs and the challenges ask for the same watts: there's just more of them.
enum ExpeditionDifficulty: Int, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    /// The raw value is how many times as long as easy it is.
    case easy = 1, medium, hard, legendary

    var id: Self { self }
}

/// One stop on the expedition map: a course that is always the same, on one machine, and longer than the one before it.
struct ExpeditionLevel: Hashable, Identifiable, Sendable {
    struct Stop: Hashable, Sendable {
        let kind: ChallengeKind
        /// The effort it asks for, as a multiple of steady power.
        let effort: Double
        /// How far along the course it starts, from 0 to 1.
        fileprivate(set) var position = 0.0

        static func sprint(_ effort: Double) -> Stop { Stop(kind: .sprint, effort: effort) }
        static func lanterns(_ effort: Double) -> Stop { Stop(kind: .lanterns, effort: effort) }
        static func chase(_ effort: Double) -> Stop { Stop(kind: .chase, effort: effort) }
    }

    /// Starts at 1.
    let number: Int
    let landscape: Landscape
    /// What you ride, row or ski it on.
    let machine: RogueEchoMachine
    let mood: Mood
    let shape: CourseShape
    /// The course: how long each stretch is, relative to the others, and its slope in percent.
    /// On the rower a climb is a current against you and a descent is one that carries you.
    /// This is one lap. A long level has more of them, laid end to end.
    let slopes: [(share: Double, percent: Double)]
    /// The challenges of the whole trip, and of one lap.
    private(set) var stops: [Stop]
    private let lapStops: [Stop]
    private(set) var difficulty = ExpeditionDifficulty.easy

    init(_ number: Int, _ landscape: Landscape, _ machine: RogueEchoMachine, _ mood: Mood, _ shape: CourseShape,
         slopes: [(share: Double, percent: Double)], stops: [Stop]) {
        self.number = number
        self.landscape = landscape
        self.machine = machine
        self.mood = mood
        self.shape = shape
        self.slopes = slopes
        // Spread along the course, with room to get going first and to recover between them.
        let count = Double(stops.count)
        lapStops = stops.enumerated().map { index, stop in
            var stop = stop
            stop.position = (Double(index) + 0.4) / count
            return stop
        }
        self.stops = []
        layStops()
    }

    var id: Int { number }
    /// How much each level is stretched past an even 100 m more than the last. It grows from 1 to 3 along the map,
    /// so the distances climb faster and faster.
    private var growth: Double { pow(3, Double(number - 1) / 35) }

    /// From start to finish: 500 m on the first level and 12 km on the last. Harder trips are two, three or four times that.
    var metres: Int { Int((Double(400 + 100 * number) * growth / 100).rounded()) * 100 * difficulty.rawValue }

    /// Times round the slopes and challenges: enough that a long level isn't a long wait for something to happen.
    var laps: Int { Int(growth.rounded()) * difficulty.rawValue }

    static func == (left: Self, right: Self) -> Bool { left.number == right.number && left.difficulty == right.difficulty }
    func hash(into hasher: inout Hasher) {
        hasher.combine(number)
        hasher.combine(difficulty)
    }

    static func level(_ number: Int?, _ difficulty: ExpeditionDifficulty = .easy) -> ExpeditionLevel {
        all[((number ?? 1) - 1).clamped(to: 0...(all.count - 1))].on(difficulty)
    }

    /// This level at another length. It always starts with the whole easy course.
    func on(_ difficulty: ExpeditionDifficulty) -> ExpeditionLevel {
        guard difficulty != self.difficulty else { return self }
        var level = self
        level.difficulty = difficulty
        level.layStops()
        return level
    }

    private mutating func layStops() {
        let lap = lapStops, laps = laps
        stops = []
        for number in 0..<laps {
            // Every lap starts on another challenge, unless that would put the same kind twice in a row.
            let shift = lap.indices.map { (number + $0) % lap.count }.first { lap[$0].kind != stops.last?.kind } ?? 0
            stops += lap.indices.map { index in
                var stop = lap[(index + shift) % lap.count]
                stop.position = (Double(number) + lap[index].position) / Double(laps)
                return stop
            }
        }
    }

    /// Metres and slopes to travel.
    var course: HillCourse {
        let length = Double(metres), total = slopes.reduce(0) { $0 + $1.share } * Double(laps)
        var knots: [(x: Double, grade: Double)] = [(0, 0)], x = 0.0
        let stretches = (0..<laps).flatMap { _ in slopes }
        for (index, slope) in stretches.enumerated() {
            let end = x + slope.share / total * length, blend = min((end - x) * 0.25, 14), grade = slope.percent / 100
            // Every course starts and ends on the level, so the first and last stretches blend to flat.
            knots.append((x + (index == 0 ? blend * 2 : blend), grade))
            knots.append((end - blend, grade))
            x = end
        }
        knots += [(length, 0), (length + 400, 0)]
        return HillCourse(seed: UInt64(number), length: length, knots: knots)
    }

    /// Three levels in every land, one on each machine, and never the same machine twice in a row.
    static let all: [ExpeditionLevel] = [
        ExpeditionLevel(1, .cove, .bike, .day, .gentle,
                        slopes: [(3, 0), (3, 3), (3, -3), (4, 0), (3, 3.5), (3, -2.5), (3, 0)],
                        stops: [.lanterns(0.90), .chase(1.30)]),
        ExpeditionLevel(2, .cove, .rower, .day, .gentle,
                        slopes: [(3, 0), (4, 2), (3, -2), (3, 0), (3, 3), (4, -3), (2, 0)],
                        stops: [.chase(1.25), .lanterns(1.05)]),
        ExpeditionLevel(3, .cove, .ski, .sunset, .flat,
                        slopes: [(4, 0), (1, 4), (1, -4), (5, 0), (1, 5), (1, -4), (4, 0)],
                        stops: [.sprint(1.40), .chase(1.30)]),
        ExpeditionLevel(4, .farmland, .bike, .day, .rollers,
                        slopes: [(2, 0), (2, 5), (2, -4.5), (2, 5), (2, -4.5), (2, 5.5), (2, -4.5), (2, 5), (2, -3), (2, 4.5), (2, 0)],
                        stops: [.lanterns(1.00), .chase(1.25)]),
        ExpeditionLevel(5, .farmland, .ski, .rain, .rollers,
                        slopes: [(2, 0), (3, 4), (3, -4), (3, 5), (3, -5), (3, 4), (3, -3.5), (2, 0)],
                        stops: [.sprint(1.45), .chase(1.30)]),
        ExpeditionLevel(6, .farmland, .rower, .night, .steps,
                        slopes: [(2, 0), (3, 2), (1, 0), (3, 3), (1, 0), (3, 4), (4, -4), (2, 0)],
                        stops: [.lanterns(0.95), .chase(1.30)]),
        ExpeditionLevel(7, .redwoods, .ski, .day, .climb,
                        slopes: [(2, 0), (7, 2.8), (2, 4.5), (6, 3), (2, 0.5), (4, 4), (3, -5), (2, 0)],
                        stops: [.chase(1.30), .sprint(1.40), .lanterns(1.00)]),
        ExpeditionLevel(8, .redwoods, .bike, .mist, .climb,
                        slopes: [(2, 0), (5, 2.5), (1, 5.5), (5, 3), (1, 6), (4, 3.5), (1, 0), (4, -5), (2, 0)],
                        stops: [.lanterns(0.90), .chase(1.30), .sprint(1.45)]),
        ExpeditionLevel(9, .redwoods, .rower, .rain, .descent,
                        slopes: [(2, 0), (4, 3), (2, 4.5), (1, 0), (7, -3.5), (2, 2), (4, -3), (2, 0)],
                        stops: [.lanterns(1.05), .sprint(1.40), .chase(1.30)]),
        ExpeditionLevel(10, .canyon, .bike, .day, .ramps,
                        slopes: [(2, 0), (1.5, 9), (2, 0), (3, -6), (2, 2), (1.5, 10), (3, 1), (3, -7), (3, 3), (1.5, 11), (3, -5), (3, 0)],
                        stops: [.chase(1.30), .lanterns(1.10), .sprint(1.45)]),
        ExpeditionLevel(11, .canyon, .ski, .night, .ramps,
                        slopes: [(2, 0), (2, 7), (1, 0), (2, -6), (2, 8), (1, 0), (2, -7), (3, 2), (2, 9), (3, -6), (2, 0)],
                        stops: [.sprint(1.50), .chase(1.30), .lanterns(0.90)]),
        ExpeditionLevel(12, .canyon, .rower, .sunset, .descent,
                        slopes: [(2, 0), (3, -5), (2, 6), (3, -6), (2, 7), (3, 2), (3, -6), (2, 8), (2, -4), (2, 0)],
                        stops: [.lanterns(1.00), .chase(1.30), .sprint(1.45)]),
        ExpeditionLevel(13, .lanternCity, .ski, .day, .flat,
                        slopes: [(6, 0), (1, 6), (1, -5), (7, 0), (1, 6), (1, -5), (7, 0), (1, 7), (1, -6), (5, 0)],
                        stops: [.chase(1.30), .sprint(1.45), .lanterns(1.00), .sprint(1.45)]),
        ExpeditionLevel(14, .lanternCity, .bike, .rain, .flat,
                        slopes: [(5, 0), (1, 5), (1, -5), (4, 0), (1, 6), (1, -6), (6, 0), (1, 7), (1, -7), (4, 0), (1, 5), (1, -4), (3, 0)],
                        stops: [.chase(1.30), .sprint(1.50), .chase(1.35), .lanterns(1.10)]),
        ExpeditionLevel(15, .lanternCity, .rower, .mist, .gentle,
                        slopes: [(5, 0), (2, 2.5), (4, 0), (2, -2.5), (4, 0), (2, 3.5), (4, 0), (2, -3), (3, 0)],
                        stops: [.lanterns(1.10), .sprint(1.45), .chase(1.30), .lanterns(1.00)]),
        ExpeditionLevel(16, .cavern, .ski, .day, .descent,
                        slopes: [(2, 0), (6, -4.5), (3, 1), (2, 6), (2, -3), (4, 0), (2, 7), (2, -4), (3, 0), (4, 5.5), (3, 8.5), (2, 0)],
                        stops: [.sprint(1.45), .lanterns(0.90), .chase(1.30), .sprint(1.50)]),
        ExpeditionLevel(17, .cavern, .rower, .mist, .mixed,
                        slopes: [(2, 0), (4, -4), (2, 5), (3, 0), (2, 6.5), (3, -5), (2, 0), (3, 7.5), (2, -3), (4, 4), (2, 8), (2, 0)],
                        stops: [.sprint(1.45), .lanterns(0.90), .chase(1.35), .lanterns(0.95)]),
        ExpeditionLevel(18, .cavern, .bike, .day, .ramps,
                        slopes: [(2, 0), (3, -5), (1, 9), (2, 0), (1, 10), (3, -6), (2, 1), (1, 11), (3, -6), (2, 3), (1, 10), (2, 0), (4, -4), (2, 0)],
                        stops: [.sprint(1.50), .chase(1.35), .lanterns(1.00), .chase(1.35)]),
        ExpeditionLevel(19, .icePass, .ski, .day, .steps,
                        slopes: [(2, 0), (4, 5), (2, 0.5), (4, 6), (2, 0), (4, 7), (2, 1), (2, 10), (2, 0), (8, -6.5), (3, 2), (3, 0)],
                        stops: [.sprint(1.55), .lanterns(1.05), .sprint(1.55), .chase(1.35), .lanterns(1.15)]),
        ExpeditionLevel(20, .icePass, .rower, .mist, .climb,
                        slopes: [(2, 0), (5, 3), (1, 0), (5, 4), (2, 6), (1, 0), (5, 4.5), (2, 7), (6, -5), (2, 0)],
                        stops: [.sprint(1.55), .lanterns(0.90), .sprint(1.50), .lanterns(0.90), .chase(1.30)]),
        ExpeditionLevel(21, .icePass, .bike, .sunset, .steps,
                        slopes: [(2, 0), (3, 5), (1, 0), (3, 6), (1, 0), (3, 7), (1, 0), (3, 8), (1, 0), (2, 10), (8, -7), (3, 0)],
                        stops: [.lanterns(1.15), .sprint(1.50), .chase(1.35), .lanterns(0.95), .chase(1.30)]),
        ExpeditionLevel(22, .jungle, .rower, .day, .jagged,
                        slopes: [(2, 0), (1, 7), (2, -4), (1.5, 6), (1, -5), (3, 1), (1, 8), (2, -4), (2, 4), (1, -6), (1, 9), (3, 0), (1.5, 6), (2, -5), (2, 0)],
                        stops: [.lanterns(1.00), .chase(1.30), .lanterns(1.00), .sprint(1.55), .chase(1.35)]),
        ExpeditionLevel(23, .jungle, .bike, .rain, .jagged,
                        slopes: [(2, 0), (1, 9), (2, -3), (1.5, 6), (1, -7), (3, 1.5), (1, 11), (2, -5), (2, 4), (1, -6), (1, 10), (3, 0), (1.5, 7), (2, -6), (1, 12), (2, -3), (2, 3), (2, 0)],
                        stops: [.chase(1.35), .lanterns(1.00), .chase(1.35), .sprint(1.55), .lanterns(1.15)]),
        ExpeditionLevel(24, .jungle, .ski, .night, .rollers,
                        slopes: [(2, 0), (2, 6), (2, -5), (2, 7), (2, -6), (2, 5), (2, -4), (2, 8), (2, -6), (2, 6), (2, -5), (2, 7), (2, -6), (2, 0)],
                        stops: [.lanterns(0.95), .chase(1.35), .sprint(1.50), .lanterns(0.95), .sprint(1.50)]),
        ExpeditionLevel(25, .dunes, .bike, .day, .rollers,
                        slopes: [(2, 0), (3, 7), (2, -7), (3, 6), (2, -6), (4, 8), (2, -7.5), (3, 5), (2, -5), (4, 9), (3, -7.5), (3, 0)],
                        stops: [.sprint(1.50), .lanterns(1.15), .sprint(1.50), .chase(1.35), .sprint(1.55), .chase(1.35)]),
        ExpeditionLevel(26, .dunes, .ski, .sunset, .climb,
                        slopes: [(2, 0), (6, 3), (1, 8), (1, -2), (6, 4), (1, 9), (1, -2), (6, 4.5), (1, 10), (5, -6), (3, 0)],
                        stops: [.chase(1.35), .lanterns(0.95), .sprint(1.55), .lanterns(0.95), .sprint(1.60), .lanterns(0.95)]),
        ExpeditionLevel(27, .dunes, .rower, .night, .flat,
                        slopes: [(5, 0), (1, 5), (5, 1), (1, 6), (5, 0), (1, -5), (5, 1), (1, 7), (5, 0), (1, -6), (3, 0)],
                        stops: [.lanterns(1.05), .sprint(1.55), .chase(1.35), .lanterns(1.00), .chase(1.35), .lanterns(1.00)]),
        ExpeditionLevel(28, .volcano, .ski, .day, .climb,
                        slopes: [(3, 0), (4, 2.5), (4, 4), (1, 0), (4, 5.5), (3, 7), (1, 0), (3, 8.5), (1.5, 12), (2, 0), (7, -7), (2, 5), (3, -3), (2, 0)],
                        stops: [.lanterns(0.95), .sprint(1.50), .lanterns(1.10), .chase(1.35), .sprint(1.55), .lanterns(1.05)]),
        ExpeditionLevel(29, .volcano, .bike, .mist, .ramps,
                        slopes: [(2, 0), (1, 10), (2, 2), (1, 11), (2, -5), (1, 12), (2, 3), (1, 12), (3, -7), (2, 4), (1, 12.5), (2, 0), (1, 11), (4, -7), (2, 0)],
                        stops: [.chase(1.35), .lanterns(0.90), .sprint(1.50), .chase(1.35), .sprint(1.60), .chase(1.35)]),
        ExpeditionLevel(30, .volcano, .rower, .day, .mixed,
                        slopes: [(2, 0), (3, 5), (2, -5), (2, 8), (1, 0), (3, 6), (3, -6), (2, 9), (2, 2), (3, -6.5), (2, 7), (3, -4), (2, 0)],
                        stops: [.lanterns(1.05), .chase(1.35), .sprint(1.55), .lanterns(1.10), .sprint(1.60), .lanterns(1.10)]),
        ExpeditionLevel(31, .skyIslands, .bike, .day, .mixed,
                        slopes: [(3, 0), (2, 5), (2, -4.5), (2, 5), (2, -4.5), (5, 3), (1.5, 10), (3, 0), (4, -6), (4, 0), (2, 7), (1.5, -5), (2, 8), (1.5, -5), (4, 4), (1.5, 12), (4, -6), (4, 0)],
                        stops: [.lanterns(1.15), .chase(1.40), .sprint(1.60), .chase(1.35), .sprint(1.55), .chase(1.35), .sprint(1.55)]),
        ExpeditionLevel(32, .skyIslands, .rower, .sunset, .steps,
                        slopes: [(2, 0), (3, 4), (1, -2), (3, 5), (1, -2), (3, 6), (1, -3), (3, 7), (1, -3), (2, 9), (6, -5.5), (3, 0)],
                        stops: [.sprint(1.60), .lanterns(1.05), .sprint(1.55), .lanterns(0.90), .chase(1.40), .sprint(1.55), .chase(1.35)]),
        ExpeditionLevel(33, .skyIslands, .ski, .night, .descent,
                        slopes: [(2, 0), (6, 6), (1, 10), (1, 0), (6, -6), (3, 4), (3, -5), (2, 9), (2, 0), (4, -7), (3, 2), (2, 0)],
                        stops: [.sprint(1.55), .chase(1.40), .lanterns(0.95), .chase(1.35), .lanterns(0.95), .chase(1.35), .lanterns(1.15)]),
        ExpeditionLevel(34, .moon, .rower, .day, .jagged,
                        slopes: [(2, 0), (1, 8), (2, -5), (1, 9), (2, 0), (2, 6), (1, -6), (1, 10), (3, 1), (2, -6), (1, 9), (2, 3), (1, -6), (2, 8), (1, 0), (1, 10), (3, -5), (2, 0)],
                        stops: [.sprint(1.55), .lanterns(0.95), .chase(1.35), .sprint(1.60), .chase(1.35), .sprint(1.65), .lanterns(1.00)]),
        ExpeditionLevel(35, .moon, .ski, .day, .steps,
                        slopes: [(2, 0), (3, 5), (1, 0), (3, 6), (1, -3), (3, 7), (1, 0), (3, 8), (1, -3), (2, 10), (2, 0), (1, 12), (7, -7), (2, 4), (3, -4), (2, 0)],
                        stops: [.lanterns(1.10), .chase(1.35), .lanterns(1.05), .chase(1.40), .sprint(1.55), .lanterns(1.00), .sprint(1.60)]),
        ExpeditionLevel(36, .moon, .bike, .day, .mixed,
                        slopes: [(3, 0), (2, 5), (2, -4.5), (5, 3), (1.5, 10), (3, 0), (4, -6), (4, 0), (2, 7), (1.5, -5), (2, 8), (1.5, -5), (4, 4), (1.5, 12), (2, 0), (1, 12.5), (5, -7), (4, 0)],
                        stops: [.sprint(1.65), .chase(1.40), .lanterns(1.05), .sprint(1.60), .chase(1.35), .sprint(1.60), .chase(1.35)]),
    ]
}

/// How each machine moves you. They share challenges and stars, but not the ride.
struct ExpeditionFeel: Sendable {
    let machine: RogueEchoMachine
    /// Metres a second at the target effort.
    let cruise: Double
    /// How much a slope, or a current, adds to the effort.
    private let climb: Double
    /// Seconds to pick up speed, and to lose it.
    let gather: TimeInterval
    let coast: TimeInterval
    /// Strokes a minute that keep an easy rhythm.
    let rhythm: ClosedRange<Double>?
    /// How much each pull surges, as a share of speed.
    let surge: Double

    init(_ machine: RogueEchoMachine) {
        self.machine = machine
        switch machine {
        case .bike: (cruise, climb, gather, coast, rhythm, surge) = (6, 6.5, 1.1, 1.1, nil, 0)
        // A boat is slow to turn effort into speed, and moves in long pulls.
        case .rower: (cruise, climb, gather, coast, rhythm, surge) = (4, 5, 1.6, 2.0, 20...30, 0.24)
        // Skis run on between pulls, so speed from a descent carries you up the next rise.
        case .ski: (cruise, climb, gather, coast, rhythm, surge) = (5, 6, 0.9, 3.2, 30...45, 0.14)
        }
    }

    /// Effort that holds cruising speed on a slope.
    func effort(grade: Double) -> Double { (0.85 + climb * grade).clamped(to: 0.35...1.8) }

    func speed(effort: Double, grade: Double) -> Double {
        let needed = self.effort(grade: grade)
        switch machine {
        case .rower:
            // Water pushes back with the cube of speed. A current behind you carries the boat on its own.
            return max(cruise * cbrt(max(effort, 0) / needed), grade < -0.01 ? 1 - 25 * grade : 0)
        case .bike, .ski:
            // Any real effort creeps up the steepest slope, and nobody slides back.
            let slowest = grade < -0.02 ? cruise * (0.45 - 5 * grade) : effort >= 0.25 ? cruise * (0.1 + 0.3 * (effort - 0.25)) : 0
            let rolling = cruise * (1 + 1.1 * (effort - needed))
            // Stop, and you stop, unless the slope carries you.
            let moving = grade < -0.02 ? 1 : (effort / 0.25).clamped(to: 0...1)
            return min(max(rolling * moving, slowest), cruise * 2.4)
        }
    }
}
