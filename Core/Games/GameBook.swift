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
    /// Finished expedition levels by number, and by difficulty past easy. Optional, because books from before the expedition don't have it.
    private var trips: [String: ExpeditionRecord]?
    /// Optional, because books from before the expedition had difficulties don't have it.
    private var expeditionDifficulty: ExpeditionDifficulty?
    /// Optional, because books from before the bike rides don't have it.
    private var ridePlan: RidePlan?

    /// The bike ride set up last. The next one starts from it.
    var ride: RidePlan {
        get { ridePlan ?? RidePlan() }
        set { ridePlan = newValue }
    }

    private static func key(_ configuration: GameConfiguration) -> String {
        "\(configuration.kind.rawValue).\(configuration.minutes)"
    }

    func best(for configuration: GameConfiguration) -> Int? {
        guard configuration.kind != .expedition else {
            return record(level: ExpeditionLevel.level(configuration.level).number, on: configuration.difficulty ?? .easy)?.bestWatts
        }
        return bests[Self.key(configuration)]
    }

    // MARK: Expedition

    /// The difficulty picked last. Easy until you change it.
    var difficulty: ExpeditionDifficulty {
        get { expeditionDifficulty ?? .easy }
        set { expeditionDifficulty = newValue }
    }

    /// Easy keeps the plain number, which is how levels were kept before there were difficulties.
    private static func key(level: Int, on difficulty: ExpeditionDifficulty) -> String {
        difficulty == .easy ? String(level) : "\(level)x\(difficulty.rawValue)"
    }

    /// Each difficulty is its own trip up the map: its levels, averages and stars are kept apart.
    func record(level: Int, on difficulty: ExpeditionDifficulty) -> ExpeditionRecord? { trips?[Self.key(level: level, on: difficulty)] }

    /// The level you're on. Finishing a level opens the next one, on the same difficulty.
    func openLevel(on difficulty: ExpeditionDifficulty) -> Int {
        min(ExpeditionLevel.all.prefix { record(level: $0.number, on: difficulty) != nil }.count + 1, ExpeditionLevel.all.count)
    }

    /// You can start every level up to the one you're on, and any you've finished before.
    func isOpen(level: Int, on difficulty: ExpeditionDifficulty) -> Bool {
        level <= openLevel(on: difficulty) || record(level: level, on: difficulty) != nil
    }

    func stars(on difficulty: ExpeditionDifficulty) -> Int {
        ExpeditionLevel.all.reduce(0) { $0 + (record(level: $1.number, on: difficulty)?.stars.count ?? 0) }
    }

    private mutating func record(_ trip: ExpeditionGame, watts: Int) -> Bool {
        let key = Self.key(level: trip.level.number, on: trip.level.difficulty), old = trips?[key]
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
