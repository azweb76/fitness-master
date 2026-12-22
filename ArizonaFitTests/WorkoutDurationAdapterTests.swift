import XCTest
@testable import ArizonaFit

@MainActor
final class WorkoutDurationAdapterTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testFullSelectionIsIdenticalWhenItFits() throws {
        let plan = QuickWorkouts.mobility
        let option = try XCTUnwrap(WorkoutDurationAdapter.option(for: plan, minutes: 15))
        XCTAssertEqual(option.plan, plan)
        XCTAssertEqual(option.selection.reason, .fullFits)
        XCTAssertEqual(option.sourcePositions.flatMap { $0 }, plan.setOrder)
        XCTAssertTrue(WorkoutDurationAdapter.minutes.allSatisfy {
            WorkoutDurationAdapter.option(for: FitnessBenchmark.plan(), minutes: $0) == nil
        })
    }

    func testStrengthTrimsAccessoryWorkAndKeepsBothSidesOfSupersets() throws {
        let warm = PlannedBlock.straightSets("shoulder-rolls", count: 1, target: .duration(seconds: 45),
                                             recovery: .none, section: .warmUp)
        let cool = PlannedBlock.straightSets("cat-cow", count: 1, target: .duration(seconds: 35),
                                             recovery: .none, section: .coolDown)
        func exercise(_ id: String, sets: Int) -> PlannedBlock {
            .straightSets(id, count: sets, target: .reps(12), recovery: .rest(45))
        }
        var a = exercise("push-up", sets: 4)
        var b = exercise("db-row", sets: 4)
        a.supersetGroup = 4
        a.sets[0].targetRPE = 8
        b.supersetGroup = 4
        let plan = WorkoutPlan(title: "Strength", blocks: [warm, a, b, exercise("push-up", sets: 3),
                                                           exercise("air-squat", sets: 3), cool])
        let option = try XCTUnwrap(WorkoutDurationAdapter.option(for: plan, minutes: 5))
        XCTAssertEqual(option.selection.reason, .strength)
        XCTAssertLessThanOrEqual(WorkoutEstimate.seconds(for: option.plan), 300)
        XCTAssertEqual(option.plan.blocks.first, warm)
        XCTAssertEqual(option.plan.blocks.last, cool)
        XCTAssertEqual(option.plan.blocks.filter { $0.exerciseID == "push-up" }.count, 1)
        let pair = Array(option.plan.blocks[1...2])
        XCTAssertEqual(pair[0].sets.first?.targetRPE, 8)
        XCTAssertTrue(pair[1].sets.allSatisfy { $0.targetRPE == nil })
        XCTAssertNotNil(pair[0].supersetGroup)
        XCTAssertEqual(pair[0].supersetGroup, pair[1].supersetGroup)
        XCTAssertEqual(pair[0].sets.count, pair[1].sets.count)
        XCTAssertEqual(pair[1].sets[0].recovery, .rest(45))
        XCTAssertEqual(plan.totalSets, 16)
    }

    func testZoneTwoPreservesWarmupCooldownAndMinimumSteadyPart() throws {
        let plan = ZoneTwo.make(exerciseID: ExerciseLibrary.ID.briskWalk, minutes: 30)
        let option = try XCTUnwrap(WorkoutDurationAdapter.option(for: plan, minutes: 15))
        XCTAssertEqual(option.selection.reason, .cardio)
        XCTAssertEqual(option.plan.targetZone, ZoneTwo.zone)
        XCTAssertEqual(option.plan.blocks.first, plan.blocks.first)
        XCTAssertEqual(option.plan.blocks.last, plan.blocks.last)
        XCTAssertEqual(option.plan.blocks[1].sets[0].target, .duration(seconds: 300))
        XCTAssertEqual(WorkoutEstimate.seconds(for: option.plan), 900)
        XCTAssertTrue(OutdoorCardio.isOutdoor(option.plan))
        XCTAssertNil(WorkoutDurationAdapter.option(for: plan, minutes: 10))
    }

    func testEMOMAndTabataKeepCompleteCyclesAndTiming() throws {
        let moves = [IntervalMove("push-up", reps: 8), IntervalMove("air-squat", reps: 12)]
        let emom = IntervalWorkouts.emom(moves, minutes: 12)
        let shortEMOM = try XCTUnwrap(WorkoutDurationAdapter.option(for: emom, minutes: 5))
        XCTAssertEqual(shortEMOM.plan.interval?.format, .emom)
        XCTAssertEqual(shortEMOM.plan.blocks.map(\.exerciseID), ["push-up", "air-squat", "push-up", "air-squat"])
        XCTAssertTrue(shortEMOM.plan.blocks.flatMap(\.sets).allSatisfy { $0.windowSeconds == 60 })
        XCTAssertEqual(WorkoutEstimate.seconds(for: shortEMOM.plan), 240)

        let tabata = IntervalWorkouts.tabata(["high-knees", "mountain-climbers"], rounds: 16, work: 45, rest: 15)
        let shortTabata = try XCTUnwrap(WorkoutDurationAdapter.option(for: tabata, minutes: 5))
        XCTAssertEqual(shortTabata.plan.interval?.format, .tabata)
        XCTAssertEqual(shortTabata.plan.totalSets, 4)
        XCTAssertTrue(shortTabata.plan.blocks.allSatisfy { $0.sets[0].target == .duration(seconds: 45) })
        XCTAssertEqual(shortTabata.plan.blocks.first?.sets.first?.recovery, .rest(15))
        XCTAssertEqual(shortTabata.plan.blocks.last?.sets.first?.recovery, Recovery.none)
    }

    func testAMRAPChangesCapWithoutDroppingCircuitExercises() throws {
        let moves = [IntervalMove("air-squat", reps: 10), IntervalMove("push-up", reps: 8)]
        let plan = IntervalWorkouts.amrap(moves, minutes: 12)
        let option = try XCTUnwrap(WorkoutDurationAdapter.option(for: plan, minutes: 5))
        XCTAssertEqual(option.plan.blocks, plan.blocks)
        XCTAssertEqual(option.plan.interval?.capSeconds, 300)
        var engine = WorkoutEngine(plan: option.plan)
        engine.start(at: start)
        engine.completeSet(SetResult(reps: 10), at: start + 15)
        engine.tick(now: start + 300)
        XCTAssertEqual(option.selection.record(for: engine, prescription: option.plan).completion, .completed)
    }

    func testProgramCreditOnlyCompletesWhenReducedTimeIsActuallyDone() throws {
        let plan = WorkoutPlan(title: "Walk", blocks: [
            .straightSets(ExerciseLibrary.ID.briskWalk, count: 1, target: .duration(seconds: 1200), recovery: .none)
        ])
        let id = UUID()
        var request = ActiveWorkoutRequest(plan: plan, programSessionID: id, kind: .cardio,
                                           waterEveryMinutes: 20, programTargets: .init(plan: plan))
        XCTAssertTrue(request.applyDuration(5))
        XCTAssertEqual(request.waterEveryMinutes, 20)
        let bytes = try JSONFileStore<ActiveWorkoutRequest>.encode(request)
        // Older checkpoints encoded the route preference in both the request and its duration source.
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        var durationSource = try XCTUnwrap(legacy["durationSource"] as? [String: Any])
        legacy["recordsRoute"] = true
        durationSource["recordsRoute"] = true
        legacy["durationSource"] = durationSource
        request = try JSONFileStore<ActiveWorkoutRequest>.decode(JSONSerialization.data(withJSONObject: legacy))
        let choice = try XCTUnwrap(request.durationSelection)

        var shortSet = WorkoutEngine(plan: request.plan)
        shortSet.start(at: start)
        shortSet.completeSet(SetResult(), at: start + 90)
        let partial = try XCTUnwrap(WorkoutCheckpoint(profile: .owner, request: request, engine: shortSet,
                                                      savedAt: start + 90).completedWorkout())
        XCTAssertEqual(partial.durationRecord?.completion, .partial)
        XCTAssertFalse(TrainingLog(workouts: [partial]).completedSessionIDs.contains(id))

        var done = WorkoutEngine(plan: request.plan)
        done.start(at: start)
        done.tick(now: start + 300)
        let completed = try XCTUnwrap(WorkoutCheckpoint(profile: .owner, request: request, engine: done,
                                                        savedAt: start + 300).completedWorkout())
        XCTAssertEqual(completed.durationRecord, WorkoutDurationRecord(selection: choice, completion: .completed))
        XCTAssertEqual(completed.replay?.plan, request.plan)
        XCTAssertEqual(TrainingLog(workouts: [completed]).programStatus(for: id), .completedAdapted)
        XCTAssertTrue(request.applyDuration(nil))
        XCTAssertEqual(request.plan, plan)
        XCTAssertNil(request.durationSelection)
    }

    func testChallengeRequiresTheOriginalPrescriptionEvenIfAdaptationFinished() throws {
        let plan = WorkoutPlan(title: "Challenge", blocks: [
            .straightSets(ExerciseLibrary.ID.briskWalk, count: 1, target: .duration(seconds: 1200), recovery: .none)
        ])
        let day = ChallengeDayRef(challengeID: "test", day: 1)
        var request = ActiveWorkoutRequest(plan: plan, challengeDay: day)
        XCTAssertTrue(request.applyDuration(5))
        var shortened = WorkoutEngine(plan: request.plan)
        shortened.start(at: start)
        shortened.tick(now: start + 300)
        let activity = try XCTUnwrap(WorkoutCheckpoint(profile: .owner, request: request, engine: shortened,
                                                       savedAt: start + 300).completedWorkout())
        XCTAssertNil(activity.challengeDay)
        XCTAssertEqual(activity.summary.activeSeconds, 300)

        XCTAssertTrue(request.applyDuration(30))
        var full = WorkoutEngine(plan: request.plan)
        full.start(at: start)
        full.tick(now: start + 1200)
        let qualifying = try XCTUnwrap(WorkoutCheckpoint(profile: .owner, request: request, engine: full,
                                                        savedAt: start + 1200).completedWorkout())
        XCTAssertEqual(qualifying.challengeDay, day)
    }

    func testOmittedStrengthSetsAreOnlyWaivedAfterCompletingTheReducedPlan() throws {
        let plan = WorkoutPlan(title: "Strength", blocks: [
            .straightSets("push-up", count: 5, target: .reps(10), recovery: .rest(60)),
            .straightSets("air-squat", count: 5, target: .reps(10), recovery: .rest(60))
        ])
        let session = UUID()
        var request = ActiveWorkoutRequest(plan: plan, programSessionID: session, kind: .strengthA,
                                           programTargets: ProgramWorkoutTargets(plan: plan))
        XCTAssertTrue(request.applyDuration(5))
        XCTAssertLessThan(request.plan.totalSets, plan.totalSets)
        let minimal = try XCTUnwrap(request.programTargets)
        XCTAssertGreaterThan(minimal.waivedPositions.count, 0)
        var engine = WorkoutEngine(plan: request.plan)
        engine.start(at: start)
        engine.completeSet(SetResult(reps: 10), at: start + 15)
        engine.end(at: start + 20)
        let workout = try XCTUnwrap(WorkoutCheckpoint(profile: .owner, request: request, engine: engine,
                                                      savedAt: start + 20).completedWorkout())
        XCTAssertEqual(workout.programCredit?.creditedPositions.count, 1)
        XCTAssertEqual(workout.durationRecord?.completion, .partial)
        XCTAssertEqual(TrainingLog(workouts: [workout]).programStatus(for: session), .partial)
    }

}
