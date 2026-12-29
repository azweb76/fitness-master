import Foundation

/// A hill climb course worth riding again, with your best ride on it.
struct SavedHillCourse: Codable, Hashable, Identifiable, Sendable {
    var configuration: GameConfiguration
    var bestSeconds: Int
    var date: Date
    var ghost: GhostRide

    var id: UInt64 { configuration.seed ^ UInt64(configuration.minutes) }
}

/// What you've done on one expedition level with one machine.
struct ExpeditionRecord: Codable, Hashable, Sendable {
    var bestSeconds: Int
    /// Stars add up over trips: you can win the relics one day and beat the time on another.
    var stars: Set<ExpeditionGame.Star>
}

/// Best results, saved courses and game settings for one person, kept on this device.
struct GameBook: Codable, Hashable, Sendable {
    static let savedCourseLimit = 12

    /// Best result by game and length.
    private(set) var bests: [String: Int] = [:]
    private(set) var courses: [SavedHillCourse] = []
    private(set) var steadyWatts: [String: Int] = [:]
    var minutes: Int = 5
    /// Finished expedition levels by level and machine. Optional, because books from before the expedition don't have it.
    private var expedition: [String: ExpeditionRecord]?
    /// The machine last picked on the expedition map.
    private var expeditionMachine: RogueEchoMachine?

    private static func key(_ configuration: GameConfiguration) -> String {
        "\(configuration.kind.rawValue).\(configuration.minutes)"
    }

    func best(for configuration: GameConfiguration) -> Int? {
        guard configuration.kind != .expedition else {
            return record(level: ExpeditionLevel.level(configuration.level).number, on: configuration.machine)?.bestSeconds
        }
        return bests[Self.key(configuration)]
    }

    // MARK: Expedition

    var machineOnExpedition: RogueEchoMachine {
        get { expeditionMachine ?? .bike }
        set { expeditionMachine = newValue }
    }

    private static func key(level: Int, _ machine: RogueEchoMachine) -> String { "\(level).\(machine.rawValue)" }

    func record(level: Int, on machine: RogueEchoMachine) -> ExpeditionRecord? { expedition?[Self.key(level: level, machine)] }

    /// The furthest level you can start. Finishing a level on any machine opens the next one for all three.
    var openLevel: Int {
        let finished = ExpeditionLevel.all.prefix { level in RogueEchoMachine.allCases.contains { record(level: level.number, on: $0) != nil } }
        return min(finished.count + 1, ExpeditionLevel.all.count)
    }

    func stars(on machine: RogueEchoMachine) -> Int {
        ExpeditionLevel.all.reduce(0) { $0 + (record(level: $1.number, on: machine)?.stars.count ?? 0) }
    }

    private mutating func record(_ trip: ExpeditionGame, seconds: Int) -> Bool {
        let key = Self.key(level: trip.level.number, trip.machine), old = expedition?[key]
        let best = min(seconds, old?.bestSeconds ?? .max)
        expedition = expedition ?? [:]
        expedition?[key] = ExpeditionRecord(bestSeconds: best, stars: trip.stars.union(old?.stars ?? []))
        return old.map { seconds < $0.bestSeconds } ?? true
    }

    // MARK: Results

    func steadyWatts(for machine: RogueEchoMachine) -> Int {
        steadyWatts[machine.rawValue] ?? GameConfiguration.defaultSteadyWatts(for: machine)
    }

    mutating func setSteadyWatts(_ watts: Int, for machine: RogueEchoMachine) {
        let range = GameConfiguration.steadyWattsRange
        steadyWatts[machine.rawValue] = min(max(watts, range.lowerBound), range.upperBound)
    }

    func course(matching configuration: GameConfiguration) -> SavedHillCourse? {
        courses.first { $0.configuration.seed == configuration.seed && $0.configuration.minutes == configuration.minutes }
    }

    /// Keeps a finished game's result. Returns true for a new best.
    mutating func record(_ game: any PowerGame, at date: Date) -> Bool {
        guard let result = game.result else { return false }
        if let trip = game as? ExpeditionGame { return record(trip, seconds: result) }
        let configuration = game.configuration
        if let climb = game as? HillClimbGame { save(climb, seconds: result, at: date) }
        let previous = best(for: configuration)
        let isBest = previous.map { configuration.kind.isRace ? result < $0 : result > $0 } ?? (result > 0)
        if isBest { bests[Self.key(configuration)] = result }
        return isBest
    }

    private mutating func save(_ climb: HillClimbGame, seconds: Int, at date: Date) {
        var saved = SavedHillCourse(configuration: climb.configuration, bestSeconds: seconds, date: date, ghost: climb.recording)
        if let old = course(matching: climb.configuration), old.bestSeconds <= seconds {
            saved = old
            saved.date = date
        }
        courses.removeAll { $0.id == saved.id }
        courses.insert(saved, at: 0)
        if courses.count > Self.savedCourseLimit { courses.removeLast(courses.count - Self.savedCourseLimit) }
    }

    mutating func removeCourse(_ id: UInt64) { courses.removeAll { $0.id == id } }
}
