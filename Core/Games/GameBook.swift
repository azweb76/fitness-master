import Foundation

/// A hill climb course worth riding again, with your best ride on it.
struct SavedHillCourse: Codable, Hashable, Identifiable, Sendable {
    var configuration: GameConfiguration
    var bestSeconds: Int
    var date: Date
    var ghost: GhostRide

    var id: UInt64 { configuration.seed ^ UInt64(configuration.minutes) }
}

/// What you've done on one expedition level.
struct ExpeditionRecord: Codable, Hashable, Sendable {
    /// The best average for the whole distance.
    var bestWatts: Int
    /// Stars add up over trips: you can win the relics one day and hold your power on another.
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
    /// Finished expedition levels by number. Optional, because books from before the expedition don't have it.
    private var trips: [String: ExpeditionRecord]?

    private static func key(_ configuration: GameConfiguration) -> String {
        "\(configuration.kind.rawValue).\(configuration.minutes)"
    }

    func best(for configuration: GameConfiguration) -> Int? {
        guard configuration.kind != .expedition else {
            return record(level: ExpeditionLevel.level(configuration.level).number)?.bestWatts
        }
        return bests[Self.key(configuration)]
    }

    // MARK: Expedition

    func record(level: Int) -> ExpeditionRecord? { trips?[String(level)] }

    /// The furthest level you can start. Finishing a level opens the next one.
    var openLevel: Int { min(ExpeditionLevel.all.prefix { record(level: $0.number) != nil }.count + 1, ExpeditionLevel.all.count) }

    var stars: Int { ExpeditionLevel.all.reduce(0) { $0 + (record(level: $1.number)?.stars.count ?? 0) } }

    private mutating func record(_ trip: ExpeditionGame, watts: Int) -> Bool {
        let key = String(trip.level.number), old = trips?[key]
        let best = max(watts, old?.bestWatts ?? 0)
        trips = trips ?? [:]
        trips?[key] = ExpeditionRecord(bestWatts: best, stars: trip.stars.union(old?.stars ?? []))
        return old.map { watts > $0.bestWatts } ?? true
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
        if let trip = game as? ExpeditionGame { return record(trip, watts: result) }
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
