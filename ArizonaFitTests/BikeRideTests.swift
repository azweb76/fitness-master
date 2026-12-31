import Foundation
import XCTest
@testable import ArizonaFit

final class BikeRideTests: XCTestCase {
    private let mile = UnitSystem.metersPerMile

    /// Without rocks and forks unless a test is about them: nobody steers in the others.
    private func plan(_ goal: RideGoal, _ ground: RideGround = .mountainBike, miles: Double = 10, intervals: RideIntervals = .climbs, seed: UInt64 = 7,
                      obstacles: Bool = false) -> RidePlan {
        var plan = RidePlan(goal: goal, intervals: intervals, ground: ground, metres: miles * mile, steadyWatts: 180, seed: seed)
        plan.obstacles = obstacles
        return plan
    }

    /// Rides to the end, asking `effort` what to do four times a second.
    private func finish(_ ride: inout BikeRide, limit: TimeInterval = 40_000, _ effort: (BikeRide) -> RideInput) {
        while !ride.isOver, ride.elapsed < limit { ride.advance(0.25, input: effort(ride)) }
    }

    // MARK: Trail

    func testTheSameSeedMakesTheSameTrailAndAnotherOneDoesNot() {
        var first = TrailCourse(plan: plan(.zoneTwo)), again = first, other = TrailCourse(plan: plan(.zoneTwo, seed: 8))
        for trail in [0, 1, 2] {
            if trail == 0 { first.build(to: 12_000) }
            // The same trail, built in small steps.
            if trail == 1 { for x in stride(from: 0.0, through: 12_000, by: 170) { again.build(to: x) } }
            if trail == 2 { other.build(to: 12_000) }
        }
        let places = stride(from: 0.0, to: 12_000, by: 37)
        XCTAssertEqual(places.map { first.grade(at: $0) }, places.map { again.grade(at: $0) })
        XCTAssertEqual(first.scenery.prefix(3), again.scenery.prefix(3))
        XCTAssertNotEqual(places.map { first.grade(at: $0) }, places.map { other.grade(at: $0) })
        XCTAssertNotEqual(first.scenery.first, other.scenery.first)
    }

    func testTrailsAreSmoothRideableAndCoverTheWholeRide() {
        for goal in RideGoal.allCases {
            for ground in RideGround.allCases {
                for miles in [0.4, 1, 3, 26.2, 50] {
                    for seed in 1...3 as ClosedRange<UInt64> {
                        var trail = TrailCourse(plan: plan(goal, ground, miles: miles, seed: seed))
                        trail.build(to: trail.length)
                        // One look every few metres, and one verdict a trail: a check for every metre takes minutes.
                        let every = 5.0
                        var x = 0.0, height = 0.0, sharpest = 0.0, steepest = 0.0, lowest = 0.0, grade = trail.grade(at: 0)
                        while x < trail.length {
                            let next = trail.grade(at: x + every)
                            sharpest = max(sharpest, abs(next - grade))
                            steepest = max(steepest, next)
                            lowest = min(lowest, next)
                            height += (grade + next) / 2 * every
                            x += every
                            grade = next
                        }
                        XCTAssertLessThan(sharpest, 0.09, "No step in the slope")
                        XCTAssertTrue(steepest <= 0.141 && lowest >= -0.091, "\(lowest) to \(steepest)")
                        XCTAssertEqual(height, trail.height(at: trail.length), accuracy: 3 + trail.length / 2_000, "Height is the slope added up")
                        XCTAssertEqual(trail.sections.first?.start, 0)
                        XCTAssertEqual(trail.sections.last?.end ?? 0, trail.length, accuracy: 0.01)
                        XCTAssertEqual(trail.sections.last?.kind, .coolDown)
                        for (a, b) in zip(trail.sections, trail.sections.dropFirst()) { XCTAssertEqual(a.end, b.start, accuracy: 1.01) }
                        for (a, b) in zip(trail.scenery, trail.scenery.dropFirst()) { XCTAssertEqual(a.end, b.start) }
                        XCTAssertGreaterThanOrEqual(trail.scenery.last?.end ?? 0, trail.length)
                        if ground == .road { XCTAssertTrue(trail.features.isEmpty) }
                        for feature in trail.features { XCTAssertLessThan(trail.grade(at: feature.start + feature.length / 2), 0.03, "Not on a climb") }
                        if goal == .intervals { XCTAssertTrue(trail.sections.contains(where: \.isWork), "\(miles) miles has a climb") }
                    }
                }
            }
        }
    }

    func testAnyDistanceWorks() {
        // A thousand miles: only what's near is built.
        var trail = TrailCourse(plan: plan(.zoneTwo, miles: 1_000))
        XCTAssertEqual(trail.length, 1_000 * mile, accuracy: 1)
        XCTAssertLessThan(trail.built, 10_000)
        trail.build(to: 100_000)
        XCTAssertLessThan(abs(trail.height(at: 100_000)), 200, "It keeps coming back to where it started")
        for metres in [0, -5, .nan, .infinity] as [Double] {
            var odd = plan(.intervals)
            odd.metres = metres
            XCTAssertEqual(TrailCourse(plan: odd).length, RidePlan.metresRange.lowerBound)
        }
        // A slip of the finger, or one saved earlier, still has a time that can be shown.
        var endless = plan(.zoneTwo)
        endless.metres = 1e30
        XCTAssertEqual(TrailCourse(plan: endless).length, RidePlan.metresRange.upperBound)
        XCTAssertFalse(Duration.seconds(endless.estimatedSeconds).formatted(.units(allowed: [.hours, .minutes], width: .wide)).isEmpty)
    }

    func testEveryClimbTakesAsLongAsTheWorkAtTheTarget() {
        for intervals in RideIntervals.allCases {
            var ride = BikeRide(plan: plan(.intervals, .road, miles: 15, intervals: intervals))
            finish(&ride) { ride in RideInput(watts: ride.targetWatts ?? 100, cadence: 80) }
            XCTAssertTrue(ride.isOver)
            XCTAssertGreaterThanOrEqual(ride.climbs.count, 3)
            XCTAssertEqual(ride.climbsHeld, ride.climbs.count)
            for climb in ride.climbs {
                // You carry some speed into it, so it can be a little shorter.
                XCTAssertEqual(climb.seconds, intervals.workSeconds, accuracy: intervals.workSeconds * 0.3, "\(intervals) \(climb.number)")
            }
        }
    }

    func testEasingOffMissesTheClimb() {
        var ride = BikeRide(plan: plan(.intervals, miles: 6))
        var events: [RideEvent] = []
        while !ride.isOver, ride.elapsed < 20_000 {
            ride.advance(0.25, input: RideInput(watts: (ride.targetWatts ?? 100) * 0.8, cadence: 70))
            events += ride.takeEvents()
        }
        XCTAssertEqual(ride.climbsHeld, 0)
        XCTAssertGreaterThan(ride.climbs.count, 0)
        XCTAssertEqual(events.filter { $0 == .climbMissed }.count, ride.climbs.count)
        XCTAssertEqual(events.filter { $0 == .climbStarted }.count, ride.climbs.count)
        XCTAssertEqual(events.filter { $0 == .climbAhead }.count, ride.climbs.count, "Every climb is announced once")
        XCTAssertEqual(events.last, .finished)
    }

    // MARK: Heart rate

    /// A heart that follows the work with a lag of half a minute.
    private struct Heart {
        var bpm = 80.0
        mutating func beat(watts: Double, dt: Double) { bpm += (70 + watts * 0.4 - bpm) * (1 - exp(-dt / 30)) }
    }

    /// The watts of someone who keeps turning the same easy gear, so a steeper felt slope is more work.
    private func watts(_ ride: BikeRide, speed: Double) -> Double {
        max(RidePhysics.drag(speed: speed, grade: ride.feltGrade, kilograms: ride.plan.kilograms, rolling: ride.plan.ground.rolling) * speed, 0)
    }

    func testHillsEaseOffToKeepYouInZoneTwo() throws {
        let zone = HeartRateRange(low: 108, high: 126)
        var ride = BikeRide(plan: plan(.zoneTwo, miles: 12), zone: zone), heart = Heart()
        var highest = 0.0
        while !ride.isOver {
            let watts = watts(ride, speed: 4.6)
            heart.beat(watts: watts, dt: 0.25)
            if ride.section.kind == .steady, ride.elapsed > 600 { highest = max(highest, heart.bpm) }
            ride.advance(0.25, input: RideInput(watts: watts, cadence: 75, heartRate: heart.bpm))
        }
        XCTAssertLessThan(highest, Double(zone.high) + 6, "Never far over the zone")

        // The same legs without a heart rate go well past it.
        var blind = BikeRide(plan: ride.plan, zone: zone), other = Heart(), peak = 0.0
        while !blind.isOver {
            let watts = watts(blind, speed: 4.6)
            other.beat(watts: watts, dt: 0.25)
            peak = max(peak, other.bpm)
            blind.advance(0.25, input: RideInput(watts: watts, cadence: 75))
        }
        XCTAssertGreaterThan(peak, highest)
        XCTAssertNil(blind.zoneShare)
    }

    func testMostOfASteadyRideIsInTheZone() throws {
        // Someone who shifts up a little when it's too easy and down when it's too hard, on ten different trails.
        for seed in 1...10 as ClosedRange<UInt64> {
            let zone = HeartRateRange(low: 108, high: 126)
            var ride = BikeRide(plan: plan(.zoneTwo, miles: 12, seed: seed), zone: zone), heart = Heart(), pace = 5.0
            while !ride.isOver, ride.elapsed < 20_000 {
                let watts = watts(ride, speed: pace)
                heart.beat(watts: watts, dt: 0.25)
                switch zone.status(heart.bpm) {
                case .below: pace = min(pace + 0.01, 8)
                case .above: pace = max(pace - 0.02, 3)
                case .inZone: break
                }
                ride.advance(0.25, input: RideInput(watts: watts, cadence: 75, heartRate: heart.bpm))
            }
            XCTAssertGreaterThan(try XCTUnwrap(ride.zoneShare), 0.6, "Seed \(seed)")
        }
    }

    func testNobodyGetsStuck() {
        for intervals in RideIntervals.allCases {
            for watts in [25.0, 60] {
                var ride = BikeRide(plan: plan(.intervals, miles: 3, intervals: intervals))
                finish(&ride) { _ in RideInput(watts: watts) }
                XCTAssertTrue(ride.isOver, "\(intervals) at \(watts) W")
            }
        }
    }

    func testHillKeeperMovesTheRightWay() {
        let zone = HeartRateRange(low: 108, high: 126)
        var high = HillKeeper(), low = HillKeeper(), good = HillKeeper(), none = HillKeeper()
        for _ in 0..<1_200 {
            high.step(0.1, heartRate: 135, range: zone, isClimbing: true)
            low.step(0.1, heartRate: 95, range: zone, isClimbing: true)
            good.step(0.1, heartRate: 118, range: zone, isClimbing: true)
            none.step(0.1, heartRate: nil, range: zone, isClimbing: true)
        }
        XCTAssertEqual(high.strength, 0, accuracy: 0.01)
        XCTAssertEqual(low.strength, 0.96, accuracy: 0.02)
        low.step(60, heartRate: 95, range: zone, isClimbing: false)
        XCTAssertEqual(low.strength, 0.96, accuracy: 0.02, "The flat says nothing about the next hill")
        XCTAssertEqual(good.strength, 0.6, accuracy: 0.01)
        XCTAssertEqual(none.strength, 0.6, accuracy: 0.001)
    }

    func testZoneNudgesOnlyOnTheSteadyPart() {
        var ride = BikeRide(plan: plan(.zoneTwo, miles: 5), zone: HeartRateRange(low: 108, high: 126))
        while ride.section.kind == .warmUp { ride.advance(0.25, input: RideInput(watts: 120, heartRate: 90)) }
        XCTAssertFalse(ride.takeEvents().contains { if case .zone = $0 { true } else { false } })
        for _ in 0..<160 { ride.advance(0.25, input: RideInput(watts: 120, heartRate: 140)) }
        XCTAssertTrue(ride.takeEvents().contains(.zone(.easeOff)))
        XCTAssertEqual(ride.zoneStatus, .above)
    }

    // MARK: Moving

    func testSpeedsAreThoseOfARealBike() {
        XCTAssertEqual(RidePhysics.steadySpeed(watts: 200, grade: 0, kilograms: 84, rolling: 0.004) * 3.6, 31.7, accuracy: 1.5)
        XCTAssertEqual(RidePhysics.steadySpeed(watts: 200, grade: 0.08, kilograms: 84, rolling: 0.004) * 3.6, 10.2, accuracy: 0.7)
        var ride = BikeRide(plan: plan(.zoneTwo))
        for _ in 0..<400 { ride.advance(0.25, input: RideInput(watts: 0)) }
        XCTAssertGreaterThanOrEqual(ride.distance, 0, "Never rolls backwards")
    }

    func testJumpsHappenOnTrailsOnly() {
        var trail = BikeRide(plan: plan(.intervals, miles: 12)), road = BikeRide(plan: plan(.intervals, .road, miles: 12))
        var highest = 0.0
        finish(&trail) { ride in
            highest = max(highest, ride.lift)
            return RideInput(watts: ride.targetWatts ?? 100)
        }
        finish(&road) { RideInput(watts: $0.targetWatts ?? 100) }
        XCTAssertGreaterThan(trail.jumps, 2)
        XCTAssertTrue((0.3...1.3).contains(highest))
        XCTAssertEqual(road.jumps, 0)
    }

    func testFiftyMilesRunsToTheFinishQuickly() {
        var ride = BikeRide(plan: plan(.zoneTwo, miles: 50))
        let start = Date()
        while !ride.isOver, ride.elapsed < 40_000 { ride.advance(0.5, input: RideInput(watts: 160, cadence: 80)) }
        XCTAssertTrue(ride.isOver)
        XCTAssertEqual(ride.distance, 50 * mile, accuracy: 0.01)
        XCTAssertGreaterThan(ride.ascent, 300)
        XCTAssertLessThan(Date().timeIntervalSince(start), 60)
    }

    // MARK: Workout

    func testARideBecomesAWorkout() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        var ride = BikeRide(plan: plan(.zoneTwo, miles: 1))
        XCTAssertNil(WorkoutEngine.ride(title: "Ride").endingRide(ride, peakWatts: 0, power: [], at: start))
        finish(&ride) { _ in RideInput(watts: 200) }
        var engine = WorkoutEngine.ride(title: "Ride")
        engine.start(at: start)
        let ended = try XCTUnwrap(engine.endingRide(ride, peakWatts: 260, power: [], at: start + ride.elapsed))
        XCTAssertTrue(ended.isPlayedGame)
        XCTAssertEqual(ended.indoorBikeSummary?.distanceMeters, 1609)
        XCTAssertEqual(ended.indoorBikeSummary?.peakPowerWatts, 260)
        XCTAssertEqual(Double(ended.indoorBikeSummary?.energyKilocalories ?? 0), ride.elapsed * 0.2, accuracy: 1)
        XCTAssertNotNil(ExerciseLibrary.bundled.exercise(id: WorkoutEngine.rideExerciseID))
    }

    func testTheNextRideStartsFromTheLast() throws {
        // A book from before the bike rides still opens.
        var book = try JSONDecoder().decode(GameBook.self, from: JSONEncoder().encode(GameBook()))
        XCTAssertEqual(book.ride, RidePlan())
        book.ride = plan(.intervals, miles: 50, intervals: .longClimbs)
        let loaded = try JSONDecoder().decode(GameBook.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(loaded, book)
        let next = loaded.ride.onTrail(99, riderKilograms: 82)
        XCTAssertEqual(next.seed, 99)
        XCTAssertEqual(next.riderKilograms, 82)
        XCTAssertEqual(next.metres, 50 * mile)
        XCTAssertEqual(loaded.ride.onTrail(1, riderKilograms: nil).riderKilograms, TrainerRoad.defaultRiderKilograms)
    }

    func testTheExpectedTimeIsAboutRight() {
        for goal in RideGoal.allCases {
            for ground in RideGround.allCases {
                var ride = BikeRide(plan: RidePlan(goal: goal, ground: ground, metres: 8 * mile, steadyWatts: 170, seed: 21))
                while !ride.isOver, ride.elapsed < 20_000 { ride.advance(0.25, input: RideInput(watts: ride.targetWatts ?? 0.68 * 170)) }
                XCTAssertEqual(ride.plan.estimatedSeconds / ride.elapsed, 1, accuracy: 0.2, "\(goal) \(ground)")
            }
        }
    }

    func testARideShowsInItsWorkoutAsTheBikesOwnNumbers() throws {
        var engine = WorkoutEngine.ride(title: "Ride")
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        engine.start(at: start)
        var ride = BikeRide(plan: plan(.zoneTwo, miles: 1))
        while !ride.isOver { ride.advance(0.25, input: RideInput(watts: 200)) }
        let ended = try XCTUnwrap(engine.endingRide(ride, peakWatts: 240, power: [], at: start.addingTimeInterval(ride.elapsed)))
        let workout = CompletedWorkout(kind: .cardio, title: "Ride", summary: try XCTUnwrap(ended.summary), log: ended.log, indoorBikeSummary: ended.indoorBikeSummary)
        let stats = CardioExerciseHistory.summarize(workout: workout, healthSamples: [], maxHeartRate: nil)["stationary-bike"]
        XCTAssertEqual(stats?.distanceMeters, 1609)
        XCTAssertEqual(stats?.peakWatts, 240)
    }

    // MARK: Free rides, steering, the pacer and the buttons

    func testAFreeRideAsksForNothingAndHasBiggerHills() {
        var free = BikeRide(plan: plan(.freeRide, miles: 12)), steady = BikeRide(plan: plan(.zoneTwo, miles: 12))
        var steepest = 0.0
        finish(&free) { ride in
            XCTAssertNil(ride.targetWatts)
            XCTAssertFalse(ride.section.isWork)
            steepest = max(steepest, abs(ride.grade))
            return RideInput(watts: 170)
        }
        finish(&steady) { _ in RideInput(watts: 170) }
        XCTAssertTrue(free.isOver)
        XCTAssertNil(free.zone)
        XCTAssertTrue(free.climbs.isEmpty)
        XCTAssertGreaterThan(steepest, 0.06)
        XCTAssertGreaterThan(free.ascent, steady.ascent)
    }

    func testAnOlderSavedPlanStillOpens() throws {
        let old = #"{"goal":"zoneTwo","intervals":"climbs","ground":"road","metres":8000,"steadyWatts":160,"riderKilograms":75,"seed":5}"#
        let plan = try JSONDecoder().decode(RidePlan.self, from: Data(old.utf8))
        XCTAssertNil(plan.pacerWatts)
        XCTAssertTrue(plan.isAhead)
        XCTAssertTrue(plan.hasObstacles)
        var side = plan
        side.look = .side
        XCTAssertFalse(side.hasObstacles, "From the side there's nothing to steer around")
        XCTAssertEqual(try JSONDecoder().decode(RidePlan.self, from: JSONEncoder().encode(side)), side)
    }

    func testRocksAndForksComeFromTheSeedAndKeepOutOfTheWay() {
        var trail = TrailCourse(plan: plan(.intervals, miles: 12, obstacles: true)), again = TrailCourse(plan: plan(.intervals, miles: 12, obstacles: true))
        trail.build(to: 20_000)
        for x in stride(from: 0.0, through: 20_000, by: 170) { again.build(to: x) }
        let rocks = trail.rocks(from: 0, to: 15_000), forks = trail.forks(from: 0, to: 15_000)
        XCTAssertEqual(rocks, again.rocks(from: 0, to: 15_000))
        XCTAssertEqual(forks, again.forks(from: 0, to: 15_000))
        XCTAssertGreaterThan(rocks.count, 30)
        XCTAssertGreaterThan(forks.count, 2)
        for rock in rocks {
            XCTAssertTrue((-0.8...0.8).contains(rock.side))
            XCTAssertNotEqual(trail.section(at: rock.place)?.isWork, true, "No rocks on a climb you're working on")
            XCTAssertNil(trail.feature(at: rock.place))
            XCTAssertNil(trail.fork(at: rock.place))
        }
        for fork in forks {
            XCTAssertNotEqual(trail.section(at: fork.start)?.isWork, true)
            XCTAssertNotEqual(trail.section(at: fork.end)?.isWork, true)
            XCTAssertEqual(fork.lift(at: fork.start), 0, accuracy: 0.001)
            XCTAssertEqual(fork.lift(at: fork.end), 0, accuracy: 0.001)
            XCTAssertEqual(fork.lift(at: fork.start + fork.length / 2), fork.height, accuracy: 0.001)
            XCTAssertEqual(fork.spread(at: fork.start), 0, accuracy: 0.001)
            XCTAssertEqual(fork.spread(at: fork.start + fork.length / 2), 1, accuracy: 0.001)
            // The slope is the lift's own.
            let x = fork.start + fork.length * 0.3
            XCTAssertEqual(fork.grade(at: x), (fork.lift(at: x + 0.5) - fork.lift(at: x - 0.5)), accuracy: 0.001)
        }
        var road = TrailCourse(plan: plan(.intervals, .road, miles: 12, obstacles: true))
        road.build(to: 20_000)
        XCTAssertTrue(road.rocks(from: 0, to: 15_000).isEmpty, "Rocks are for mountain bike trails")
        XCTAssertFalse(road.forks(from: 0, to: 15_000).isEmpty)
        var none = TrailCourse(plan: plan(.intervals, miles: 12))
        none.build(to: 20_000)
        XCTAssertTrue(none.rocks(from: 0, to: 15_000).isEmpty && none.forks(from: 0, to: 15_000).isEmpty)
        XCTAssertEqual(stride(from: 0.0, to: 12_000, by: 37).map { none.grade(at: $0) }, stride(from: 0.0, to: 12_000, by: 37).map { trail.grade(at: $0) }, "The hills are the same either way")
    }

    func testBendsAreGentleAndAddUp() {
        let trail = TrailCourse(plan: plan(.zoneTwo))
        XCTAssertEqual(trail.bend(at: 10), 0, accuracy: 0.0001, "The start is straight")
        var turned = 0.0, sharpest = 0.0
        for step in 0..<50_000 {
            let bend = trail.bend(at: Double(step) * 0.1 + 0.05)
            turned += bend * 0.1
            sharpest = max(sharpest, abs(bend))
        }
        XCTAssertEqual(trail.turned(at: 5_000), turned, accuracy: 0.01)
        XCTAssertTrue((0.004...0.0092).contains(sharpest), "\(sharpest)")
    }

    func testSteeringGetsYouAroundTheRocks() {
        var straight = BikeRide(plan: plan(.zoneTwo, miles: 6, obstacles: true)), steered = straight
        var hits = 0
        finish(&straight) { _ in RideInput(watts: 170) }
        finish(&steered) { ride in
            hits += ride.rocksHit
            // Away from the next rock, and otherwise back to the middle.
            guard let rock = ride.trail.rocks(from: ride.distance, to: ride.distance + 25).first else {
                return RideInput(watts: 170, steer: abs(ride.lateral) < 0.05 ? 0 : ride.lateral > 0 ? -1 : 1)
            }
            let away = abs(ride.lateral - rock.side)
            return RideInput(watts: 170, steer: away > 0.45 ? 0 : (rock.side > 0 ? -1 : 1))
        }
        XCTAssertGreaterThan(straight.rocksPassed, 20)
        XCTAssertGreaterThan(straight.rocksHit, 3)
        XCTAssertEqual(straight.lateral, 0)
        XCTAssertEqual(steered.rocksPassed, straight.rocksPassed)
        XCTAssertEqual(steered.rocksHit, 0)
        XCTAssertLessThan(steered.elapsed, straight.elapsed, "Every rock costs speed")
        var hit = BikeRide(plan: plan(.zoneTwo, miles: 6, obstacles: true)), events: [RideEvent] = []
        while hit.rocksHit == 0, !hit.isOver {
            hit.advance(0.25, input: RideInput(watts: 170))
            events += hit.takeEvents()
        }
        XCTAssertTrue(events.contains(.hitRock))
    }

    func testAForkTakesYouOverTheHillOrAroundIt() throws {
        var trail = TrailCourse(plan: plan(.freeRide, .road, miles: 6, obstacles: true))
        trail.build(to: 9_000)
        let fork = try XCTUnwrap(trail.forks(from: 0, to: 8_000).first)
        func ride(_ steer: Double) -> (ride: BikeRide, events: [RideEvent], steepest: Double) {
            var ride = BikeRide(plan: plan(.freeRide, .road, miles: 6, obstacles: true)), events: [RideEvent] = [], steepest = -1.0, extra = 0.0
            while ride.distance < fork.end + 20 {
                ride.advance(0.25, input: RideInput(watts: 170, steer: ride.distance > fork.start - 60 && ride.fork == nil ? steer : 0))
                events += ride.takeEvents()
                if ride.fork == fork {
                    steepest = max(steepest, ride.grade - ride.trail.grade(at: ride.distance))
                    extra = max(extra, ride.lineLift)
                }
            }
            XCTAssertNil(ride.line, "Back on one trail")
            XCTAssertEqual(extra, steer == (fork.high == .left ? -1 : 1) ? fork.height : 0, accuracy: 0.1)
            return (ride, events, steepest)
        }
        let towardHill: Double = fork.high == .left ? -1 : 1
        let high = ride(towardHill), low = ride(-towardHill), middle = ride(0)
        XCTAssertTrue(high.events.contains(.forkAhead))
        XCTAssertTrue(high.events.contains(.forked(isHigh: true)))
        XCTAssertTrue(low.events.contains(.forked(isHigh: false)))
        XCTAssertTrue(middle.events.contains(.forked(isHigh: false)), "Not steering stays low")
        XCTAssertGreaterThan(high.steepest, 0.02)
        XCTAssertEqual(low.steepest, 0, accuracy: 0.0001)
        XCTAssertGreaterThan(high.ride.elapsed, low.ride.elapsed)
    }

    func testThePacerHoldsItsWattsOnTheSameTrail() {
        func ride(_ goal: RideGoal, watts: Double, pacer: Int) -> (ride: BikeRide, events: [RideEvent]) {
            var plan = plan(goal, .road, miles: 5)
            plan.pacerWatts = pacer
            var ride = BikeRide(plan: plan), events: [RideEvent] = []
            while !ride.isOver {
                ride.advance(0.25, input: RideInput(watts: ride.targetWatts.map { $0 * watts / 180 } ?? watts))
                events += ride.takeEvents()
            }
            return (ride, events)
        }
        XCTAssertNil(BikeRide(plan: plan(.freeRide)).pacer)
        let even = ride(.freeRide, watts: 150, pacer: 150)
        XCTAssertEqual(even.ride.pacerGap ?? 99, 0, accuracy: 1, "The same watts ride the same ride")
        XCTAssertFalse(even.events.contains(.passedPacer) || even.events.contains(.pacerPassed))
        let strong = ride(.freeRide, watts: 190, pacer: 150)
        XCTAssertLessThan(strong.ride.pacerGap ?? 0, -200)
        XCTAssertLessThan(strong.ride.pacerSeconds ?? 0, -20)
        let weak = ride(.freeRide, watts: 120, pacer: 150)
        XCTAssertEqual(weak.ride.pacer?.distance ?? 0, weak.ride.trail.length, accuracy: 0.01, "It waits at the finish")
        // On an interval ride it does the plan: someone who holds every target stays with it.
        let planned = ride(.intervals, watts: 180, pacer: 180)
        XCTAssertEqual(planned.ride.pacerGap ?? 99, 0, accuracy: 1)

        // Start easy, go hard, then ease off: you catch it, and it comes back by.
        var chase = self.plan(.freeRide, .road, miles: 5)
        chase.pacerWatts = 150
        var chased = BikeRide(plan: chase), events: [RideEvent] = []
        while !chased.isOver {
            chased.advance(0.25, input: RideInput(watts: chased.elapsed < 240 ? 110 : chased.elapsed < 700 ? 230 : 90))
            events += chased.takeEvents()
        }
        XCTAssertEqual(events.filter { $0 == .passedPacer || $0 == .pacerPassed }, [.passedPacer, .pacerPassed])
    }

    func testASprintIsShortAndFillsUpAgain() {
        var ride = BikeRide(plan: plan(.freeRide, .road)), plain = ride
        for _ in 0..<240 { ride.advance(0.25, input: RideInput(watts: 180)); plain.advance(0.25, input: RideInput(watts: 180)) }
        XCTAssertTrue(ride.boost.isReady)
        XCTAssertTrue(ride.sprint())
        XCTAssertFalse(ride.sprint(), "One at a time")
        XCTAssertEqual(ride.takeEvents().last, .sprint)
        for _ in 0..<28 { ride.advance(0.25, input: RideInput(watts: 180)); plain.advance(0.25, input: RideInput(watts: 180)) }
        XCTAssertTrue(ride.boost.isOn)
        XCTAssertGreaterThan(ride.speed, plain.speed + 0.2)
        XCTAssertEqual(ride.work, plain.work, accuracy: 0.001, "It doesn't count as your own work")
        for _ in 0..<8 { ride.advance(0.25, input: RideInput(watts: 180)) }
        XCTAssertFalse(ride.boost.isOn)
        XCTAssertTrue(ride.takeEvents().contains(.sprintOver))
        XCTAssertFalse(ride.sprint(), "Not ready yet")
        for _ in 0..<200 { ride.advance(0.25, input: RideInput(watts: 0)) }
        XCTAssertFalse(ride.boost.isReady, "It only fills while you pedal")
        for _ in 0..<320 { ride.advance(0.25, input: RideInput(watts: 180)) }
        XCTAssertTrue(ride.sprint())
    }

    func testLapsSplitTheRide() {
        var ride = BikeRide(plan: plan(.freeRide, .road))
        for _ in 0..<240 { ride.advance(0.25, input: RideInput(watts: 150)) }
        ride.lap()
        ride.lap()
        for _ in 0..<120 { ride.advance(0.25, input: RideInput(watts: 240)) }
        ride.lap()
        XCTAssertEqual(ride.laps.map(\.number), [1, 2])
        XCTAssertEqual(ride.laps[0].seconds, 60, accuracy: 0.01)
        XCTAssertEqual(ride.laps[0].watts, 150, accuracy: 0.01)
        XCTAssertEqual(ride.laps[1].seconds, 30, accuracy: 0.01)
        XCTAssertEqual(ride.laps[1].watts, 240, accuracy: 0.01)
        XCTAssertEqual(ride.laps[0].metres + ride.laps[1].metres, ride.distance, accuracy: 0.01)
        XCTAssertEqual(ride.takeEvents().compactMap { if case .lap(let lap) = $0 { lap.number } else { nil } }, [1, 2])
    }
}
