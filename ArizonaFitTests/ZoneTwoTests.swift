import XCTest
@testable import ArizonaFit

final class ZoneTwoTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 3_000_000)
    private let range = HeartRateRange(low: 108, high: 126)

    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    func testPlanIsWarmUpSteadyCoolDownAtEachLength() {
        for minutes in ZoneTwo.lengths {
            let plan = ZoneTwo.make(exerciseID: ExerciseLibrary.ID.briskWalk, minutes: minutes)
            XCTAssertEqual(plan.targetZone, 2)
            XCTAssertEqual(plan.blocks.map(\.section), [.warmUp, .main, .coolDown])
            XCTAssertEqual(plan.blocks.compactMap(\.label), ["Warm-up", "Zone 2", "Cool-down"])
            XCTAssertTrue(plan.blocks.allSatisfy { $0.exerciseID == ExerciseLibrary.ID.briskWalk && $0.sets.count == 1 })
            XCTAssertEqual(WorkoutEstimate.seconds(for: plan) / 60, Double(minutes), accuracy: 1, "\(minutes) min")
        }
        // An odd length snaps to the nearest offered one.
        XCTAssertEqual(ZoneTwo.make(exerciseID: "elliptical", minutes: 50).blocks[1].sets[0].target, .duration(seconds: 35 * 60))
    }

    func testActivitiesFollowEquipment() {
        let library = ExerciseLibrary.bundled
        for equipment: Set<Equipment> in [[], [.dumbbells], [.treadmill, .elliptical]] {
            let options = ZoneTwo.activities(equipment: equipment)
            XCTAssertTrue(options.contains(ExerciseLibrary.ID.briskWalk), "\(equipment)")
            for id in options {
                XCTAssertTrue(library.exercise(id: id)?.isAvailable(with: equipment) == true, id)
            }
        }
        XCTAssertFalse(ZoneTwo.activities(equipment: []).contains("elliptical"))
        XCTAssertTrue(ZoneTwo.activities(equipment: [.elliptical]).contains("elliptical"))
        XCTAssertTrue(ZoneTwo.activities(equipment: [.treadmill]).contains(OutdoorCardio.treadmillWalk))
        XCTAssertTrue(ZoneTwo.activities(equipment: [.treadmill]).contains(OutdoorCardio.treadmillRun))
    }

    func testHomeCardioMachinesAreAvailableIndividually() {
        let machines: [Equipment: String] = [
            .spinBike: "stationary-bike", .airBike: "air-bike",
            .rower: "rowing-machine", .skiTrainer: "ski-trainer",
        ]
        let ids = Set(machines.values)
        XCTAssertTrue(ids.isDisjoint(with: ZoneTwo.activities(equipment: [])))
        XCTAssertTrue(ids.isDisjoint(with: ZoneTwo.activities(equipment: [.gym])))
        for (equipment, exerciseID) in machines {
            XCTAssertEqual(ids.intersection(ZoneTwo.activities(equipment: [equipment])), [exerciseID])
        }
    }

    func testTreadmillAtHomeEnablesWalkingAndRunningWithoutGymAccess() {
        let treadmill = [OutdoorCardio.treadmillWalk, OutdoorCardio.treadmillRun]
        let home = ZoneTwo.activities(equipment: [.treadmill])
        XCTAssertTrue(Set(treadmill).isSubset(of: home))
        XCTAssertTrue(Set(treadmill).isDisjoint(with: ZoneTwo.activities(equipment: [])))
        XCTAssertFalse(home.contains("rowing-machine"))
    }

    func testRangeFromMaxHeartRate() {
        XCTAssertEqual(HeartRateRange(zone: 2, maxHeartRate: 180), HeartRateRange(low: 108, high: 126))
        XCTAssertEqual(HeartRateRange(zone: 2, maxHeartRate: 175), HeartRateRange(low: 105, high: 123))
        XCTAssertNil(HeartRateRange(zone: 2, maxHeartRate: nil))
        XCTAssertNil(HeartRateRange(zone: 6, maxHeartRate: 180))
        XCTAssertEqual(range.status(100), .below)
        XCTAssertEqual(range.status(126), .inZone)
        XCTAssertEqual(range.status(127), .above)
        XCTAssertEqual(range.status(127, margin: 2), .inZone)
        XCTAssertEqual(range.status(105, margin: 2), .below)
    }

    func testNudgesWaitThenRepeatThenSayBackInZone() {
        var coach = ZoneCoach()
        XCTAssertNil(coach.update(bpm: 118, range: range, now: t0, active: true))
        // Too high: nothing for the first 20 seconds.
        XCTAssertNil(coach.update(bpm: 135, range: range, now: at(1), active: true))
        XCTAssertNil(coach.update(bpm: 135, range: range, now: at(20), active: true))
        XCTAssertEqual(coach.update(bpm: 135, range: range, now: at(21), active: true), .easeOff)
        // Still high: again after 90 seconds, not before.
        XCTAssertNil(coach.update(bpm: 134, range: range, now: at(60), active: true))
        XCTAssertEqual(coach.update(bpm: 134, range: range, now: at(111), active: true), .easeOff)
        // A gap in readings changes nothing.
        XCTAssertNil(coach.update(bpm: nil, range: range, now: at(112), active: true))
        // Back in: said once.
        XCTAssertEqual(coach.update(bpm: 124, range: range, now: at(113), active: true), .backInZone)
        XCTAssertNil(coach.update(bpm: 124, range: range, now: at(114), active: true))
        // Too low later: its own wait, then "pick it up".
        XCTAssertNil(coach.update(bpm: 98, range: range, now: at(200), active: true))
        XCTAssertEqual(coach.update(bpm: 98, range: range, now: at(220), active: true), .pickUp)
        // Straight from low to high starts the wait over.
        XCTAssertNil(coach.update(bpm: 140, range: range, now: at(221), active: true))
        XCTAssertEqual(coach.update(bpm: 140, range: range, now: at(241), active: true), .easeOff)
    }

    func testNoNudgesOutsideTheSteadyPart() {
        var coach = ZoneCoach()
        XCTAssertNil(coach.update(bpm: 150, range: range, now: t0, active: true))
        // Paused (or cooling down): silent, and no "back in zone" afterwards.
        XCTAssertNil(coach.update(bpm: 150, range: range, now: at(30), active: false))
        XCTAssertNil(coach.update(bpm: 120, range: range, now: at(31), active: true))
        // A brief edge wobble is not a drift.
        XCTAssertNil(coach.update(bpm: 128, range: range, now: at(40), active: true))
        XCTAssertNil(coach.update(bpm: 128, range: range, now: at(80), active: true))
    }

    func testSteadyOnlyDuringTheMainPart() {
        var engine = WorkoutEngine(plan: ZoneTwo.make(exerciseID: ExerciseLibrary.ID.briskWalk, minutes: 30))
        XCTAssertFalse(ZoneTwo.isSteady(engine))
        engine.start(at: t0)
        XCTAssertFalse(ZoneTwo.isSteady(engine))   // warming up
        var clock = t0
        while clock < at(Double(ZoneTwo.warmUpSeconds) + 5) {
            clock = clock.addingTimeInterval(1)
            engine.tick(now: clock)
        }
        XCTAssertTrue(ZoneTwo.isSteady(engine))
        engine.pause(at: clock)
        XCTAssertFalse(ZoneTwo.isSteady(engine))
        engine.resume(at: clock)
        XCTAssertTrue(ZoneTwo.isSteady(engine))
        // An ordinary workout has no steady part.
        let plain = WorkoutPlan(title: "Walk", blocks: [PlannedBlock(ExerciseLibrary.ID.briskWalk, sets: [PlannedSet(.duration(seconds: 600))])])
        var other = WorkoutEngine(plan: plain)
        other.start(at: t0)
        XCTAssertFalse(ZoneTwo.isSteady(other))
    }

    func testCardioTargetsFollowTheActiveExerciseAndSurviveSync() throws {
        var walk = CustomItem(exerciseID: ExerciseLibrary.ID.briskWalk, sets: 1,
                              goal: .seconds(60), restSeconds: 30)
        walk.targetHeartRateZone = 2
        var bike = CustomItem(exerciseID: "stationary-bike", sets: 1, goal: .seconds(60), restSeconds: 0)
        bike.targetHeartRateZone = 4
        let pushUp = CustomItem(exerciseID: "push-up", sets: 1, goal: .reps(10), restSeconds: 0)
        let workout = CustomWorkout(name: "Cardio and strength", items: [walk, bike, pushUp])
        let option = WatchWorkoutOption(title: workout.name, detail: "", plan: workout.plan)
        var context = WatchContext(next: option, quick: [], units: .imperial)
        context.maxHeartRate = 180
        let synced = try XCTUnwrap(WatchContext(message: context.message()))
        XCTAssertEqual(synced.maxHeartRate, 180)
        var engine = WorkoutEngine(plan: try XCTUnwrap(synced.next?.plan))
        engine.start(at: t0)
        XCTAssertEqual(engine.activeHeartRateZone, 2)
        engine.selectHeartRateZone(nil, forBlock: 0)
        XCTAssertNil(engine.activeHeartRateZone)
        engine.selectHeartRateZone(3, forBlock: 0)
        XCTAssertEqual(engine.activeHeartRateZone, 3)
        engine.completeSet(SetResult(durationSeconds: 40), at: at(40))
        XCTAssertNil(engine.activeHeartRateZone)
        engine.skipRest(at: at(50))
        XCTAssertEqual(engine.activeHeartRateZone, 4)
        engine.selectHeartRateZone(5, forBlock: 0)
        XCTAssertEqual(engine.activeHeartRateZone, 4)
        engine.completeSet(SetResult(durationSeconds: 60), at: at(110))
        engine.selectHeartRateZone(5, forBlock: 2)
        XCTAssertNil(engine.activeHeartRateZone)
    }

    func testMinutesThisWeekCountZoneTwoOnly() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Phoenix")!
        calendar.firstWeekday = 2
        let friday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 20))!
        func workout(daysAgo: Int, zoneTwoSeconds: Double?) -> CompletedWorkout {
            let start = calendar.date(byAdding: .day, value: -daysAgo, to: friday)!
            let summary = WorkoutSummary(startedAt: start, endedAt: start.addingTimeInterval(2700), activeSeconds: 2700,
                                         completedSets: 3, skippedSets: 0, volume: 0, endedEarly: false)
            var done = CompletedWorkout(kind: .zoneTwo, title: "Zone 2", summary: summary, log: [])
            done.heartRateSummary = zoneTwoSeconds.map { HeartRateSummary(zoneSeconds: [1: 300, 2: $0, 3: 120], recoveryBpm: nil) }
            return done
        }
        let workouts = [
            workout(daysAgo: 0, zoneTwoSeconds: 1800),   // Friday
            workout(daysAgo: 2, zoneTwoSeconds: 1230),   // Wednesday
            workout(daysAgo: 3, zoneTwoSeconds: nil),    // no heart rate recorded
            workout(daysAgo: 6, zoneTwoSeconds: 2400),   // last Saturday: the week before
        ]
        XCTAssertEqual(ZoneTwo.minutesThisWeek(workouts, now: friday, calendar: calendar), 51)
    }

    func testZoneNudgesTapTheWatch() {
        XCTAssertEqual(WatchTapRelay.kind(for: .zone(.easeOff)), .down)
        XCTAssertEqual(WatchTapRelay.kind(for: .zone(.pickUp)), .up)
        XCTAssertNil(WatchTapRelay.kind(for: .zone(.backInZone)))
    }
}
