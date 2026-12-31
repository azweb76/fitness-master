import Foundation

/// Travel a map of 36 courses through twelve lands, each longer than the last. Some you ride, some you row and some you ski.
/// Sprints, lanterns and chases along the way are worth relics.
struct ExpeditionGame: PowerGame {
    struct Challenge: Hashable, Sendable {
        enum State: Hashable, Sendable { case ahead, active, won(at: TimeInterval), lost(at: TimeInterval) }

        static let marks = 10
        /// Flags or lanterns, out of ten, that win the relic.
        static let needed = 6
        /// How close to the target a lantern needs, as a share of steady power.
        static let tolerance = 0.18
        static let startingGap = 12.0

        let kind: ChallengeKind
        let effort: Double
        let start: Double
        let length: Double
        fileprivate(set) var state = State.ahead
        /// Which marks you've earned, in order. A mark is settled when you reach it.
        fileprivate(set) var lit: [Bool] = []
        /// Metres between you and whatever is chasing you.
        fileprivate(set) var gap = Self.startingGap
        fileprivate(set) var isAnnounced = false

        var end: Double { start + length }
        var spacing: Double { length / Double(Self.marks) }
        var litCount: Int { lit.filter { $0 }.count }
        var isSettled: Bool { state != .ahead && state != .active }
        var isWon: Bool { if case .won = state { true } else { false } }

        /// Where a mark stands along the course.
        func place(ofMark index: Int) -> Double { start + (Double(index) + 1) * spacing }

        func isHeld(at effort: Double) -> Bool {
            switch kind {
            case .sprint, .chase: effort >= self.effort * 0.95
            case .lanterns: abs(effort - self.effort) <= Self.tolerance
            }
        }
    }

    enum Star: Int, Codable, CaseIterable, Hashable, Sendable {
        case finish, relics, power
    }

    /// A challenge is announced this long before it starts, so there's time to speed up.
    static let notice: TimeInterval = 5
    static let boostSeconds: TimeInterval = 5
    static let stumbleSeconds: TimeInterval = 3
    /// The average that wins the power star, as a share of steady power.
    static let powerStar = 0.85

    let configuration: GameConfiguration
    let level: ExpeditionLevel
    let feel: ExpeditionFeel
    let course: HillCourse
    private(set) var elapsed: TimeInterval = 0
    private(set) var isOver = false
    var events: [GameEvent] = []
    private(set) var distance = 0.0
    private(set) var speed = 0.0
    /// Average over the whole trip so far, pauses for breath included.
    private(set) var averageWatts = 0.0
    private(set) var challenges: [Challenge]
    /// Counts pulls; the fraction is where the handle is.
    private(set) var strokes = 0.0
    private(set) var strokeRate = 0.0
    /// Seconds left of a relic's burst of speed, and of being caught.
    private(set) var boost: TimeInterval = 0
    private(set) var stumble: TimeInterval = 0

    init(configuration: GameConfiguration) {
        self.configuration = configuration
        level = .level(configuration.level, configuration.difficulty ?? .easy)
        feel = ExpeditionFeel(level.machine)
        course = level.course
        let feel = feel, course = course
        challenges = level.stops.map { stop in
            // A faster machine covers more ground, so its challenges are longer and no harder.
            let seconds: Double = switch stop.kind {
            case .sprint: 10
            case .lanterns: 20
            case .chase: 14
            }
            return Challenge(kind: stop.kind, effort: stop.effort, start: stop.position * course.length,
                             length: seconds * feel.speed(effort: stop.effort, grade: 0))
        }
    }

    // MARK: What the screen shows

    var machine: RogueEchoMachine { level.machine }
    /// Average watts, once you've covered the distance.
    var result: Int? { distance >= course.length ? Int(averageWatts.rounded()) : nil }
    var grade: Double { course.grade(at: distance) }
    var progress: Double { (distance / course.length).clamped(to: 0...1) }
    var isInRhythm: Bool { feel.rhythm?.contains(strokeRate) ?? false }
    var relics: Int { challenges.filter(\.isWon).count }
    /// The average watts that win the power star.
    static func starWatts(steadyWatts: Int) -> Int { Int((Double(steadyWatts) * powerStar).rounded()) }

    /// The relics that win their star: every one on a short level, and nine in ten once there are ten or more.
    static func relicsNeeded(of count: Int) -> Int { (count * 9 + 9) / 10 }

    /// The challenge you're in, or the one you've been warned about.
    var challenge: Challenge? { challenges.first { $0.state == .active } ?? challenges.first { $0.state == .ahead && $0.isAnnounced } }

    var targetWatts: Double { (challenge?.effort ?? feel.effort(grade: grade)) * steadyWatts }

    /// The stars this trip has earned. A level counts only once you reach the end of it.
    var stars: Set<Star> {
        guard let result else { return [] }
        var stars: Set<Star> = [.finish]
        if relics >= Self.relicsNeeded(of: challenges.count) { stars.insert(.relics) }
        if result >= Self.starWatts(steadyWatts: configuration.steadyWatts) { stars.insert(.power) }
        return stars
    }

    // MARK: Rules

    mutating func step(_ dt: TimeInterval, input: GameInput) {
        guard !isOver else { return }
        elapsed += dt
        averageWatts += (max(input.watts, 0) - averageWatts) * dt / elapsed
        let effort = max(input.watts, 0) / steadyWatts
        if let rhythm = feel.rhythm {
            // Without a stroke rate from the monitor, pull at an easy rhythm.
            let usual = (rhythm.lowerBound + rhythm.upperBound) / 2
            let rate = input.watts < 5 ? 0 : input.strokeRate.flatMap { $0 > 0 ? $0 : nil } ?? usual
            strokeRate.ease(to: rate, over: 0.6, dt: dt)
            strokes += strokeRate / 60 * dt
        }

        boost = max(boost - dt, 0)
        stumble = max(stumble - dt, 0)
        var goal = feel.speed(effort: effort, grade: grade) * (isInRhythm ? 1.03 : 1)
        if boost > 0, effort > 0.2 { goal *= 1.25 }
        if stumble > 0 { goal *= 0.45 }
        speed.ease(to: goal, over: stumble > 0 ? 0.4 : goal > speed ? feel.gather : feel.coast, dt: dt)
        distance += speed * (1 + feel.surge * sin(strokes * 2 * .pi)) * dt

        // Only the challenge you're on, and the one after it, can change.
        let next = challenges.firstIndex { !$0.isSettled } ?? challenges.count
        for index in next..<min(next + 2, challenges.count) {
            var challenge = challenges[index]
            step(&challenge, effort: effort, dt: dt)
            challenges[index] = challenge
        }
        if distance >= course.length {
            distance = course.length
            isOver = true
            events.append(.finished)
        }
    }

    private mutating func step(_ challenge: inout Challenge, effort: Double, dt: TimeInterval) {
        if challenge.state == .ahead {
            if !challenge.isAnnounced, challenge.start - distance < max(speed, feel.cruise * 0.5) * Self.notice {
                challenge.isAnnounced = true
                events.append(.warning)
            }
            guard distance >= challenge.start else { return }
            challenge.state = .active
        }
        guard challenge.state == .active else { return }
        switch challenge.kind {
        case .sprint, .lanterns:
            while challenge.lit.count < Challenge.marks, distance >= challenge.place(ofMark: challenge.lit.count) {
                let isHeld = challenge.isHeld(at: effort)
                challenge.lit.append(isHeld)
                if isHeld { events.append(.jumped) }
            }
            if challenge.lit.count == Challenge.marks { settle(&challenge, isWon: challenge.litCount >= Challenge.needed) }
        case .chase:
            challenge.gap = min(challenge.gap + ((effort - challenge.effort) * 6).clamped(to: -5...3) * dt, Challenge.startingGap + 4)
            if challenge.gap <= 0 {
                stumble = Self.stumbleSeconds
                settle(&challenge, isWon: false)
            } else if distance >= challenge.end {
                settle(&challenge, isWon: true)
            }
        }
    }

    private mutating func settle(_ challenge: inout Challenge, isWon: Bool) {
        challenge.state = isWon ? .won(at: elapsed) : .lost(at: elapsed)
        if isWon { boost = Self.boostSeconds }
        events.append(isWon ? .collected : .missed)
    }
}
