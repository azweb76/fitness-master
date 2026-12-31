import Foundation

/// One part of a ride, by where it is on the trail.
struct RideSection: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case warmUp, coolDown
        /// A climb to work on, counted from 1, and the easy ground after it.
        case work(Int), rest
        /// The long part of a zone 2 ride.
        case steady
    }

    let kind: Kind
    let start: Double
    let end: Double
    /// The effort asked for, as a multiple of steady power. Nil where heart rate is the guide.
    let effort: Double?

    var length: Double { end - start }
    var isWork: Bool { if case .work = kind { true } else { false } }
}

/// Something on a mountain bike trail to ride over.
struct TrailFeature: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// A row of small bumps.
        case rollers
        /// A ramp up, a flat top and a ramp down. Fast enough, you fly over the top.
        case jump
    }

    let kind: Kind
    let start: Double
    let length: Double
    /// Metres from the ground to the top.
    let height: Double

    var end: Double { start + length }
    /// Where the ramp up ends.
    var lip: Double { start + length * 0.35 }
    /// Metres a second at the lip that carry you off it.
    var launchSpeed: Double { 5 }

    /// How much it lifts the ground.
    func lift(at x: Double) -> Double {
        let t = (x - start) / length
        guard t > 0, t < 1 else { return 0 }
        switch kind {
        case .rollers:
            // Whole waves, so it starts and ends on the ground.
            let waves = max((length / 7).rounded(), 1)
            return height * 0.5 * (1 - cos(t * waves * 2 * .pi))
        case .jump:
            if t < 0.35 { return height * pow(t / 0.35, 1.6) }
            if t < 0.62 { return height }
            let down = (t - 0.62) / 0.38
            return height * (1 - down * down * (3 - 2 * down))
        }
    }
}

/// A stretch with the same scenery and light.
struct SceneryStretch: Hashable, Sendable {
    enum Land: Hashable, Sendable {
        case known(Landscape)
        /// Country made up from a number: its colors, mountains, trees and rocks.
        case wild(UInt64)
    }

    let land: Land
    let mood: Mood
    let start: Double
    let end: Double
    /// Moves the land along, so coming back to it doesn't look the same.
    let shift: Double
}

/// A trail made up as you go. It's built a little ahead of you, from the plan's seed, so it can be any length.
///
/// The hills fit the ride: every climb of an interval ride is as long as the work should take at the target watts,
/// the ground after it falls away while you rest, and a zone 2 ride rolls gently.
struct TrailCourse: Sendable {
    /// Built at least this far past where you are.
    static let ahead = 3_000.0

    /// A piece whose slope blends from one grade to another. Between pieces nothing jumps.
    private struct Piece: Sendable {
        let start: Double, length: Double
        let from: Double, to: Double
        let height: Double

        func grade(_ x: Double) -> Double {
            let t = ((x - start) / length).clamped(to: 0...1)
            return from + (to - from) * t * t * (3 - 2 * t)
        }

        func height(_ x: Double) -> Double {
            let t = ((x - start) / length).clamped(to: 0...1)
            return height + from * t * length + (to - from) * length * (t * t * t - t * t * t * t / 2)
        }
    }

    let plan: RidePlan
    private(set) var sections: [RideSection] = []
    private(set) var features: [TrailFeature] = []
    private(set) var scenery: [SceneryStretch] = []
    private var pieces: [Piece] = []
    private var random: GameRandom
    private var sceneryRandom: GameRandom
    /// How far the trail is built, its slope there and its height.
    private(set) var built = 0.0
    private var lastGrade = 0.0
    private var lastHeight = 0.0
    private var climbs = 0
    /// The height of the last climb, to give back on the way down.
    private var climbed = 0.0

    init(plan: RidePlan) {
        var plan = plan
        plan.metres = plan.metres.isFinite ? max(plan.metres, RidePlan.leastMetres) : RidePlan.leastMetres
        self.plan = plan
        random = GameRandom(seed: plan.seed)
        // Its own numbers, so the scenery doesn't change with the hills.
        sceneryRandom = GameRandom(seed: plan.seed ^ 0x5CE4_E121_7A11_5EED)
        build(to: Self.ahead)
    }

    var length: Double { plan.metres }
    private var steadyWatts: Double { Double(plan.steadyWatts) }

    // MARK: Asking

    func grade(at x: Double) -> Double {
        guard x >= 0, x < built, let piece = piece(at: x) else { return 0 }
        return piece.grade(x)
    }

    /// Metres above the start, without the bumps.
    func height(at x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < built, let piece = piece(at: x) else { return lastHeight }
        return piece.height(x)
    }

    /// Metres above the start, bumps and jumps included. Only for the eyes: the trainer doesn't act out the bumps.
    func ground(at x: Double) -> Double { height(at: x) + (feature(at: x)?.lift(at: x) ?? 0) }

    func section(at x: Double) -> RideSection? { Self.find(sections, x) { $0.start } }
    func scenery(at x: Double) -> SceneryStretch? { Self.find(scenery, x) { $0.start } }

    func feature(at x: Double) -> TrailFeature? {
        guard let found = Self.find(features, x, { $0.start }), x <= found.end else { return nil }
        return found
    }

    /// The next climb to work on that starts after `x`.
    func nextWork(after x: Double) -> RideSection? {
        guard let here = Self.index(sections, x, { $0.start }) else { return sections.first(where: \.isWork) }
        return sections[(here + 1)...].first(where: \.isWork)
    }

    private func piece(at x: Double) -> Piece? { Self.find(pieces, x) { $0.start } }

    private static func find<T>(_ list: [T], _ x: Double, _ start: (T) -> Double) -> T? {
        index(list, x, start).map { list[$0] }
    }

    /// The last item that starts at or before `x`.
    private static func index<T>(_ list: [T], _ x: Double, _ start: (T) -> Double) -> Int? {
        var low = 0, high = list.count
        while low < high {
            let middle = (low + high) / 2
            if start(list[middle]) <= x { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? low - 1 : nil
    }

    // MARK: Building

    /// Makes sure the trail exists up to `x`, and a run-out past the finish.
    mutating func build(to x: Double) {
        while built < min(x, length) { addSection() }
        if built >= length, built < length + 400 { add(grade: 0, length: length + 500 - built) }
        while (scenery.last?.end ?? 0) < min(x, length + 500) { addScenery() }
    }

    private func speed(effort: Double, grade: Double) -> Double {
        RidePhysics.steadySpeed(watts: effort * steadyWatts, grade: grade, kilograms: plan.kilograms, rolling: plan.ground.rolling)
    }

    /// Five easy minutes each way, or less on a short ride.
    private var warmUpEnd: Double { min(speed(effort: 0.6, grade: 0.005) * 300, length * 0.15) }
    private var coolDownStart: Double { length - min(speed(effort: 0.5, grade: 0) * 300, length * 0.12) }

    private mutating func addSection() {
        if built <= 0 { return addEasy(.warmUp, to: warmUpEnd, effort: plan.goal == .intervals ? 0.6 : nil, steepest: 0.02) }
        let room = coolDownStart - built
        guard room > 1 else { return addEasy(.coolDown, to: length, effort: plan.goal == .intervals ? 0.5 : nil, steepest: 0.01) }
        switch plan.goal {
        case .zoneTwo: addRolling(to: coolDownStart)
        case .intervals:
            if sections.last?.isWork == true { return addRest(room: room) }
            let grade = random.value(plan.intervals.grades)
            // You roll into it with some speed, which carries you up the first metres.
            let rolling = speed(effort: 0.5, grade: 0), carried = 0.5 * rolling * rolling / (2 * TrainerRoad.gravity * grade)
            let wanted = speed(effort: plan.intervals.effort, grade: grade) * plan.intervals.workSeconds + carried
            // A short ride still gets one climb, as long as it has room for.
            if wanted <= room { addClimb(grade: grade, length: wanted) }
            else if climbs == 0 { addClimb(grade: grade, length: room * 0.7) }
            else { addEasy(.rest, to: coolDownStart, effort: 0.55, steepest: 0.02) }
        }
    }

    /// The climb to work on. It's never even, but its average is `grade`, so the target watts always fit it.
    private mutating func addClimb(grade: Double, length: Double) {
        climbs += 1
        let start = built, floor = lastHeight, end = built + length
        let isTrail = plan.ground == .mountainBike
        while end - built > 1 {
            let left = end - built, run = min(random.value(isTrail ? 30...80 : 60...160), left)
            // Steeper and easier in turn, and the last stretch makes up the difference.
            let owed = (floor + grade * length - lastHeight) / left
            let swing = isTrail ? 0.03 : 0.015
            let next = left - run < 30 ? owed : owed + random.value(-swing...swing)
            add(grade: next.clamped(to: 0.005...(grade + 0.03)), length: left - run < 30 ? left : run)
        }
        climbed = max(lastHeight - floor, 0)
        sections.append(RideSection(kind: .work(climbs), start: start, end: built, effort: plan.intervals.effort))
    }

    /// Down again, as long as the rest should take.
    private mutating func addRest(room: Double) {
        let start = built, effort = 0.5
        // Give back about what the climb took, and no steeper than is easy to look at.
        var grade = -0.03
        for _ in 0..<4 {
            let run = speed(effort: effort, grade: grade) * plan.intervals.restSeconds
            grade = (-climbed * 0.9 / max(run, 1)).clamped(to: -0.07 ... -0.005)
        }
        let length = min(speed(effort: effort, grade: grade) * plan.intervals.restSeconds, room)
        let end = built + length
        while end - built > 1 {
            let left = end - built, run = min(random.value(60...180), left)
            // The last bit levels out, so the next climb doesn't start from full speed.
            let next = left <= 90 ? 0 : (grade * random.value(0.5...1.5)).clamped(to: -0.09...0.01)
            let piece = left - run < 60 ? left : run, from = built
            add(grade: next, length: piece)
            addFeature(from: from, to: built, grade: next)
        }
        sections.append(RideSection(kind: .rest, start: start, end: built, effort: effort))
    }

    /// Hills for a steady ride: up and down in turn, never steep for long, and never far from where they started.
    private mutating func addRolling(to limit: Double) {
        // In pieces of a few kilometres, so a very long ride isn't built all at once.
        let start = built, end = min(built + 4_000, limit), isTrail = plan.ground == .mountainBike
        while end - built > 1 {
            let left = end - built, run = min(random.value(isTrail ? 40...130 : 90...320), left)
            let pull = (lastHeight / 60).clamped(to: -1...1)
            let grade: Double
            if random.chance(0.22) { grade = random.value(-0.006...0.006) }
            else if random.value(-1...1) > pull { grade = random.value(isTrail ? 0.015...0.06 : 0.01...0.045) }
            else { grade = -random.value(isTrail ? 0.015...0.06 : 0.01...0.045) }
            let piece = left - run < 40 ? left : run, from = built
            add(grade: grade, length: piece)
            addFeature(from: from, to: built, grade: grade)
        }
        if let last = sections.last, last.kind == .steady {
            sections[sections.count - 1] = RideSection(kind: .steady, start: last.start, end: built, effort: nil)
        } else {
            sections.append(RideSection(kind: .steady, start: start, end: built, effort: nil))
        }
    }

    private mutating func addEasy(_ kind: RideSection.Kind, to end: Double, effort: Double?, steepest: Double) {
        let start = built
        while end - built > 1 {
            let left = end - built, run = min(random.value(80...200), left)
            add(grade: random.value(-steepest * 0.8...steepest), length: left - run < 40 ? left : run)
        }
        // Lands exactly on the finish, however the pieces add up.
        built = max(built, end)
        sections.append(RideSection(kind: kind, start: start, end: end, effort: effort))
    }

    private mutating func add(grade: Double, length: Double) {
        let blend = min(length * 0.4, 25)
        for (piece, to) in [(blend, grade), (length - blend, grade)] where piece > 0 {
            let next = Piece(start: built, length: piece, from: lastGrade, to: to, height: lastHeight)
            pieces.append(next)
            lastHeight = next.height(built + piece)
            built += piece
            lastGrade = to
        }
    }

    /// Bumps and jumps go where you're easing along or rolling down, never on a climb.
    private mutating func addFeature(from: Double, to: Double, grade: Double) {
        guard plan.ground == .mountainBike, grade < 0.012, to - from > 45, random.chance(0.6) else { return }
        if grade < -0.01, random.chance(0.65) {
            let length = random.value(9...14)
            features.append(TrailFeature(kind: .jump, start: from + random.value(20...(to - from - length - 5)), length: length, height: random.value(0.7...1.3)))
        } else {
            let length = (random.value(3...5)).rounded() * 7
            guard to - from > length + 10 else { return }
            features.append(TrailFeature(kind: .rollers, start: from + random.value(5...(to - from - length)), length: length, height: random.value(0.3...0.55)))
        }
    }

    // MARK: Scenery

    private static let roadLands: [Landscape] = [.cove, .farmland, .redwoods, .canyon, .icePass, .jungle, .dunes, .lanternCity, .volcano, .skyIslands]
    private static let trailLands: [Landscape] = [.redwoods, .canyon, .jungle, .dunes, .farmland, .volcano, .icePass]

    private mutating func addScenery() {
        let start = scenery.last?.end ?? 0, isTrail = plan.ground == .mountainBike
        // A new land every few minutes, and at least three on a short ride.
        let run = sceneryRandom.value(1_400...3_200)
        var land = SceneryStretch.Land.wild(sceneryRandom.next())
        if !sceneryRandom.chance(isTrail ? 0.7 : 0.4) {
            let lands = (isTrail ? Self.trailLands : Self.roadLands).filter { .known($0) != scenery.last?.land }
            land = .known(lands[Int(sceneryRandom.next() % UInt64(lands.count))])
        }
        let mood: Mood = switch sceneryRandom.value(0...1) {
        case ..<0.55: .day
        case ..<0.72: .sunset
        case ..<0.82: .mist
        case ..<0.91: .rain
        default: .night
        }
        scenery.append(SceneryStretch(land: land, mood: mood, start: start, end: start + min(run, max(length / 3, 300)),
                                      shift: (sceneryRandom.value(0...1) * 40_000).rounded()))
    }
}
