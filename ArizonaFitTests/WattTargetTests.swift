import XCTest
@testable import ArizonaFit

final class WattTargetTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let english = Locale(identifier: "en_US")

    private func item(_ id: String, sets: Int = 2, target: WattTarget?) -> CustomItem {
        var item = CustomItem(exerciseID: id, sets: sets, goal: .seconds(100), restSeconds: 10)
        item.wattTarget = target
        return item
    }

    func testTheEndFollowsTheStartUntilItsSet() {
        var target = WattTarget(150)
        target.setStart(180)
        XCTAssertFalse(target.isRamp)
        XCTAssertEqual(target.watts(at: 1), 180)
        target.setEnd(220)
        target.setStart(100)
        XCTAssertTrue(target.isRamp)
        XCTAssertEqual(target.watts(at: 0), 100)
        XCTAssertEqual(target.watts(at: 0.5), 160)
        XCTAssertEqual(target.watts(at: 7), 220)
        // Down works the same.
        XCTAssertEqual(WattTarget(200, to: 100).watts(at: 0.25), 175)
        XCTAssertEqual(WattTarget(1, to: 9_000), WattTarget(25, to: 1_000))
    }

    func testShiftingKeepsTheShapeOfARamp() {
        var target = WattTarget(990, to: 900)
        target.shift(up: true)
        target.shift(up: true)
        target.shift(up: true)
        XCTAssertEqual(target, WattTarget(1_000, to: 910))
        var low = WattTarget(25, to: 60)
        low.shift(up: false)
        XCTAssertEqual(low, WattTarget(25, to: 60))
    }

    func testATimedSetRampsFromStartToEndAndEverySetStartsOver() throws {
        let workout = CustomWorkout(name: "Echo", items: [item("echo-airbike", target: WattTarget(100, to: 200))])
        let saved = try JSONDecoder().decode(CustomWorkout.self, from: JSONEncoder().encode(workout))
        var engine = WorkoutEngine(plan: saved.plan)
        XCTAssertNil(engine.targetWatts(at: t0))
        engine.start(at: t0)
        XCTAssertEqual(try XCTUnwrap(engine.targetWatts(at: t0)), 100, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(engine.targetWatts(at: t0 + 50)), 150, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(engine.targetWatts(at: t0 + 100)), 200, accuracy: 0.01)
        engine.completeSet(SetResult(durationSeconds: 100), at: t0 + 100)
        XCTAssertNil(engine.targetWatts(at: t0 + 101))
        engine.skipRest(at: t0 + 105)
        XCTAssertEqual(try XCTUnwrap(engine.targetWatts(at: t0 + 105)), 100, accuracy: 0.01)
        engine.setWattTarget(WattTarget(250), forBlock: 0)
        XCTAssertEqual(engine.targetWatts(at: t0 + 130), 250)
        engine.setWattTarget(nil, forBlock: 0)
        XCTAssertNil(engine.targetWatts(at: t0 + 130))
    }

    func testOnlyMachinesWithAPowerReadingTakeATarget() {
        let workout = CustomWorkout(name: "Mixed", items: ["echo-rower", "echo-ski-trainer", "air-bike", "push-up"].map {
            item($0, target: WattTarget(120))
        })
        XCTAssertEqual(workout.plan.blocks.map(\.activeWattTarget), [WattTarget(120), WattTarget(120), WattTarget(120), nil])
        var swapped = workout.plan.blocks[0]
        swapped.exerciseID = "stationary-bike"
        XCTAssertNil(swapped.activeWattTarget)
    }

    func testADefaultTargetFillsInWhereAWorkoutHasNone() {
        var profile = TrainingProfile()
        profile.exerciseTargetDefaults["echo-airbike"] = ExerciseTargetDefaults(wattTarget: WattTarget(160, to: 190))
        let workout = CustomWorkout(name: "Echo", items: [item("echo-airbike", target: nil), item("echo-airbike", target: WattTarget(90))])
        XCTAssertEqual(workout.plan.applyingExerciseDefaults(profile).blocks.map(\.wattTarget), [WattTarget(160, to: 190), WattTarget(90)])
    }

    func testStatusAllowsATenth() {
        XCTAssertEqual(WattTarget.status(watts: 89, target: 100), .below)
        XCTAssertEqual(WattTarget.status(watts: 91, target: 100), .onTarget)
        XCTAssertEqual(WattTarget.status(watts: 111, target: 100), .above)
    }

    // MARK: Rides

    func testASteadyRideRampsOverItsSteadyPart() throws {
        for goal in [RideGoal.freeRide, .zoneTwo] {
            var plan = RidePlan(goal: goal, metres: 20_000, steadyWatts: 180, seed: 9)
            let plain = BikeRide(plan: plan)
            plan.wattTarget = WattTarget(120, to: 200)
            var ride = BikeRide(plan: plan)
            XCTAssertEqual(ride.trail.grade(at: 900), plain.trail.grade(at: 900), "The target doesn't change the trail")
            XCTAssertNil(ride.targetWatts, "Nothing to hold in the warm-up")
            var seen: [Double] = []
            while !ride.isOver, ride.elapsed < 20_000 {
                ride.advance(0.25, input: RideInput(watts: ride.targetWatts ?? 120, cadence: 80))
                if ride.section.kind == .steady, let target = ride.targetWatts { seen.append(target) }
            }
            XCTAssertTrue(ride.isOver)
            XCTAssertEqual(try XCTUnwrap(seen.first), 120, accuracy: 1)
            XCTAssertEqual(try XCTUnwrap(seen.last), 200, accuracy: 1)
            XCTAssertEqual(seen, seen.sorted())
        }
    }

    func testClimbsTakeTheTargetAndRampFromOneToTheNext() {
        var plan = RidePlan(goal: .intervals, intervals: .punches, metres: 20_000, steadyWatts: 180, seed: 9)
        func targets(_ plan: RidePlan) -> [Double] {
            var ride = BikeRide(plan: plan)
            while !ride.isOver, ride.elapsed < 20_000 { ride.advance(0.25, input: RideInput(watts: ride.targetWatts ?? 120, cadence: 80)) }
            XCTAssertTrue(ride.isOver)
            XCTAssertEqual(ride.climbsHeld, ride.climbsDone)
            return ride.climbs.map(\.target)
        }
        plan.wattTarget = WattTarget(210)
        XCTAssertTrue(targets(plan).allSatisfy { abs($0 - 210) < 0.01 })
        plan.wattTarget = WattTarget(280, to: 180)
        let down = targets(plan)
        XCTAssertGreaterThan(down.count, 3)
        XCTAssertEqual(down, down.sorted(by: >))
        XCTAssertEqual(down[0], 280, accuracy: 1)
        XCTAssertLessThan(down[down.count - 1], 205)
    }

    func testEachKindOfRideKeepsItsOwnTarget() throws {
        var plan = RidePlan(goal: .freeRide)
        plan.wattTarget = WattTarget(140)
        plan.goal = .intervals
        XCTAssertNil(plan.wattTarget)
        plan.wattTarget = WattTarget(250, to: 300)
        let saved = try JSONDecoder().decode(RidePlan.self, from: JSONEncoder().encode(plan))
        XCTAssertEqual(saved.wattTarget, WattTarget(250, to: 300))
        plan.goal = .freeRide
        XCTAssertEqual(plan.wattTarget, WattTarget(140))
        plan.wattTarget = nil
        plan.goal = .intervals
        plan.wattTarget = nil
        XCTAssertEqual(plan, { var fresh = RidePlan(); fresh.goal = .intervals; return fresh }())
    }

    // MARK: − and +

    func testStepsGoToTheNextStepAndStayInRange() {
        func step(_ value: Double?, _ up: Bool, by size: Double = 5) -> Double {
            NumberStep.stepped(value, up: up, by: size, in: 0...100, startingAt: 50)
        }
        XCTAssertEqual(step(nil, true), 50)
        XCTAssertEqual(step(nil, false), 50)
        XCTAssertEqual(step(20, true), 25)
        XCTAssertEqual(step(20, false), 15)
        XCTAssertEqual(step(22, true), 25)
        XCTAssertEqual(step(22, false), 20)
        XCTAssertEqual(step(100, true), 100)
        XCTAssertEqual(step(0, false), 0)
        var value = 0.0
        for _ in 0..<30 { value = step(value, true, by: 0.1) }
        XCTAssertEqual(value, 3)
        XCTAssertEqual(NumberStep.text(step(0.2, true, by: 0.1), fractionDigits: 2, locale: english), "0.3")
    }

    func testTypedNumbersFollowTheLanguage() {
        XCTAssertEqual(NumberStep.value(" 12.5 ", locale: english), 12.5)
        XCTAssertEqual(NumberStep.value("12,5", locale: Locale(identifier: "es_ES")), 12.5)
        XCTAssertNil(NumberStep.value("", locale: english))
        XCTAssertEqual(NumberStep.text(1_500, fractionDigits: 0, locale: english), "1500")
    }
}
