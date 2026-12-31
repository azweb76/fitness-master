import Foundation

/// What you're doing right now, for one step of a ride.
struct RideInput: Hashable, Sendable {
    var watts: Double
    /// Turns of the pedals a minute.
    var cadence = 0.0
    var heartRate: Double?
    /// Where you steer: -1 is left, 1 is right.
    var steer = 0.0
}

enum RideEvent: Hashable, Sendable {
    /// A climb to work on starts soon.
    case climbAhead
    case climbStarted, climbHeld, climbMissed
    case jumped, landed
    case zone(ZoneNudge)
    case finished
    /// The trail splits soon, and you took one of its lines.
    case forkAhead, forked(isHigh: Bool)
    case hitRock
    case sprint, sprintOver
    case lap(BikeRide.Lap)
    /// You went by the pacer, or it went by you.
    case passedPacer, pacerPassed
}

/// Eases the hills so they don't push your heart rate out of its zone.
struct HillKeeper: Hashable, Sendable {
    /// How much of each climb the trainer acts out: 0 is flat, 1 is the hill as it looks.
    private(set) var strength = 0.6
    private var slow: Double?
    private var trend = 0.0

    /// - Parameter isClimbing: A heart rate that's low on the flat says nothing about the next hill, so hills only get
    ///   harder while you're on one.
    mutating func step(_ dt: TimeInterval, heartRate: Double?, range: HeartRateRange?, isClimbing: Bool) {
        guard let heartRate, let range else {
            // Nobody to ask, so the hills go back to moderate.
            strength += (0.6 - strength) * (1 - exp(-dt / 30))
            slow = nil
            trend = 0
            return
        }
        let before = slow ?? heartRate
        let now = before + (heartRate - before) * (1 - exp(-dt / 8))
        slow = now
        if dt > 0 { trend += ((now - before) / dt - trend) * (1 - exp(-dt / 10)) }
        // The heart follows the legs by about half a minute, so go by where it's heading.
        let heading = now + (trend * 20).clamped(to: -12...12)
        let over = heading - Double(range.high), under = Double(range.low) - heading
        if over > 0 { strength -= (0.004 + 0.003 * over) * dt }
        else if under > 0, isClimbing { strength += 0.003 * dt }
        strength = strength.clamped(to: 0...1)
    }
}

/// A ride on a made-up trail. Pure rules: no timers, no drawing and no Bluetooth.
struct BikeRide: Sendable {
    /// A climb worked on, and the watts you held for it.
    struct Climb: Hashable, Sendable {
        let number: Int
        let target: Double
        fileprivate(set) var seconds: TimeInterval = 0
        fileprivate(set) var watts = 0.0
        fileprivate(set) var isOver = false

        /// Close enough counts: 95% of the target.
        var isHeld: Bool { watts >= target * 0.95 }
    }

    struct Flight: Hashable, Sendable {
        let takeoff: TimeInterval
        let seconds: TimeInterval
        let height: Double

        /// Metres above the trail.
        func lift(at time: TimeInterval) -> Double {
            let t = ((time - takeoff) / seconds).clamped(to: 0...1)
            return height * 4 * t * (1 - t)
        }
    }

    /// A stretch you marked with the lap button.
    struct Lap: Hashable, Sendable {
        let number: Int
        let seconds: TimeInterval
        let metres: Double
        let watts: Double
    }

    /// A short burst: for a few seconds the bike goes as if you pushed harder than you do. Then it fills up again.
    struct Boost: Hashable, Sendable {
        static let seconds: TimeInterval = 8, refill: TimeInterval = 75, gain = 1.3

        /// From 0 to 1. Full is ready.
        fileprivate(set) var charge = 1.0
        fileprivate(set) var left: TimeInterval = 0

        var isOn: Bool { left > 0 }
        var isReady: Bool { charge >= 1 && !isOn }
    }

    /// A rider who holds a set power on the same trail, from the same start.
    struct Pacer: Hashable, Sendable {
        /// Its steady power. On an interval ride it does the climbs and the rests at their share of it.
        let watts: Double
        fileprivate(set) var distance = 0.0
        fileprivate(set) var speed = 0.0
    }

    /// How fast steering takes you across the trail: halves of its width a second.
    static let steerSpeed = 1.1

    let plan: RidePlan
    /// The heart rates to stay in on a zone 2 ride. Nil without a max heart rate to work from.
    let zone: HeartRateRange?
    private(set) var trail: TrailCourse
    private(set) var elapsed: TimeInterval = 0
    private(set) var distance = 0.0
    private(set) var speed = 0.0
    /// Turns of the pedals so far.
    private(set) var crank = 0.0
    private(set) var isOver = false
    private(set) var events: [RideEvent] = []
    private(set) var climbs: [Climb] = []
    private(set) var hills = HillKeeper()
    private(set) var flight: Flight?
    private(set) var jumps = 0
    /// Metres climbed.
    private(set) var ascent = 0.0
    /// Work done so far, in joules.
    private(set) var work = 0.0
    /// Seconds with a heart rate on the steady part, and how many of them were in the zone.
    private(set) var measuredSeconds: TimeInterval = 0
    private(set) var zoneSeconds: TimeInterval = 0
    /// Where you are across the trail: -1 is the left edge and 1 the right. On a fork, across the line you took.
    private(set) var lateral = 0.0
    /// The line you're on while the trail is split.
    private(set) var line: TrailSide?
    private(set) var rocksHit = 0
    private(set) var rocksPassed = 0
    private(set) var boost = Boost()
    private(set) var laps: [Lap] = []
    private(set) var pacer: Pacer?
    private var lapStart: (elapsed: TimeInterval, distance: Double, work: Double) = (0, 0, 0)
    private var isAheadOfPacer: Bool?
    private var heartRate: Double?
    private var coach = ZoneCoach()
    private var warnedFor: Double?
    private var warnedFork: Double?

    init(plan: RidePlan, zone: HeartRateRange? = nil) {
        trail = TrailCourse(plan: plan)
        self.plan = trail.plan
        self.zone = plan.goal == .zoneTwo ? zone : nil
        pacer = plan.pacerWatts.map { Pacer(watts: Double($0.clamped(to: RidePlan.steadyWattsRange))) }
    }

    // MARK: What the screen and the trainer need

    var section: RideSection { trail.section(at: distance) ?? RideSection(kind: .coolDown, start: 0, end: trail.length, effort: nil) }
    var progress: Double { (distance / trail.length).clamped(to: 0...1) }
    /// The fork you're on, and whether you took its line over the hill.
    var fork: TrailFork? { trail.fork(at: distance) }
    var isOnHighLine: Bool { fork.map { $0.high == line } ?? false }
    /// Metres the line you took is above the other one.
    var lineLift: Double { isOnHighLine ? fork?.lift(at: distance) ?? 0 : 0 }
    /// The slope you see.
    var grade: Double { trail.grade(at: distance) + (isOnHighLine ? fork?.grade(at: distance) ?? 0 : 0) }
    /// The slope you feel. On a zone 2 ride the climbs ease off when your heart rate gets too high.
    var feltGrade: Double { felt(grade) }
    /// A fork coming up in the next few seconds.
    var forkAhead: TrailFork? { fork == nil ? trail.nextFork(after: distance, within: max(speed, 2) * 9) : nil }
    /// Metres the pacer is ahead of you. Negative when it's behind.
    var pacerGap: Double? { pacer.map { $0.distance - distance } }
    /// The same in seconds, at the speed of whoever is behind.
    var pacerSeconds: TimeInterval? {
        guard let pacer, let gap = pacerGap else { return nil }
        return gap / max(gap > 0 ? speed : pacer.speed, 2)
    }

    private func felt(_ grade: Double) -> Double {
        guard plan.goal == .zoneTwo, grade > 0 else { return grade }
        return grade * hills.strength
    }
    /// The slope for the trainer, with the drag of a dirt trail added.
    var trainerRoad: Double { feltGrade + plan.ground.rolling - TrainerRoad.rolling }
    var targetWatts: Double? { section.effort.map { $0 * Double(plan.steadyWatts) } }
    var averageWatts: Double { elapsed > 0 ? work / elapsed : 0 }
    var averageSpeed: Double { elapsed > 0 ? distance / elapsed : 0 }
    /// Legs turn about a quarter of what they burn into work, so a kilojoule on the pedals is about a kilocalorie eaten.
    var kilocalories: Int { Int((work / 1000).rounded()) }
    var climbsHeld: Int { climbs.filter { $0.isOver && $0.isHeld }.count }
    var climbsDone: Int { climbs.filter(\.isOver).count }
    var zoneShare: Double? { measuredSeconds >= 60 ? zoneSeconds / measuredSeconds : nil }
    /// Metres above the ground right now.
    var lift: Double { flight?.lift(at: elapsed) ?? 0 }
    var zoneStatus: HeartRateRange.Status? {
        guard let heartRate, let zone else { return nil }
        return zone.status(heartRate, margin: ZoneCoach.margin)
    }

    /// Seconds until the next climb at this speed. Nil when it isn't soon.
    var secondsToClimb: TimeInterval? {
        guard !section.isWork, let next = trail.nextWork(after: distance), speed > 1 else { return nil }
        let seconds = (next.start - distance) / speed
        return seconds <= 12 ? seconds : nil
    }

    /// Seconds left of this climb at this speed.
    var secondsLeft: TimeInterval? {
        guard section.isWork, speed > 0.5 else { return nil }
        return (section.end - distance) / speed
    }

    mutating func takeEvents() -> [RideEvent] {
        defer { events = [] }
        return events
    }

    // MARK: Buttons

    /// Starts a sprint, if it's ready.
    @discardableResult
    mutating func sprint() -> Bool {
        guard boost.isReady, !isOver else { return false }
        boost.charge = 0
        boost.left = Boost.seconds
        events.append(.sprint)
        return true
    }

    /// Ends the lap here and starts the next one.
    mutating func lap() {
        let seconds = elapsed - lapStart.elapsed
        // A second press right away is a slip of the thumb.
        guard seconds >= 5, !isOver else { return }
        let lap = Lap(number: laps.count + 1, seconds: seconds, metres: distance - lapStart.distance, watts: (work - lapStart.work) / seconds)
        laps.append(lap)
        lapStart = (elapsed, distance, work)
        events.append(.lap(lap))
    }

    // MARK: Rules

    /// Advances in short, equal steps so the result doesn't depend on the display's frame rate.
    mutating func advance(_ seconds: TimeInterval, input: RideInput, nudge: Double = 0) {
        // A step sideways all at once, from a control that can't be held down.
        if nudge != 0, flight == nil { lateral = (lateral + nudge).clamped(to: -0.9...0.9) }
        var left = min(max(seconds, 0), 0.5)
        while left > 0.0001, !isOver {
            let dt = min(left, 1.0 / 60)
            step(dt, input)
            left -= dt
        }
    }

    private mutating func step(_ dt: TimeInterval, _ input: RideInput) {
        let watts = max(input.watts, 0), here = section
        elapsed += dt
        work += watts * dt
        crank += max(input.cadence, 0) / 60 * dt
        heartRate = input.heartRate
        followHeart(dt, here)

        charge(dt, watts)
        speed = RidePhysics.step(speed: speed, watts: watts * (boost.isOn ? Boost.gain : 1), grade: feltGrade, kilograms: plan.kilograms,
                                 rolling: plan.ground.rolling, dt: dt)
        let before = distance, heightBefore = trail.height(at: before) + lineLift
        distance += speed * dt
        steer(dt, input.steer, from: before)
        ascent += max(trail.height(at: distance) + lineLift - heightBefore, 0)
        pace(dt)
        let furthest = max(distance, pacer?.distance ?? 0)
        if furthest + TrailCourse.ahead * 0.5 > trail.built { trail.build(to: furthest + TrailCourse.ahead) }

        workOnClimb(dt, watts, here)
        fly(from: before)
        if distance >= trail.length {
            distance = trail.length
            endClimb()
            isOver = true
            events.append(.finished)
        }
    }

    private mutating func charge(_ dt: TimeInterval, _ watts: Double) {
        if boost.isOn {
            boost.left -= dt
            if boost.left <= 0 {
                boost.left = 0
                events.append(.sprintOver)
            }
        } else if watts > 15 {
            // It fills while you pedal, not while you coast.
            boost.charge = min(boost.charge + dt / Boost.refill, 1)
        }
    }

    /// Moves you across the trail, onto one line of a fork, and into or around the rocks.
    private mutating func steer(_ dt: TimeInterval, _ steer: Double, from before: Double) {
        if flight == nil, speed > 0.5 { lateral = (lateral + steer.clamped(to: -1...1) * Self.steerSpeed * dt).clamped(to: -0.9...0.9) }
        if let fork {
            if line == nil {
                // Whichever side you're on where it splits. Dead centre stays low.
                let low: TrailSide = fork.high == .left ? .right : .left
                line = lateral == 0 ? low : lateral < 0 ? .left : .right
                events.append(.forked(isHigh: line == fork.high))
            }
        } else {
            line = nil
            if let next = trail.nextFork(after: distance, within: max(speed, 2) * 9), warnedFork != next.start {
                warnedFork = next.start
                events.append(.forkAhead)
            }
        }
        for rock in trail.rocks(from: before, to: distance) {
            rocksPassed += 1
            // A jump carries you over.
            guard flight == nil, abs(rock.side - lateral) < TrailRock.reach else { continue }
            rocksHit += 1
            speed *= 0.6
            events.append(.hitRock)
        }
    }

    private mutating func pace(_ dt: TimeInterval) {
        guard var pacer, pacer.distance < trail.length else { return }
        var watts = pacer.watts
        if plan.goal == .intervals { watts *= trail.section(at: pacer.distance)?.effort ?? 0.6 }
        // It rides the low line, and feels the hills as you do.
        pacer.speed = RidePhysics.step(speed: pacer.speed, watts: watts, grade: felt(trail.grade(at: pacer.distance)), kilograms: plan.kilograms,
                                       rolling: plan.ground.rolling, dt: dt)
        pacer.distance = min(pacer.distance + pacer.speed * dt, trail.length)
        self.pacer = pacer
        // A few metres either way don't count as passing, and neither does the start.
        let gap = pacer.distance - distance
        guard abs(gap) > 4 else { return }
        let isAhead = gap < 0
        if let was = isAheadOfPacer, was != isAhead, elapsed > 20 { events.append(isAhead ? .passedPacer : .pacerPassed) }
        isAheadOfPacer = isAhead
    }

    private mutating func followHeart(_ dt: TimeInterval, _ here: RideSection) {
        guard plan.goal == .zoneTwo else { return }
        let isSteady = here.kind == .steady
        // While you warm up the heart rate is meant to be low, and that's no reason to make the hills harder.
        hills.step(dt, heartRate: isSteady || (heartRate ?? 0) > Double(zone?.high ?? .max) ? heartRate : nil, range: zone,
                   isClimbing: grade > 0.01)
        guard isSteady, let zone else { return }
        if let heartRate {
            measuredSeconds += dt
            if zone.status(heartRate, margin: ZoneCoach.margin) == .inZone { zoneSeconds += dt }
        }
        if let nudge = coach.update(bpm: heartRate, range: zone, now: Date(timeIntervalSinceReferenceDate: elapsed), active: true) {
            events.append(.zone(nudge))
        }
    }

    private mutating func workOnClimb(_ dt: TimeInterval, _ watts: Double, _ here: RideSection) {
        if case .work(let number) = here.kind {
            if climbs.last?.number != number {
                climbs.append(Climb(number: number, target: (here.effort ?? 1) * Double(plan.steadyWatts)))
                events.append(.climbStarted)
            }
            let last = climbs.count - 1
            climbs[last].seconds += dt
            climbs[last].watts += (watts - climbs[last].watts) * dt / climbs[last].seconds
        } else {
            endClimb()
            if let next = trail.nextWork(after: distance), warnedFor != next.start, (next.start - distance) < max(speed, 2) * 10 {
                warnedFor = next.start
                events.append(.climbAhead)
            }
        }
    }

    private mutating func endClimb() {
        guard let last = climbs.last, !last.isOver else { return }
        climbs[climbs.count - 1].isOver = true
        events.append(last.isHeld ? .climbHeld : .climbMissed)
    }

    private mutating func fly(from before: Double) {
        if let flight, elapsed >= flight.takeoff + flight.seconds {
            self.flight = nil
            events.append(.landed)
        }
        guard flight == nil, let jump = trail.feature(at: distance), jump.kind == .jump,
              before < jump.lip, distance >= jump.lip, speed >= jump.launchSpeed else { return }
        // Long enough to come down on the far ramp, or past it when you're fast.
        let seconds = (jump.length * 0.55 / speed).clamped(to: 0.45...1.1)
        flight = Flight(takeoff: elapsed, seconds: seconds, height: (0.25 + 0.07 * speed).clamped(to: 0.4...1.3))
        jumps += 1
        events.append(.jumped)
    }
}
