import Foundation

/// Where an expedition level takes you. Each one is drawn from its own scenery.
enum Landscape: String, Codable, CaseIterable, Hashable, Sendable {
    case cove, farmland, redwoods, canyon, lanternCity, cavern, icePass, jungle, volcano, skyIslands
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

/// One stop on the expedition map: a course that is always the same, and longer than the one before it.
struct ExpeditionLevel: Hashable, Identifiable, Sendable {
    struct Stop: Hashable, Sendable {
        let kind: ChallengeKind
        /// How far along the course it starts, from 0 to 1.
        let position: Double
        /// The effort it asks for, as a multiple of steady power.
        let effort: Double

        init(_ kind: ChallengeKind, at position: Double, effort: Double) {
            self.kind = kind
            self.position = position
            self.effort = effort
        }
    }

    /// Starts at 1.
    let number: Int
    let landscape: Landscape
    /// How long the course takes at its target effort.
    let minutes: Int
    /// The shape of the course: how long each stretch is, relative to the others, and its slope.
    /// On the rower a climb is a current against you and a descent is one that carries you.
    let slopes: [(share: Double, grade: Double)]
    let stops: [Stop]

    var id: Int { number }

    static func == (left: Self, right: Self) -> Bool { left.number == right.number }
    func hash(into hasher: inout Hasher) { hasher.combine(number) }

    static func level(_ number: Int?) -> ExpeditionLevel { all[((number ?? 1) - 1).clamped(to: 0...(all.count - 1))] }

    func length(for machine: RogueEchoMachine) -> Double { ExpeditionFeel(machine).pace * 60 * Double(minutes) }

    func course(for machine: RogueEchoMachine) -> HillCourse {
        let length = length(for: machine), total = slopes.reduce(0) { $0 + $1.share }
        var knots: [(x: Double, grade: Double)] = [(0, 0)], x = 0.0
        for (index, slope) in slopes.enumerated() {
            let end = x + slope.share / total * length, blend = min((end - x) * 0.25, 14)
            // Every course starts and ends on the level, so the first and last stretches blend to flat.
            knots.append((x + (index == 0 ? blend * 2 : blend), slope.grade))
            knots.append((end - blend, slope.grade))
            x = end
        }
        knots += [(length, 0), (length + 400, 0)]
        return HillCourse(seed: UInt64(number), length: length, knots: knots)
    }

    static let all: [ExpeditionLevel] = [
        // Gentle dunes along the beach.
        ExpeditionLevel(number: 1, landscape: .cove, minutes: 2,
                        slopes: [(3, 0), (3, 0.03), (3, -0.03), (4, 0), (3, 0.035), (3, -0.025), (3, 0)],
                        stops: [Stop(.lanterns, at: 0.2, effort: 0.95), Stop(.chase, at: 0.6, effort: 1.3)]),
        // Rollers, one after another.
        ExpeditionLevel(number: 2, landscape: .farmland, minutes: 3,
                        slopes: [(2, 0), (2, 0.05), (2, -0.045), (2, 0.05), (2, -0.045), (2, 0.055), (2, -0.045), (2, 0.05), (2, -0.03), (2, 0.045), (2, 0)],
                        stops: [Stop(.sprint, at: 0.16, effort: 1.4), Stop(.lanterns, at: 0.42, effort: 1.0), Stop(.chase, at: 0.72, effort: 1.3)]),
        // One long, steady climb through the trees.
        ExpeditionLevel(number: 3, landscape: .redwoods, minutes: 4,
                        slopes: [(2, 0), (7, 0.028), (2, 0.045), (6, 0.03), (2, 0.005), (4, 0.04), (3, -0.05), (2, 0)],
                        stops: [Stop(.lanterns, at: 0.15, effort: 1.0), Stop(.chase, at: 0.46, effort: 1.3), Stop(.sprint, at: 0.8, effort: 1.45)]),
        // Steep ramps up the walls and fast drops into the gorge.
        ExpeditionLevel(number: 4, landscape: .canyon, minutes: 5,
                        slopes: [(2, 0), (1.5, 0.09), (2, 0), (3, -0.06), (2, 0.02), (1.5, 0.1), (3, 0.01), (3, -0.07), (3, 0.03), (1.5, 0.11), (3, -0.05), (3, 0)],
                        stops: [Stop(.sprint, at: 0.14, effort: 1.4), Stop(.lanterns, at: 0.38, effort: 0.95), Stop(.chase, at: 0.6, effort: 1.35), Stop(.sprint, at: 0.86, effort: 1.5)]),
        // Flat and fast: intervals through the streets.
        ExpeditionLevel(number: 5, landscape: .lanternCity, minutes: 6,
                        slopes: [(6, 0), (1, 0.06), (1, -0.05), (7, 0), (1, 0.06), (1, -0.05), (7, 0), (1, 0.07), (1, -0.06), (5, 0)],
                        stops: [Stop(.sprint, at: 0.1, effort: 1.5), Stop(.lanterns, at: 0.28, effort: 1.05), Stop(.sprint, at: 0.46, effort: 1.55), Stop(.chase, at: 0.64, effort: 1.35), Stop(.sprint, at: 0.86, effort: 1.6)]),
        // Down into the dark, along the floor, and a hard way out.
        ExpeditionLevel(number: 6, landscape: .cavern, minutes: 7,
                        slopes: [(2, 0), (6, -0.045), (3, 0.01), (2, 0.06), (2, -0.03), (4, 0), (2, 0.07), (2, -0.04), (3, 0), (4, 0.055), (3, 0.085), (2, 0)],
                        stops: [Stop(.lanterns, at: 0.1, effort: 0.9), Stop(.sprint, at: 0.27, effort: 1.5), Stop(.lanterns, at: 0.44, effort: 1.1), Stop(.chase, at: 0.62, effort: 1.4), Stop(.lanterns, at: 0.82, effort: 1.15)]),
        // A climb to the pass in steps, then a long run down.
        ExpeditionLevel(number: 7, landscape: .icePass, minutes: 8,
                        slopes: [(2, 0), (4, 0.05), (2, 0.005), (4, 0.06), (2, 0), (4, 0.07), (2, 0.01), (2, 0.1), (2, 0), (8, -0.065), (3, 0.02), (3, 0)],
                        stops: [Stop(.sprint, at: 0.16, effort: 1.45), Stop(.lanterns, at: 0.31, effort: 1.1), Stop(.chase, at: 0.46, effort: 1.4), Stop(.lanterns, at: 0.62, effort: 0.85), Stop(.chase, at: 0.75, effort: 1.4), Stop(.sprint, at: 0.92, effort: 1.55)]),
        // Short, sharp and never the same twice.
        ExpeditionLevel(number: 8, landscape: .jungle, minutes: 9,
                        slopes: [(2, 0), (1, 0.09), (2, -0.03), (1.5, 0.06), (1, -0.07), (3, 0.015), (1, 0.11), (2, -0.05), (2, 0.04), (1, -0.06), (1, 0.1), (3, 0), (1.5, 0.07), (2, -0.06), (1, 0.12), (2, -0.03), (2, 0.03), (2, 0)],
                        stops: [Stop(.chase, at: 0.09, effort: 1.35), Stop(.lanterns, at: 0.24, effort: 1.0), Stop(.sprint, at: 0.38, effort: 1.55), Stop(.chase, at: 0.52, effort: 1.4), Stop(.lanterns, at: 0.68, effort: 1.1), Stop(.sprint, at: 0.8, effort: 1.6), Stop(.chase, at: 0.9, effort: 1.4)]),
        // Up the cone, steeper all the way, then off the far side.
        ExpeditionLevel(number: 9, landscape: .volcano, minutes: 10,
                        slopes: [(3, 0), (4, 0.025), (4, 0.04), (1, 0), (4, 0.055), (3, 0.07), (1, 0), (3, 0.085), (1.5, 0.12), (2, 0), (7, -0.07), (2, 0.05), (3, -0.03), (2, 0)],
                        stops: [Stop(.lanterns, at: 0.09, effort: 1.05), Stop(.sprint, at: 0.22, effort: 1.5), Stop(.chase, at: 0.35, effort: 1.4), Stop(.lanterns, at: 0.49, effort: 1.15), Stop(.chase, at: 0.64, effort: 1.45), Stop(.sprint, at: 0.8, effort: 1.6), Stop(.chase, at: 0.91, effort: 1.4)]),
        // Everything so far, once more, above the clouds.
        ExpeditionLevel(number: 10, landscape: .skyIslands, minutes: 12,
                        slopes: [(3, 0), (2, 0.05), (2, -0.045), (2, 0.05), (2, -0.045), (5, 0.03), (1.5, 0.1), (3, 0), (4, -0.06), (4, 0), (2, 0.07), (1.5, -0.05), (2, 0.08), (1.5, -0.05), (4, 0.04), (1.5, 0.12), (4, -0.06), (4, 0)],
                        stops: [Stop(.sprint, at: 0.07, effort: 1.45), Stop(.lanterns, at: 0.18, effort: 1.0), Stop(.chase, at: 0.3, effort: 1.4), Stop(.sprint, at: 0.42, effort: 1.55), Stop(.lanterns, at: 0.54, effort: 1.15), Stop(.chase, at: 0.66, effort: 1.4), Stop(.lanterns, at: 0.79, effort: 0.95), Stop(.sprint, at: 0.93, effort: 1.7)]),
    ]
}

/// How each machine moves you. The three share courses, challenges and stars, but not the ride.
struct ExpeditionFeel: Sendable {
    let machine: RogueEchoMachine
    /// Metres a second at the target effort.
    let cruise: Double
    /// Metres a second over a whole course, with its sprints and bursts of speed.
    var pace: Double { cruise * (machine == .ski ? 1.12 : 1.03) }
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
