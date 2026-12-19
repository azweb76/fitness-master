import XCTest
@testable import ArizonaFit

final class IntervalWorkoutsTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 4_000_000)

    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    func testEMOMRestsForTheRestOfTheMinute() {
        let plan = IntervalWorkouts.emom([IntervalMove(ExerciseLibrary.ID.pushUp, reps: 10)], minutes: 10)
        XCTAssertEqual(plan.interval?.format, .emom)
        XCTAssertEqual(plan.totalSets, 10)
        XCTAssertEqual(WorkoutEstimate.seconds(for: plan), 600)

        var engine = WorkoutEngine(plan: plan)
        engine.start(at: t0)
        XCTAssertEqual(engine.intervalProgress, .minute(1, of: 10))
        XCTAssertEqual(engine.windowRemainingSeconds(at: at(15)), 45)
        engine.completeSet(SetResult(reps: 10), at: at(20))
        guard case .resting(_, let until, _) = engine.phase else { return XCTFail("expected rest") }
        XCTAssertEqual(until, at(60))
        engine.tick(now: at(60))
        XCTAssertEqual(engine.intervalProgress, .minute(2, of: 10))

        // A minute that runs over goes straight into the next one.
        engine.completeSet(SetResult(reps: 10), at: at(125))
        guard case .working(let position, let since) = engine.phase else { return XCTFail("expected the next set") }
        XCTAssertEqual(position.set, 2)
        XCTAssertEqual(since, at(125))
    }

    func testEMOMTakesTurnsAndCapsHolds() {
        let plan = IntervalWorkouts.emom([IntervalMove(ExerciseLibrary.ID.pushUp, reps: 8),
                                          IntervalMove(ExerciseLibrary.ID.plank, seconds: 90)], minutes: 6)
        XCTAssertEqual(plan.blocks.map(\.exerciseID), [ExerciseLibrary.ID.pushUp, ExerciseLibrary.ID.plank,
                                                       ExerciseLibrary.ID.pushUp, ExerciseLibrary.ID.plank,
                                                       ExerciseLibrary.ID.pushUp, ExerciseLibrary.ID.plank])
        XCTAssertEqual(plan.blocks[1].sets[0].target, .duration(seconds: 50))

        // The hold ends by itself after 50 s and the rest runs to the end of its minute.
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: t0)
        engine.completeSet(SetResult(reps: 8), at: at(15))
        engine.tick(now: at(60))
        engine.tick(now: at(110))
        guard case .resting(_, let until, _) = engine.phase else { return XCTFail("expected rest") }
        XCTAssertEqual(until, at(120))
    }

    func testAMRAPEndsAtTheTimeCapAndCountsRounds() {
        let plan = IntervalWorkouts.amrap([IntervalMove(ExerciseLibrary.ID.airSquat, reps: 10),
                                           IntervalMove(ExerciseLibrary.ID.pushUp, reps: 5)], minutes: 4)
        XCTAssertEqual(plan.interval?.capSeconds, 240)
        XCTAssertEqual(WorkoutEstimate.seconds(for: plan), 240)
        XCTAssertTrue(plan.blocks.allSatisfy { $0.supersetGroup == 1 })
        XCTAssertGreaterThanOrEqual(plan.blocks[0].sets.count, 20)

        var engine = WorkoutEngine(plan: plan)
        engine.start(at: t0)
        XCTAssertEqual(engine.intervalProgress, .openRound(1))
        var clock: TimeInterval = 0
        // 25 s per set, no rests: 9 sets by 225 s = 4 rounds + 1.
        while clock + 25 < 240 {
            clock += 25
            engine.completeSet(SetResult(reps: 10), at: at(clock))
        }
        XCTAssertEqual(engine.intervalProgress, .openRound(5))
        XCTAssertEqual(engine.capRemainingSeconds(at: at(230)), 10)
        engine.tick(now: at(240.2))
        XCTAssertTrue(engine.isFinished)
        XCTAssertEqual(engine.summary?.activeSeconds, 240)
        XCTAssertEqual(engine.amrapResult?.rounds, 4)
        XCTAssertEqual(engine.amrapResult?.extra, 1)
    }

    func testAMRAPCapSkipsPausedTime() {
        var engine = WorkoutEngine(plan: IntervalWorkouts.amrap([IntervalMove(ExerciseLibrary.ID.airSquat, reps: 10)], minutes: 4))
        engine.start(at: t0)
        engine.pause(at: at(100))
        engine.resume(at: at(160))
        engine.tick(now: at(250))
        XCTAssertFalse(engine.isFinished)
        engine.tick(now: at(300))
        XCTAssertTrue(engine.isFinished)
        XCTAssertEqual(engine.summary?.activeSeconds, 240)
    }

    func testTabata() {
        let plan = IntervalWorkouts.tabata(["high-knees", "mountain-climbers"])
        XCTAssertEqual(plan.title, "Tabata · 4 min")
        XCTAssertEqual(plan.totalSets, 8)
        XCTAssertEqual(WorkoutEstimate.seconds(for: plan), 230)
        XCTAssertEqual(plan.blocks.last?.sets.last?.recovery, Recovery.none)

        var engine = WorkoutEngine(plan: plan)
        engine.start(at: t0)
        engine.tick(now: at(20))
        guard case .resting(let next, let until, _) = engine.phase else { return XCTFail("expected rest") }
        XCTAssertEqual(until, at(30))
        XCTAssertEqual(plan.blocks[next.block].exerciseID, "mountain-climbers")
        XCTAssertEqual(engine.intervalProgress, .round(2, of: 8))
        engine.tick(now: at(230))
        XCTAssertTrue(engine.isFinished)
        XCTAssertEqual(engine.summary?.completedSets, 8)
    }

    func testPresetsUseKnownExercisesAndPlansDecodeWithoutIntervals() throws {
        for plan in IntervalWorkouts.presets(equipment: [.dumbbells]) + IntervalWorkouts.presets(equipment: []) {
            for block in plan.blocks {
                XCTAssertNotNil(ExerciseLibrary.bundled.exercise(id: block.exerciseID), block.exerciseID)
            }
        }
        let plain = WorkoutPlan(title: "Old", blocks: [])
        let decoded = try JSONDecoder().decode(WorkoutPlan.self, from: JSONEncoder().encode(plain))
        XCTAssertNil(decoded.interval)
    }
}
