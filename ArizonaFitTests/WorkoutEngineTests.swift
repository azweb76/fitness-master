import XCTest
@testable import ArizonaFit

final class WorkoutEngineTests: XCTestCase {
    func testTimedExerciseWaitsForEquipmentEvenWhenTimerCatchesUp() throws {
        let start = Date(timeIntervalSince1970: 100)
        let plan = WorkoutPlan(title: "Intervals", blocks: [
            PlannedBlock("push-up", sets: [PlannedSet(.duration(seconds: 10), recovery: .rest(5))]),
            PlannedBlock("air-bike", sets: [PlannedSet(.duration(seconds: 20))]),
        ])
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: start)

        engine.tick(now: start.addingTimeInterval(100)) { $0.block == 0 }
        XCTAssertEqual(engine.waitingForEquipment, true)
        XCTAssertEqual(engine.pausedAt, start.addingTimeInterval(15))
        XCTAssertEqual(engine.log.map(\.exerciseID), ["push-up"])

        let connectedAt = start.addingTimeInterval(120)
        engine.tick(now: connectedAt) { _ in true }
        XCTAssertFalse(engine.isPaused)
        XCTAssertEqual(engine.remainingSeconds(at: connectedAt), 20)
        engine.tick(now: connectedAt.addingTimeInterval(20))
        XCTAssertEqual(try XCTUnwrap(engine.summary).activeSeconds, 35)
        XCTAssertEqual(engine.log.map(\.exerciseID), ["push-up", "air-bike"])
    }

    func testWorkoutLeadInCountsFiveSeconds() {
        let start = ContinuousClock.now
        let countdown = WorkoutLeadIn(startedAt: start)
        XCTAssertEqual(countdown.remaining(at: start), 5)
        XCTAssertEqual(countdown.remaining(at: start.advanced(by: .milliseconds(4500))), 1)
        XCTAssertEqual(countdown.remaining(at: start.advanced(by: .seconds(5))), 0)
    }

    func testWatchCommandChangesWithTheActiveSetAndRest() throws {
        let plan = WorkoutPlan(title: "Test", blocks: [
            .straightSets("push-up", count: 2, target: .reps(10), recovery: .rest(20))
        ])
        let start = Date(timeIntervalSinceReferenceDate: 100.12345)
        let id = UUID()
        var engine = WorkoutEngine(plan: plan)
        XCTAssertNil(WatchPhoneWorkout.Command.current(in: engine, workoutID: id))
        engine.start(at: start)
        let first = try XCTUnwrap(WatchPhoneWorkout.Command.current(in: engine, workoutID: id))
        XCTAssertEqual(first.action, .completeSet)
        let encoded = try JSONEncoder().encode(first)
        XCTAssertEqual(try JSONDecoder().decode(WatchPhoneWorkout.Command.self, from: encoded), first)
        engine.completeSet(SetResult(reps: 10), at: start + 10)
        let rest = WatchPhoneWorkout.Command.current(in: engine, workoutID: id)
        XCTAssertEqual(rest?.action, .skipRest)
        XCTAssertNotEqual(rest, first)
        engine.skipRest(at: start + 11)
        let second = WatchPhoneWorkout.Command.current(in: engine, workoutID: id)
        XCTAssertEqual(second?.action, .completeSet)
        XCTAssertNotEqual(second, first)
        XCTAssertNotEqual(second, rest)
        engine.pause(at: start + 12)
        XCTAssertNil(WatchPhoneWorkout.Command.current(in: engine, workoutID: id))
    }

    func testLiveCardioScoreUsesWattsPerBeatAndExpiresWhenEitherSensorIsStale() throws {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        let heartRate = HeartRateSample(date: start, bpm: 150)
        let score = try XCTUnwrap(LiveWorkoutScore.cardio(watts: 180, powerDate: start + 7, heartRate: heartRate))
        XCTAssertEqual(score.value(at: start + 9), 1.2)
        XCTAssertNil(score.value(at: start + 10))
        XCTAssertNil(LiveWorkoutScore.cardio(watts: 180, powerDate: start + 10, heartRate: heartRate))
        XCTAssertNil(LiveWorkoutScore.cardio(watts: 180, powerDate: start, heartRate: .init(date: start, bpm: 0)))
        XCTAssertNil(LiveWorkoutScore.cardio(watts: -1, powerDate: start, heartRate: heartRate))
        let fresh = try XCTUnwrap(LiveWorkoutScore.cardio(watts: 180, powerDate: start, heartRate: heartRate))
        XCTAssertNil(fresh.value(at: start + 5))
    }

    func testLiveStrengthScoreUsesCurrentSetTimeAndTravelsInWatchWorkoutStatus() throws {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        let score = LiveWorkoutScore.strength(weight: 40, units: .imperial, startedAt: start)
        XCTAssertNil(score.value(at: start))
        XCTAssertEqual(score.value(at: start + 15), 160)
        XCTAssertEqual(score.value(at: start + 30), 80)
        let changedLoad = LiveWorkoutScore.strength(weight: 20, units: .imperial, startedAt: start)
        XCTAssertEqual(changedLoad.value(at: start + 30), 40)
        XCTAssertNil(LiveWorkoutScore.strength(weight: 0, units: .imperial, startedAt: start).value(at: start + 15))

        let workout = WatchPhoneWorkout(exercise: "Dumbbell row", liveScore: score)
        let status = WatchPhoneWorkout.statusMessage(workout)
        let data = try XCTUnwrap(status[WatchPhoneWorkout.statusKey] as? Data)
        XCTAssertEqual(try JSONDecoder().decode(WatchPhoneWorkout.self, from: data).liveScore, score)
        let olderStatus = Data(#"{"exercise":"Dumbbell row","isPaused":false}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(WatchPhoneWorkout.self, from: olderStatus).liveScore)
    }

    func testExerciseHistoryStrengthScoreUsesActiveTimeAndDisplayUnits() throws {
        let plan = WorkoutPlan(title: "Weights", blocks: [
            .straightSets("db-row", count: 3, target: .reps(10), recovery: .rest(0))
        ])
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: t0)
        engine.pause(at: at(10))
        engine.resume(at: at(40))
        engine.completeSet(SetResult(reps: 10, weight: 40), at: at(60))
        engine.completeSet(SetResult(reps: 2, weight: 20), at: at(75))
        engine.completeSet(SetResult(reps: 4, weight: 0), at: at(90))
        let workout = CompletedWorkout(kind: .strengthA, title: plan.title, summary: try XCTUnwrap(engine.summary),
                                       log: engine.log, loggedWeightUnits: .imperial)
        let score = try XCTUnwrap(ExerciseHistoryScore.strength(sets: workout.log, workout: workout, units: .metric))
        XCTAssertEqual(score, 80 * 0.45359237, accuracy: 0.0001)
        var quickLog = workout
        quickLog.kind = nil
        XCTAssertNil(ExerciseHistoryScore.strength(sets: quickLog.log, workout: quickLog, units: .metric))
    }

    let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)

    func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    /// 2 push-up sets (60 s rest) → plank 30 s (no rest) → 2× run 60 s with 30 s walk.
    func samplePlan() -> WorkoutPlan {
        WorkoutPlan(title: "Sample", blocks: [
            .straightSets("push-up", count: 2, target: .reps(10), recovery: .rest(60)),
            PlannedBlock("plank", sets: [PlannedSet(.duration(seconds: 30))]),
            .straightSets("easy-run", count: 2, target: .duration(seconds: 60), recovery: .walk(30)),
        ])
    }

    func testStartsOnFirstSet() {
        var engine = WorkoutEngine(plan: samplePlan())
        XCTAssertEqual(engine.phase, .notStarted)
        engine.start(at: t0)
        XCTAssertEqual(engine.phase, .working(WorkoutPosition(block: 0, set: 0), since: t0))
        XCTAssertEqual(engine.upNext, WorkoutPosition(block: 0, set: 1))
        XCTAssertNil(engine.remainingSeconds(at: at(5)))
    }

    func testCompleteSetRestsThenAdvancesOnTick() {
        var engine = WorkoutEngine(plan: samplePlan())
        engine.start(at: t0)
        engine.completeSet(SetResult(reps: 10), at: at(20))
        XCTAssertEqual(engine.phase, .resting(next: WorkoutPosition(block: 0, set: 1), until: at(80), kind: .rest))
        XCTAssertEqual(engine.remainingSeconds(at: at(50)), 30)

        engine.tick(now: at(79))
        if case .resting = engine.phase {} else { XCTFail("still resting") }
        engine.tick(now: at(80))
        XCTAssertEqual(engine.phase, .working(WorkoutPosition(block: 0, set: 1), since: at(80)))
        XCTAssertEqual(engine.log.count, 1)
        XCTAssertEqual(engine.log[0].result?.reps, 10)
    }

    func testSkipRestStartsNextSetNow() {
        var engine = WorkoutEngine(plan: samplePlan())
        engine.start(at: t0)
        engine.completeSet(SetResult(reps: 10), at: at(20))
        engine.skipRest(at: at(25))
        XCTAssertEqual(engine.phase, .working(WorkoutPosition(block: 0, set: 1), since: at(25)))
    }

    func testAdjustRestNeverGoesBelowNow() {
        var engine = WorkoutEngine(plan: samplePlan())
        engine.start(at: t0)
        engine.completeSet(SetResult(reps: 10), at: at(0))
        engine.adjustRest(by: 15, at: at(10))
        XCTAssertEqual(engine.remainingSeconds(at: at(10)), 65)
        engine.adjustRest(by: -500, at: at(10))
        XCTAssertEqual(engine.remainingSeconds(at: at(10)), 0)
    }

    func testTimedSetEndsItselfAndLogsFullDuration() {
        var engine = WorkoutEngine(plan: samplePlan())
        engine.start(at: t0)
        engine.completeSet(SetResult(reps: 10), at: at(0))
        engine.skipRest(at: at(0))
        engine.completeSet(SetResult(reps: 8), at: at(10))   // last push-up set → rest 60 → plank
        engine.tick(now: at(70))
        XCTAssertEqual(engine.phase, .working(WorkoutPosition(block: 1, set: 0), since: at(70)))
        XCTAssertEqual(engine.remainingSeconds(at: at(80)), 20)

        engine.tick(now: at(100))   // plank done at 100, no recovery → run starts at 100
        XCTAssertEqual(engine.phase, .working(WorkoutPosition(block: 2, set: 0), since: at(100)))
        XCTAssertEqual(engine.log.last?.result?.durationSeconds, 30)
        XCTAssertEqual(engine.log.last?.endedAt, at(100))
    }

    func testLateTickCatchesUpThroughIntervalsAndWalkRecovery() {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Intervals", blocks: [
            .straightSets("easy-run", count: 3, target: .duration(seconds: 60), recovery: .walk(30)),
        ]))
        engine.start(at: t0)
        engine.tick(now: at(70))
        XCTAssertEqual(engine.phase, .resting(next: WorkoutPosition(block: 0, set: 1), until: at(90), kind: .walk))
        // App was backgrounded; one late tick covers run 2, walk 2 and run 3.
        engine.tick(now: at(500))
        XCTAssertTrue(engine.isFinished)
        XCTAssertEqual(engine.log.count, 3)
        XCTAssertEqual(engine.summary?.endedAt, at(240))
        XCTAssertEqual(engine.summary?.activeSeconds, 240)
    }

    func testRepsInTimeWaitsForRepCount() {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Squat test", blocks: [
            PlannedBlock("air-squat", sets: [PlannedSet(.repsInTime(seconds: 60))]),
        ]))
        engine.start(at: t0)
        engine.tick(now: at(61))
        XCTAssertEqual(engine.remainingSeconds(at: at(61)), 0)
        XCTAssertFalse(engine.isFinished)
        engine.completeSet(SetResult(reps: 34), at: at(65))
        XCTAssertTrue(engine.isFinished)
        XCTAssertEqual(engine.log.first?.result?.reps, 34)
    }

    func testPauseFreezesClockAndResumeShiftsIt() {
        var engine = WorkoutEngine(plan: samplePlan())
        engine.start(at: t0)
        engine.completeSet(SetResult(reps: 10), at: at(0))   // rest until 60
        engine.pause(at: at(20))
        XCTAssertTrue(engine.isPaused)
        XCTAssertEqual(engine.remainingSeconds(at: at(200)), 40)
        engine.tick(now: at(200))
        engine.completeSet(SetResult(reps: 1), at: at(200))   // ignored while paused
        if case .resting = engine.phase {} else { XCTFail("should still be resting") }

        engine.resume(at: at(120))   // paused 100 s
        XCTAssertEqual(engine.phase, .resting(next: WorkoutPosition(block: 0, set: 1), until: at(160), kind: .rest))
        XCTAssertEqual(engine.pausedSeconds, 100)
    }

    func testSkipSetSkipsItsRecovery() {
        var engine = WorkoutEngine(plan: samplePlan())
        engine.start(at: t0)
        engine.skipSet(at: at(5))
        XCTAssertEqual(engine.phase, .working(WorkoutPosition(block: 0, set: 1), since: at(5)))
        XCTAssertTrue(engine.log[0].skipped)
        XCTAssertNil(engine.log[0].result)
    }

    func testSkipExerciseSkipsRemainingSets() {
        var engine = WorkoutEngine(plan: samplePlan())
        engine.start(at: t0)
        engine.skipExercise(at: at(5))
        XCTAssertEqual(engine.phase, .working(WorkoutPosition(block: 1, set: 0), since: at(5)))
        XCTAssertEqual(engine.log.count, 2)
        XCTAssertTrue(engine.log.allSatisfy(\.skipped))
    }

    func testSkipExerciseWhileRestingSkipsUpcomingExercise() {
        var engine = WorkoutEngine(plan: samplePlan())
        engine.start(at: t0)
        engine.completeSet(SetResult(reps: 10), at: at(0))
        engine.skipRest(at: at(0))
        engine.completeSet(SetResult(reps: 10), at: at(10))  // resting before plank
        engine.skipExercise(at: at(15))
        XCTAssertEqual(engine.phase, .working(WorkoutPosition(block: 2, set: 0), since: at(15)))
        XCTAssertEqual(engine.log.last?.exerciseID, "plank")
        XCTAssertEqual(engine.log.last?.skipped, true)
    }

    func testFinishSummaryCountsVolumeAndSkips() {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Goblet", blocks: [
            .straightSets("goblet-squat", count: 3, target: .reps(10), weight: 25, recovery: .rest(90)),
        ]))
        engine.start(at: t0)
        engine.completeSet(SetResult(reps: 10, weight: 25), at: at(30))
        engine.skipRest(at: at(30))
        engine.completeSet(SetResult(reps: 8, weight: 30, rpe: 8), at: at(60))
        engine.skipRest(at: at(60))
        engine.skipSet(at: at(65))
        let summary = try! XCTUnwrap(engine.summary)
        XCTAssertEqual(summary.completedSets, 2)
        XCTAssertEqual(summary.skippedSets, 1)
        XCTAssertEqual(summary.volume, 10 * 25 + 8 * 30)
        XCTAssertEqual(summary.activeSeconds, 65)
        XCTAssertFalse(summary.endedEarly)
    }

    func testEndEarlyWhilePausedExcludesPausedTime() {
        var engine = WorkoutEngine(plan: samplePlan())
        engine.start(at: t0)
        engine.pause(at: at(10))
        engine.end(at: at(110))
        let summary = try! XCTUnwrap(engine.summary)
        XCTAssertTrue(summary.endedEarly)
        XCTAssertEqual(summary.activeSeconds, 10)
        XCTAssertEqual(summary.completedSets, 0)
    }

    func testEmptyBlocksAreSkippedAndEmptyPlanFinishesImmediately() {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Gaps", blocks: [
            PlannedBlock("push-up", sets: []),
            PlannedBlock("plank", sets: [PlannedSet(.maxDuration)]),
        ]))
        engine.start(at: t0)
        XCTAssertEqual(engine.phase, .working(WorkoutPosition(block: 1, set: 0), since: t0))

        var empty = WorkoutEngine(plan: WorkoutPlan(title: "Empty", blocks: []))
        empty.start(at: t0)
        XCTAssertTrue(empty.isFinished)
    }

    func testEngineRoundTripsThroughJSON() throws {
        var engine = WorkoutEngine(plan: samplePlan())
        engine.start(at: t0)
        engine.completeSet(SetResult(reps: 10), at: at(20))
        let data = try JSONEncoder().encode(engine)
        let decoded = try JSONDecoder().decode(WorkoutEngine.self, from: data)
        XCTAssertEqual(decoded, engine)
    }

    func testElapsedFreezesWhilePaused() {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Hold", blocks: [PlannedBlock("plank", sets: [PlannedSet(.maxDuration)])]))
        engine.start(at: t0)
        XCTAssertEqual(engine.elapsedSeconds(at: at(10)), 10)
        engine.pause(at: at(10))
        XCTAssertEqual(engine.elapsedSeconds(at: at(50)), 10)
        engine.resume(at: at(50))
        XCTAssertEqual(engine.elapsedSeconds(at: at(55)), 15)
        engine.completeSet(SetResult(), at: at(55))
        XCTAssertEqual(engine.log.first?.result?.durationSeconds, 15)
    }
}

final class SupersetTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 0)

    /// A (3 sets) + B (2 sets) superset, then C (1 set).
    private func plan() -> WorkoutPlan {
        var a = PlannedBlock.straightSets("push-up", count: 3, target: .reps(10), recovery: .rest(60))
        var b = PlannedBlock.straightSets("db-row", count: 2, target: .reps(10), recovery: .rest(90))
        a.supersetGroup = 1
        b.supersetGroup = 1
        let c = PlannedBlock.straightSets("plank", count: 1, target: .reps(5), recovery: .none)
        return WorkoutPlan(title: "SS", blocks: [a, b, c])
    }

    func testOrderAlternatesRounds() {
        let order = plan().setOrder.map { "\($0.block).\($0.set)" }
        XCTAssertEqual(order, ["0.0", "1.0", "0.1", "1.1", "0.2", "2.0"])
    }

    func testNoRestInsideRoundRestAfterRound() {
        var engine = WorkoutEngine(plan: plan())
        engine.start(at: t0)
        engine.completeSet(SetResult(reps: 10), at: t0 + 30)           // A1
        guard case .working(let p, _) = engine.phase else { return XCTFail("expected straight to B1") }
        XCTAssertEqual(p, WorkoutPosition(block: 1, set: 0))
        engine.completeSet(SetResult(reps: 10), at: t0 + 60)           // B1 → round rest (B's 90 s)
        guard case .resting(let next, let until, _) = engine.phase else { return XCTFail("expected rest") }
        XCTAssertEqual(next, WorkoutPosition(block: 0, set: 1))
        XCTAssertEqual(until, t0 + 150)
    }

    func testRunsToTheEndAndLogsEverySet() {
        var engine = WorkoutEngine(plan: plan())
        engine.start(at: t0)
        var now = t0
        while !engine.isFinished {
            now += 100
            engine.tick(now: now)
            engine.skipRest(at: now)
            engine.completeSet(SetResult(reps: 5), at: now)
        }
        XCTAssertEqual(engine.log.count, 6)
        XCTAssertEqual(engine.log.map(\.exerciseID), ["push-up", "db-row", "push-up", "db-row", "push-up", "plank"])
    }

    func testSkipExerciseInSupersetKeepsPartner() {
        var engine = WorkoutEngine(plan: plan())
        engine.start(at: t0)
        engine.skipExercise(at: t0 + 5)                                  // skip all of A
        XCTAssertEqual(engine.currentPosition, WorkoutPosition(block: 1, set: 0))
        engine.completeSet(SetResult(reps: 10), at: t0 + 20)           // B1
        engine.skipRest(at: t0 + 30)
        XCTAssertEqual(engine.currentPosition, WorkoutPosition(block: 1, set: 1))
    }

    func testPlainPlansKeepTheirOrder() {
        let p = WorkoutPlan(title: "Plain", blocks: [
            .straightSets("push-up", count: 2, target: .reps(5), recovery: .rest(30)),
            .straightSets("plank", count: 1, target: .reps(5), recovery: .none),
        ])
        XCTAssertEqual(p.setOrder.map { "\($0.block).\($0.set)" }, ["0.0", "0.1", "1.0"])
        XCTAssertTrue(p.supersetPartners(of: 0).isEmpty)
        XCTAssertEqual(plan().supersetPartners(of: 0), [1])
    }
}
