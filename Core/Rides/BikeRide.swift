import Foundation

/// What you're doing right now, for one step of a ride.
struct RideInput: Hashable, Sendable {
    var watts: Double
    /// Turns of the pedals a minute.
    var cadence = 0.0
    var heartRate: Double?
}

enum RideEvent: Hashable, Sendable {
    /// A climb to work on starts soon.
    case climbAhead
    case climbStarted, climbHeld, climbMissed
    case jumped, landed
    case zone(ZoneNudge)
    case finished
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
    private var heartRate: Double?
    private var coach = ZoneCoach()
    private var warnedFor: Double?

    init(plan: RidePlan, zone: HeartRateRange? = nil) {
        trail = TrailCourse(plan: plan)
        self.plan = trail.plan
        self.zone = plan.goal == .zoneTwo ? zone : nil
    }

    // MARK: What the screen and the trainer need

    var section: RideSection { trail.section(at: distance) ?? RideSection(kind: .coolDown, start: 0, end: trail.length, effort: nil) }
    var progress: Double { (distance / trail.length).clamped(to: 0...1) }
    /// The slope you see.
    var grade: Double { trail.grade(at: distance) }
    /// The slope you feel. On a zone 2 ride the climbs ease off when your heart rate gets too high.
    var feltGrade: Double {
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

    // MARK: Rules

    /// Advances in short, equal steps so the result doesn't depend on the display's frame rate.
    mutating func advance(_ seconds: TimeInterval, input: RideInput) {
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

        speed = RidePhysics.step(speed: speed, watts: watts, grade: feltGrade, kilograms: plan.kilograms, rolling: plan.ground.rolling, dt: dt)
        let before = distance
        distance += speed * dt
        ascent += max(trail.height(at: distance) - trail.height(at: before), 0)
        if distance + TrailCourse.ahead * 0.5 > trail.built { trail.build(to: distance + TrailCourse.ahead) }

        workOnClimb(dt, watts, here)
        fly(from: before)
        if distance >= trail.length {
            distance = trail.length
            endClimb()
            isOver = true
            events.append(.finished)
        }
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
