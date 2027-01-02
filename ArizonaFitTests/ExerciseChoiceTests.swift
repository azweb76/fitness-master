import XCTest
@testable import ArizonaFit

final class ExerciseChoiceTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 0)
    private let done = SetResult(reps: 10)

    /// Push-ups (3 sets), a superset of rows and curls (2 rounds), then squats (2 sets, no rest after the last).
    private func started() -> WorkoutEngine {
        var row = PlannedBlock.straightSets("db-row", count: 2, target: .reps(10), recovery: .rest(90))
        var curl = PlannedBlock.straightSets("db-curl", count: 2, target: .reps(10), recovery: .rest(90))
        row.supersetGroup = 1
        curl.supersetGroup = 1
        var squat = PlannedBlock.straightSets("bodyweight-squat", count: 2, target: .reps(10), recovery: .rest(45))
        squat.sets[1].recovery = .none
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Choices", blocks: [
            .straightSets("push-up", count: 3, target: .reps(10), recovery: .rest(60)), row, curl, squat,
        ]))
        engine.start(at: t0)
        return engine
    }

    /// Finishes every set left and returns the order they were logged in.
    private func order(finishing engine: inout WorkoutEngine) -> [String] {
        for _ in 0..<50 where !engine.isFinished {
            engine.skipRest(at: t0 + 500)
            engine.completeSet(done, at: t0 + 500)
        }
        XCTAssertTrue(engine.isFinished)
        return engine.log.map { "\($0.position.block).\($0.position.set)" }
    }

    func testChoosingDuringARestKeepsTheRestAndComesBack() {
        var engine = started()
        engine.completeSet(done, at: t0 + 10)
        XCTAssertEqual(engine.exerciseChoices, [1..<3, 3..<4])
        engine.chooseExercise(block: 3, at: t0 + 20)
        XCTAssertEqual(engine.phase, .resting(next: .init(block: 3, set: 0), until: t0 + 70, kind: .rest))
        XCTAssertEqual(engine.exerciseChoices, [0..<1, 1..<3])
        XCTAssertEqual(engine.setsLeft(inBlock: 0), 2)
        XCTAssertEqual(order(finishing: &engine), ["0.0", "3.0", "3.1", "0.1", "0.2", "1.0", "2.0", "1.1", "2.1"])
        XCTAssertEqual(engine.summary?.skippedSets, 0)
        XCTAssertEqual(engine.summary?.completedSets, 9)
    }

    func testChoosingMidSetLogsNothingForIt() {
        var engine = started()
        engine.chooseExercise(block: 2, at: t0 + 20)
        XCTAssertEqual(engine.phase, .working(.init(block: 1, set: 0), since: t0 + 20))
        XCTAssertTrue(engine.log.isEmpty)
        XCTAssertEqual(order(finishing: &engine), ["1.0", "2.0", "1.1", "2.1", "0.0", "0.1", "0.2", "3.0", "3.1"])
    }

    func testChoosingAgainBeforeTheFirstChoiceIsDone() {
        var engine = started()
        engine.chooseExercise(block: 3, at: t0)
        engine.completeSet(done, at: t0 + 10)
        engine.chooseExercise(block: 0, at: t0 + 20)
        XCTAssertEqual(order(finishing: &engine), ["3.0", "0.0", "0.1", "0.2", "3.1", "1.0", "2.0", "1.1", "2.1"])
    }

    func testThePlansLastSetGetsARestWhenMoreFollows() {
        var engine = started()
        engine.chooseExercise(block: 3, at: t0)
        engine.completeSet(done, at: t0 + 10)
        engine.skipRest(at: t0 + 20)
        engine.completeSet(done, at: t0 + 30)
        XCTAssertEqual(engine.phase, .resting(next: .init(block: 0, set: 0), until: t0 + 75, kind: .rest))
    }

    func testNoChoiceWhilePausedInIntervalsOrWithNothingElseLeft() {
        var engine = started()
        engine.pause(at: t0 + 5)
        let paused = engine
        engine.chooseExercise(block: 3, at: t0 + 10)
        XCTAssertEqual(engine, paused)

        var single = WorkoutEngine(plan: WorkoutPlan(title: "One", blocks: [
            .straightSets("push-up", count: 2, target: .reps(10), recovery: .rest(60)),
        ]))
        single.start(at: t0)
        XCTAssertTrue(single.exerciseChoices.isEmpty)
    }

    func testTheOrderSurvivesSavingAndOlderWorkoutsStillOpen() throws {
        var engine = started()
        let old = try JSONEncoder().encode(engine)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("chosenOrder"))
        XCTAssertNil(try JSONDecoder().decode(WorkoutEngine.self, from: old).chosenOrder)
        engine.chooseExercise(block: 3, at: t0)
        var restored = try JSONDecoder().decode(WorkoutEngine.self, from: JSONEncoder().encode(engine))
        XCTAssertEqual(restored, engine)
        XCTAssertEqual(order(finishing: &restored).prefix(3), ["3.0", "3.1", "0.0"])
    }

    // MARK: Swapping in an alternate

    private func exercise(_ id: String) -> Exercise { ExerciseLibrary.bundled.exercise(id: id)! }

    func testSwapKeepsFinishedSetsAndTheRest() {
        var engine = started()
        engine.completeSet(done, at: t0 + 10)
        XCTAssertTrue(engine.swap(exercise("push-up"), for: exercise("db-floor-press"), startingWeight: 20, at: t0 + 20))
        XCTAssertEqual(engine.phase, .resting(next: .init(block: 0, set: 1), until: t0 + 70, kind: .rest))
        XCTAssertEqual(engine.log.map(\.exerciseID), ["push-up"])
        XCTAssertEqual(engine.inputs(at: .init(block: 0, set: 1)), SetInputs(reps: 10, weight: 20))
        engine.skipRest(at: t0 + 30)
        engine.completeSet(SetResult(reps: 8, weight: 25), at: t0 + 60)
        XCTAssertEqual(engine.log.map(\.exerciseID), ["push-up", "db-floor-press"])
        XCTAssertEqual(engine.inputs(at: .init(block: 0, set: 2)).weight, 25)
        let replay = WorkoutReplay(plan: engine.plan, log: engine.log, source: nil, units: .imperial)
        XCTAssertEqual(replay.plan.blocks[0].exerciseID, "db-floor-press")
        XCTAssertNil(replay.plan.blocks[0].sets[0].weight)
        XCTAssertEqual(replay.plan.blocks[0].sets[1].weight, 25)
    }

    func testSwapMidSetStartsTheSetOverAndConvertsReps() {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Core", blocks: [
            .straightSets("reverse-crunch", count: 2, target: .reps(10), recovery: .rest(30)),
        ]))
        XCTAssertFalse(engine.canSwap(exercise("reverse-crunch")))
        engine.start(at: t0)
        XCTAssertTrue(engine.swap(exercise("reverse-crunch"), for: exercise("plank"), startingWeight: nil, at: t0 + 15))
        XCTAssertEqual(engine.phase, .working(.init(block: 0, set: 0), since: t0 + 15))
        XCTAssertEqual(engine.currentSet?.target, .duration(seconds: 30))
        XCTAssertTrue(engine.log.isEmpty)
        XCTAssertFalse(engine.canSwap(exercise("reverse-crunch")))
    }
}
