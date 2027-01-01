import XCTest
@testable import ArizonaFit

/// Seeing the rest left, changing reps and weights before and during a workout, and the iPhone's workout on the watch.
final class LiveWorkoutInputsTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1000)
    private func at(_ seconds: TimeInterval) -> Date { t0 + seconds }
    private func set(_ block: Int, _ set: Int) -> WorkoutPosition { WorkoutPosition(block: block, set: set) }

    private func rows(_ count: Int = 3, reps: Int = 10, weight: Double? = 40, rest: Int = 60) -> PlannedBlock {
        .straightSets("db-row", count: count, target: .reps(reps), weight: weight, recovery: .rest(rest))
    }

    private func finish(_ engine: inout WorkoutEngine, at now: Date) throws {
        let inputs = engine.inputs(at: try XCTUnwrap(engine.currentPosition))
        engine.completeSet(SetResult(reps: inputs.reps, weight: inputs.weight), at: now)
    }

    // MARK: Before starting

    func testOnlyWorkoutsWithWeightsWaitForSetup() {
        XCTAssertTrue(WorkoutPlan(title: "Weights", blocks: [
            .straightSets("push-up", count: 1, target: .reps(10), recovery: .none), rows(),
        ]).usesWeights())
        XCTAssertFalse(WorkoutPlan(title: "No weights", blocks: [
            .straightSets("push-up", count: 3, target: .reps(10), recovery: .rest(30)),
            PlannedBlock("air-bike", sets: [PlannedSet(.duration(seconds: 600))]),
        ]).usesWeights())
        XCTAssertFalse(WorkoutPlan(title: "Empty", blocks: [PlannedBlock("db-row", sets: [])]).usesWeights())
    }

    func testChangingAnExerciseBeforeStartingChangesAllItsSetsAndIsLogged() throws {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Rows", blocks: [rows()]))
        XCTAssertTrue(engine.changeInputs(at: set(0, 0), reps: 8, weight: 50))
        for index in 0..<3 {
            XCTAssertEqual(engine.inputs(at: set(0, index)), SetInputs(reps: 8, weight: 50))
            XCTAssertEqual(engine.target(at: set(0, index)), .reps(8))
        }
        if case .notStarted = engine.phase {} else { XCTFail("Changing weights must not start the workout") }
        XCTAssertNil(engine.startedAt)

        engine.start(at: t0)
        try finish(&engine, at: at(30))
        let logged = try XCTUnwrap(engine.log.first)
        XCTAssertEqual(logged.result, SetResult(reps: 8, weight: 50))
        // The plan keeps what it asked for, so the review at the end can offer to save the change.
        XCTAssertEqual(logged.target, .reps(10))
        let change = try XCTUnwrap(WorkoutTargetChange.changes(in: engine).first)
        XCTAssertEqual(change.previousReps, 10)
        XCTAssertEqual(change.reps, 8)
        XCTAssertEqual(change.previousWeight, 40)
        XCTAssertEqual(change.weight, 50)
    }

    func testSetsPlannedHeavierKeepTheirOwnWeight() {
        var block = rows()
        for index in block.sets.indices { block.sets[index].usesSetWeight = true }
        block.sets[2].weight = 60
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Rows", blocks: [block]))
        engine.changeInputs(at: set(0, 0), weight: 45)
        XCTAssertEqual((0..<3).map { engine.inputs(at: set(0, $0)).weight }, [45, 45, 60])
    }

    func testChangingOneSetLeavesTheSetsAfterItAlone() throws {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Rows", blocks: [rows()]))
        engine.changeInputs(at: set(0, 1), reps: 6, weight: 55, scope: .thisSet)
        let expected = [SetInputs(reps: 10, weight: 40), SetInputs(reps: 6, weight: 55), SetInputs(reps: 10, weight: 40)]
        XCTAssertEqual((0..<3).map { engine.inputs(at: set(0, $0)) }, expected)
        engine.start(at: t0)
        try finish(&engine, at: at(30))
        engine.skipRest(at: at(31))
        try finish(&engine, at: at(60))
        // Set 3 follows its own 40, not the 55 used just before it.
        XCTAssertEqual(engine.inputs(at: set(0, 2)), expected[2])
    }

    func testWeightsComeFromTheSuggestionAndThenFollowWhatWasUsed() throws {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Rows", blocks: [rows(weight: nil)]))
        XCTAssertNil(engine.inputs(at: set(0, 0)).weight)
        engine.startingWeights = ["db-row": 35]
        XCTAssertEqual(engine.inputs(at: set(0, 0)).weight, 35)
        engine.start(at: t0)
        engine.changeInputs(at: set(0, 0), weight: 45)
        try finish(&engine, at: at(30))
        XCTAssertEqual(engine.inputs(at: set(0, 1)).weight, 45)
        XCTAssertEqual(engine.inputs(at: set(0, 2)).weight, 45)
    }

    func testAnExerciseWithoutWeightsNeverGetsOne() {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Push", blocks: [
            .straightSets("push-up", count: 2, target: .reps(10), recovery: .rest(30)),
        ]))
        engine.startingWeights = ["push-up": 20]
        XCTAssertFalse(engine.changeInputs(at: set(0, 0), weight: 30))
        XCTAssertEqual(engine.inputs(at: set(0, 0)), SetInputs(reps: 10))
    }

    func testValuesStayInRangeAndBadPositionsAreRefused() {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Rows", blocks: [rows()]))
        engine.changeInputs(at: set(0, 0), reps: 9000, weight: 9000)
        XCTAssertEqual(engine.inputs(at: set(0, 0)), SetInputs(reps: 500, weight: 1000))
        engine.changeInputs(at: set(0, 0), weight: -5)
        XCTAssertEqual(engine.inputs(at: set(0, 0)).weight, 0)
        XCTAssertFalse(engine.changeInputs(at: set(0, 0), weight: .nan))
        XCTAssertFalse(engine.changeInputs(at: set(4, 0), reps: 5))
        XCTAssertFalse(engine.changeInputs(at: set(0, 7), reps: 5))
    }

    func testChangesSurviveAnotherLocationOrLength() {
        let warmUp = PlannedBlock.straightSets("push-up", count: 1, target: .reps(10), recovery: .none)
        var old = WorkoutEngine(plan: WorkoutPlan(title: "Full", blocks: [warmUp, rows()]))
        old.changeInputs(at: set(1, 0), reps: 8, weight: 55)
        // The shorter plan drops the warm-up and a set.
        var short = WorkoutEngine(plan: WorkoutPlan(title: "Short", blocks: [rows(2)]))
        short.keepInputs(from: old)
        XCTAssertEqual((0..<2).map { short.inputs(at: set(0, $0)) }, Array(repeating: SetInputs(reps: 8, weight: 55), count: 2))
        // A plan without that exercise keeps nothing.
        var other = WorkoutEngine(plan: WorkoutPlan(title: "Other", blocks: [warmUp]))
        other.keepInputs(from: old)
        XCTAssertNil(other.changedInputs)
    }

    func testReadyListShowsEachExerciseOnce() {
        let engine = WorkoutEngine(plan: WorkoutPlan(title: "Mix", blocks: [
            rows(2),
            PlannedBlock("air-bike", sets: [PlannedSet(.duration(seconds: 60))]),
            rows(2),
            rows(1, reps: 6),
        ]))
        let list = SetupExercise.list(engine)
        XCTAssertEqual(list.map(\.position), [set(0, 0), set(3, 0)])
        XCTAssertEqual(list.map(\.inputs.count), [2, 1])
        XCTAssertFalse(list[0].varies)
    }

    // MARK: During the workout

    func testRestChangesTheSetsToComeAndRepsDoneDoNot() throws {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Rows", blocks: [rows(4)]))
        engine.start(at: t0)
        engine.changeInputs(at: set(0, 0), reps: 7)
        XCTAssertEqual(engine.inputs(at: set(0, 0)).reps, 7)
        XCTAssertEqual(engine.target(at: set(0, 0)), .reps(10))
        try finish(&engine, at: at(30))
        XCTAssertEqual(engine.log.last?.result?.reps, 7)
        XCTAssertEqual(engine.inputs(at: set(0, 1)).reps, 10)

        engine.changeInputs(at: set(0, 1), reps: 8, weight: 35)
        XCTAssertEqual((1..<4).map { engine.inputs(at: set(0, $0)) }, Array(repeating: SetInputs(reps: 8, weight: 35), count: 3))
        // A finished set can't change.
        XCTAssertFalse(engine.changeInputs(at: set(0, 0), reps: 12, weight: 90))
        XCTAssertEqual(engine.log.first?.result, SetResult(reps: 7, weight: 40))
    }

    func testRepsDoneAreForgottenWhenASetIsSkipped() {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Max", blocks: [
            PlannedBlock("push-up", sets: [PlannedSet(.maxReps), PlannedSet(.maxReps)]),
        ]))
        engine.start(at: t0)
        engine.changeInputs(at: set(0, 0), reps: 21)
        XCTAssertEqual(engine.inputs(at: set(0, 0)).reps, 21)
        engine.skipSet(at: at(5))
        XCTAssertNil(engine.inputs(at: set(0, 1)).reps)
    }

    func testATimedCarryLogsItsWeightWhenTheClockRunsOut() throws {
        let carry = try XCTUnwrap(ExerciseLibrary.bundled.exercises.first { $0.isWeighted && $0.metric == .duration })
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Carry", blocks: [
            PlannedBlock(carry.id, sets: [PlannedSet(.duration(seconds: 40), weight: 50)]),
        ]))
        engine.changeInputs(at: set(0, 0), weight: 60)
        engine.start(at: t0)
        engine.tick(now: at(40))
        XCTAssertEqual(engine.log.first?.result, SetResult(durationSeconds: 40, weight: 60))
    }

    func testAnAddedRoundAsksForWhatTheLastOneWasChangedTo() {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Rows", blocks: [rows(2)]))
        engine.changeInputs(at: set(0, 0), reps: 12, weight: 30)
        engine.start(at: t0)
        engine.addRound()
        XCTAssertEqual(engine.inputs(at: set(0, 2)), SetInputs(reps: 12, weight: 30))
    }

    func testRestLengthCountsAddedTimeAndNotPauses() throws {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Rows", blocks: [rows(rest: 90)]))
        engine.start(at: t0)
        try finish(&engine, at: at(30))
        XCTAssertEqual(engine.restLength, 90)
        engine.adjustRest(by: 15, at: at(40))
        XCTAssertEqual(engine.restLength, 105)
        engine.pause(at: at(50))
        let paused = try XCTUnwrap(WorkoutMoment(engine))
        XCTAssertEqual(paused.remaining(at: at(500)), 85)
        engine.resume(at: at(80))
        XCTAssertEqual(try XCTUnwrap(engine.restLength), 105, accuracy: 0.001)
        let moment = try XCTUnwrap(WorkoutMoment(engine))
        XCTAssertEqual(try XCTUnwrap(moment.remaining(at: at(80))), 85, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(moment.restFraction(at: at(80))), 85.0 / 105, accuracy: 0.001)
        XCTAssertEqual(moment.restFraction(at: at(1000)), 0)
    }

    func testMomentDescribesTheSetAndWhatComesNext() throws {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Mix", blocks: [
            rows(2), PlannedBlock("plank", sets: [PlannedSet(.duration(seconds: 30))]),
        ]))
        XCTAssertNil(WorkoutMoment(engine))
        engine.start(at: t0)
        var moment = try XCTUnwrap(WorkoutMoment(engine))
        XCTAssertNil(moment.rest)
        XCTAssertNil(moment.remaining(at: at(5)))
        XCTAssertTrue(moment.takesReps)
        XCTAssertNil(moment.nextExerciseID)   // one more set of the same
        try finish(&engine, at: at(30))
        moment = try XCTUnwrap(WorkoutMoment(engine))
        XCTAssertEqual(moment.rest?.until, at(90))
        XCTAssertEqual(moment.position, set(0, 1))
        XCTAssertEqual(moment.inputs, SetInputs(reps: 10, weight: 40))
        XCTAssertEqual(moment.nextExerciseID, "plank")
        engine.skipRest(at: at(40))
        try finish(&engine, at: at(70))
        engine.skipRest(at: at(80))
        moment = try XCTUnwrap(WorkoutMoment(engine))
        XCTAssertEqual(moment.setEndsAt, at(110))
        XCTAssertEqual(moment.remaining(at: at(90)), 20)
        XCTAssertFalse(moment.takesReps)
    }

    func testTheCoachSaysTheChangedRepsAndWeight() {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Rows", blocks: [rows()]))
        engine.changeInputs(at: set(0, 0), reps: 8, weight: 45)
        engine.start(at: t0)
        var tracker = CoachTracker()
        XCTAssertEqual(tracker.cues(engine: engine, now: t0).first,
                       .startSet(exerciseID: "db-row", set: 1, of: 3, target: .reps(8), weight: 45))
        XCTAssertEqual(WorkoutActivitySnapshot(engine: engine, now: t0)?.detail, "Set 1 of 3 · 8 reps")
    }

    // MARK: Saved workouts

    func testAWorkoutSavedByAnOlderVersionStillOpens() throws {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Rows", blocks: [rows()]))
        engine.start(at: t0)
        try finish(&engine, at: at(30))
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(engine)) as? [String: Any])
        for key in ["changedInputs", "repsDone", "startingWeights", "keepsPlannedWeights"] { json[key] = nil }
        let old = try JSONDecoder().decode(WorkoutEngine.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old, engine)
        XCTAssertEqual(old.inputs(at: set(0, 1)), SetInputs(reps: 10, weight: 40))

        engine.changeInputs(at: set(0, 1), reps: 6, weight: 65)
        engine.startingWeights = ["db-row": 20]
        XCTAssertEqual(try JSONDecoder().decode(WorkoutEngine.self, from: JSONEncoder().encode(engine)), engine)
    }

    // MARK: The iPhone's workout on the watch

    func testTheWatchGetsTheRestTheSetAndTheReadyList() throws {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Rows", blocks: [rows()]))
        let ready = WatchPhoneWorkout(exercise: "Row", workoutID: UUID(),
                                      setup: .init(exercises: SetupExercise.list(engine), canStart: true), units: .imperial)
        XCTAssertEqual(try roundTrip(ready), ready)
        engine.start(at: t0)
        try finish(&engine, at: at(30.123))
        let resting = WatchPhoneWorkout(exercise: "Row", workoutID: UUID(), moment: WorkoutMoment(engine), units: .metric, tapsRest: true)
        XCTAssertEqual(try roundTrip(resting), resting)

        let older = try JSONDecoder().decode(WatchPhoneWorkout.self, from: Data(#"{"exercise":"Squat","isPaused":false}"#.utf8))
        XCTAssertNil(older.moment)
        XCTAssertNil(older.setup)
    }

    private func roundTrip(_ workout: WatchPhoneWorkout) throws -> WatchPhoneWorkout {
        let data = try XCTUnwrap(WatchPhoneWorkout.statusMessage(workout)[WatchPhoneWorkout.statusKey] as? Data)
        return try JSONDecoder().decode(WatchPhoneWorkout.self, from: data)
    }

    func testWatchChangesApplyOnceAndOnlyWhereTheyFit() throws {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Rows", blocks: [rows()]))
        let id = UUID()
        func send(_ change: WatchPhoneWorkout.Request.Change, at now: Date) throws -> Bool {
            let request = WatchPhoneWorkout.Request(workoutID: id, change: change)
            let received = try JSONDecoder().decode(WatchPhoneWorkout.Request.self, from: JSONEncoder().encode(request))
            XCTAssertEqual(received, request)
            return received.apply(to: &engine, at: now)
        }
        XCTAssertFalse(try send(.start, at: t0))   // the screen starts the workout, not the engine change
        let lighter = WatchPhoneWorkout.Request.Change.inputs(set(0, 0), SetInputs(reps: 8, weight: 35), .matchingSets)
        XCTAssertTrue(try send(lighter, at: t0))
        XCTAssertTrue(try send(lighter, at: t0))
        XCTAssertEqual(engine.inputs(at: set(0, 2)), SetInputs(reps: 8, weight: 35))

        engine.start(at: t0)
        XCTAssertFalse(try send(.addRest(seconds: 15, until: at(90)), at: at(10)))
        try finish(&engine, at: at(30))
        XCTAssertFalse(try send(lighter, at: at(31)))   // that set is done
        let more = WatchPhoneWorkout.Request.Change.addRest(seconds: 15, until: at(90))
        XCTAssertTrue(try send(more, at: at(40)))
        XCTAssertFalse(try send(more, at: at(40)))      // the rest already moved
        XCTAssertEqual(engine.remainingSeconds(at: at(40)), 65)
    }

    func testTheWatchStartsItsOwnWorkoutsAtTheSuggestedWeights() throws {
        var data = TrainingData()
        data.profile.setEquipment([.dumbbells], at: "home")
        data.customWorkouts = [CustomWorkout(name: "Rows", items: [CustomItem(exerciseID: "db-row", sets: 3, goal: .reps(10), restSeconds: 60)])]
        data.profile.workingWeights = ["db-row": 45]
        let option = try XCTUnwrap(WatchContext.make(from: data, includesBuiltInWorkouts: false).quick.first)
        XCTAssertEqual(option.startingWeights, ["db-row": 45])
        let older = try JSONFileStore<WatchWorkoutOption>.decode(JSONFileStore<WatchWorkoutOption>.encode(
            WatchWorkoutOption(title: "Old", detail: "", plan: option.plan)))
        XCTAssertNil(older.startingWeights)
    }
}
