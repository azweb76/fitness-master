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

    func testRepTempoGuidesPhasesAndStopsAtPrescribedCount() {
        let tempo = RepTempo(position: .init(block: 0, set: 0), settings: .init(), targetReps: 2, now: t0)
        XCTAssertEqual(tempo.frame(at: at(1)).phase, .ready)
        XCTAssertEqual(tempo.frame(at: at(3)).phase, .lower)
        XCTAssertEqual(tempo.frame(at: at(4.5)).progress, 0.5, accuracy: 0.0001)
        XCTAssertEqual(tempo.frame(at: at(6)).phase, .hold)
        XCTAssertEqual(tempo.frame(at: at(7)).phase, .lift)
        XCTAssertEqual(tempo.frame(at: at(8)).cue, 2)
        XCTAssertEqual(tempo.frame(at: at(13)).phase, .finished)
        XCTAssertNil(tempo.frame(at: at(13)).nextBoundary)
    }

    func testLiftDropTempoStartsWithLiftAndUsesCuesByDefault() {
        let tempo = RepTempo.start(position: .init(block: 0, set: 0), at: t0)
        XCTAssertTrue(tempo.settings.cues)
        XCTAssertEqual(tempo.frame(at: at(0.5)).phase, .lift)
        XCTAssertEqual(tempo.frame(at: at(1)).progress, 0.5, accuracy: 0.0001)
        XCTAssertEqual(tempo.frame(at: at(1.5)).phase, .lower)
        XCTAssertEqual(tempo.frame(at: at(1.5)).progress, 0, accuracy: 0.0001)
        XCTAssertEqual(tempo.frame(at: at(3)).progress, 0.5, accuracy: 0.0001)
        XCTAssertEqual(tempo.frame(at: at(4.5)).phase, .lift)
        XCTAssertEqual(tempo.frame(at: at(4.5)).cue, 2)
    }

    func testRepTempoIsAvailableOnlyDuringWorkingRepSets() throws {
        let plan = WorkoutPlan(title: "Lift", blocks: [
            .straightSets("db-row", count: 2, target: .reps(10), recovery: .rest(5)),
            PlannedBlock("plank", sets: [PlannedSet(.duration(seconds: 10))]),
        ])
        var engine = WorkoutEngine(plan: plan)
        XCTAssertNil(engine.activeRepTempoPosition)
        engine.start(at: t0)
        XCTAssertEqual(engine.activeRepTempoPosition, .init(block: 0, set: 0))
        engine.completeSet(.init(reps: 10), at: at(40))
        XCTAssertNil(engine.activeRepTempoPosition)
        engine.tick(now: at(45))
        let position = try XCTUnwrap(engine.activeRepTempoPosition)
        var second = RepTempo.start(position: position, targetReps: engine.currentSet?.target.prescribedReps, at: at(45))
        XCTAssertEqual(second.position, .init(block: 0, set: 1))
        XCTAssertEqual(second.targetReps, 10)
        XCTAssertEqual(second.frame(at: at(45.5)).phase, .lift)
        engine.pause(at: at(48))
        second.setPaused(workout: engine.isPaused, at: at(48))
        XCTAssertTrue(second.isPaused)
        engine.resume(at: at(49))
        engine.completeSet(.init(reps: 10), at: at(85))
        engine.tick(now: at(90))
        XCTAssertNil(engine.activeRepTempoPosition)
    }

    func testRepTempoSteadyBeatSurvivesPausesAndMirrorsItsClock() throws {
        var settings = RepTempo.Settings()
        settings.mode = .beat
        settings.repsPerMinute = 120
        var tempo = RepTempo(position: .init(block: 0, set: 0), settings: settings, targetReps: nil, now: t0)
        XCTAssertEqual(tempo.frame(at: at(3.5)).cue, 2)
        tempo.setPaused(manually: true, at: at(3.75))
        tempo.setPaused(workout: true, at: at(5))
        tempo.setPaused(workout: false, at: at(7))
        XCTAssertEqual(tempo.frame(at: at(8)).progress, 0.5, accuracy: 0.0001)
        XCTAssertNil(tempo.frame(at: at(8)).nextBoundary)
        tempo.setPaused(manually: false, at: at(8))
        XCTAssertEqual(tempo.frame(at: at(8.25)).cue, 3)

        let workout = WatchPhoneWorkout(exercise: "Squat", repTempo: tempo)
        let data = try XCTUnwrap(WatchPhoneWorkout.statusMessage(workout)[WatchPhoneWorkout.statusKey] as? Data)
        let decoded = try JSONDecoder().decode(WatchPhoneWorkout.self, from: data)
        XCTAssertEqual(decoded.repTempo, tempo)
        XCTAssertEqual(decoded.repTempo?.frame(at: at(8.25)).phase, .beat)
        let olderStatus = Data(#"{"exercise":"Squat","isPaused":false}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(WatchPhoneWorkout.self, from: olderStatus).repTempo)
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

    func testLiveCardioScoreUsesBeatsPerDistanceAndExpiresWhenEitherSensorIsStale() throws {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        let position = WorkoutPosition(block: 0, set: 0)
        let heartRate = HeartRateSample(date: start + 2, bpm: 120)
        var recorder = CardioDistanceRecorder()
        recorder.record(meters: 500, at: start, position: position, heartRate: nil, maximumGap: 5)
        recorder.record(meters: 510, at: start + 2, position: position, heartRate: heartRate, maximumGap: 5)
        recorder.record(meters: 530, at: start + 5, position: position, heartRate: heartRate, maximumGap: 5)
        let score = try XCTUnwrap(recorder.liveScore(position: position, startedAt: start, now: start + 6,
                                                     heartRate: heartRate, units: .metric))
        XCTAssertEqual(try XCTUnwrap(score.value(at: start + 6)), 1000.0 / 3, accuracy: 0.001)
        XCTAssertNil(score.value(at: start + 10))
        recorder.breakContinuity()
        recorder.record(meters: 900, at: start + 12, position: position, heartRate: nil, maximumGap: 5)
        XCTAssertEqual(recorder.intervals.map(\.meters), [10, 20])
        XCTAssertNil(CardioDistanceScore.value(bpm: 120, seconds: 60, meters: 0))
        XCTAssertEqual(CardioDistanceScore.value(bpm: 120, seconds: 60, meters: 1000), 120)
        XCTAssertEqual(CardioDistanceScore.value(bpm: 100, seconds: 60, meters: 1000), 100)
    }

    func testLiveStrengthScoreUsesCurrentSetTimeAndTravelsInWatchWorkoutStatus() throws {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        let score = LiveWorkoutScore.strengthTime(weight: 40, units: .imperial, startedAt: start)
        XCTAssertNil(score.value(at: start))
        XCTAssertEqual(score.value(at: start + 15), 600)
        XCTAssertEqual(score.value(at: start + 30), 1200)
        let changedLoad = LiveWorkoutScore.strengthTime(weight: 20, units: .imperial, startedAt: start)
        XCTAssertEqual(changedLoad.value(at: start + 30), 600)
        XCTAssertNil(LiveWorkoutScore.strengthTime(weight: 0, units: .imperial, startedAt: start).value(at: start + 15))

        let workout = WatchPhoneWorkout(exercise: "Dumbbell row", strengthTimeScore: score)
        let status = WatchPhoneWorkout.statusMessage(workout)
        let data = try XCTUnwrap(status[WatchPhoneWorkout.statusKey] as? Data)
        XCTAssertEqual(try JSONDecoder().decode(WatchPhoneWorkout.self, from: data).strengthTimeScore, score)
        let olderStatus = Data(#"{"exercise":"Dumbbell row","isPaused":false}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(WatchPhoneWorkout.self, from: olderStatus).strengthTimeScore)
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
        XCTAssertEqual(score, 1500 * 0.45359237, accuracy: 0.0001)
        var quickLog = workout
        quickLog.kind = nil
        XCTAssertNil(ExerciseHistoryScore.strength(sets: quickLog.log, workout: quickLog, units: .metric))
    }

    func testBestStrengthScoreUsesWorkoutTotalsAndResetsOnlyOneExercise() throws {
        func workout(startingAt start: Date, weights: [Double]) throws -> CompletedWorkout {
            let plan = WorkoutPlan(title: "Weights", blocks: [
                .straightSets("db-row", count: weights.count, target: .reps(10), recovery: .rest(0)),
                PlannedBlock("goblet-squat", sets: [PlannedSet(.reps(10))]),
            ])
            var engine = WorkoutEngine(plan: plan)
            engine.start(at: start)
            for (index, weight) in weights.enumerated() {
                engine.completeSet(.init(reps: 10, weight: weight), at: start + Double(index + 1) * 20)
            }
            engine.completeSet(.init(reps: 10, weight: 10), at: start + Double(weights.count + 1) * 20)
            return CompletedWorkout(kind: .strengthA, title: plan.title, summary: try XCTUnwrap(engine.summary),
                                    log: engine.log, loggedWeightUnits: .imperial)
        }
        let first = try workout(startingAt: t0, weights: [40, 40])
        let later = try workout(startingAt: at(100), weights: [50])
        let workouts = [later, first]
        let scores = ExerciseHistoryScore.strengthScores(for: "db-row", workouts: workouts, units: .imperial)
        XCTAssertEqual(scores.map(\.total), [1600, 1000])
        XCTAssertEqual(scores.map(\.date), [first.date, later.date])
        let before = ExerciseHistoryScore.bestStrength(in: scores, since: nil)
        XCTAssertEqual(before?.total, 1600)
        XCTAssertEqual(before?.date, first.date)

        var phone = TrainingData()
        phone.workouts = [first]
        phone.strengthScoreResetDates["db-row"] = at(10)
        var peer = TrainingData()
        peer.workouts = [later]
        peer.strengthScoreResetDates["db-row"] = t0
        let merged = TrainingMerge.merge(local: peer, remote: phone)
        let restored = try JSONDecoder().decode(TrainingData.self, from: JSONEncoder().encode(merged))
        XCTAssertEqual(restored.strengthScoreResetDates["db-row"], at(10))
        XCTAssertEqual(restored.workouts.count, 2)
        let restoredScores = ExerciseHistoryScore.strengthScores(for: "db-row", workouts: restored.workouts, units: .imperial)
        XCTAssertEqual(restoredScores.map(\.total), [1600, 1000])
        let after = ExerciseHistoryScore.bestStrength(in: restoredScores, since: restored.strengthScoreResetDates["db-row"])
        XCTAssertEqual(after?.total, 1000)
        XCTAssertNil(restored.strengthScoreResetDates["goblet-squat"])
        let squats = ExerciseHistoryScore.strengthScores(for: "goblet-squat", workouts: restored.workouts, units: .imperial)
        XCTAssertEqual(ExerciseHistoryScore.bestStrength(in: squats, since: nil)?.total, 200)
        XCTAssertEqual(ExerciseHistoryScore.strength(sets: first.log.filter { $0.exerciseID == "db-row" }, workout: first,
                                                     units: .imperial), 1600)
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

    func testUnlimitedSupersetRepeatsUntilEndedAndPreservesCompletedSets() throws {
        let a = CustomItem(exerciseID: "push-up", sets: 1, goal: .reps(10), restSeconds: 0)
        let b = CustomItem(exerciseID: "db-row", sets: 1, goal: .reps(10), restSeconds: 15)
        let c = CustomItem(exerciseID: "plank", sets: 1, goal: .seconds(90), restSeconds: 0)
        let group = CustomSuperset(exerciseIDs: [a.id, b.id], rounds: 1, restSeconds: 15, unlimitedRounds: true)
        let workout = CustomWorkout(name: "Circuit", items: [a, b, c], supersets: [group])
        let copy = workout.duplicated(name: "Copy")
        var engine = WorkoutEngine(plan: copy.plan)
        engine.start(at: t0)
        for round in 0..<12 {
            XCTAssertEqual(engine.intervalProgress, .openRound(round + 1))
            engine.completeSet(SetResult(reps: 10), at: t0 + Double(round * 30 + 5))
            engine.completeSet(SetResult(reps: 10), at: t0 + Double(round * 30 + 10))
            guard case .resting = engine.phase else { return XCTFail("Expected rest between rounds") }
            if round < 11 { engine.skipRest(at: t0 + Double(round * 30 + 25)) }
        }
        engine = try JSONDecoder().decode(WorkoutEngine.self, from: JSONEncoder().encode(engine))
        engine.finishRounds(at: t0 + 340)
        XCTAssertEqual(engine.currentPosition, WorkoutPosition(block: 2, set: 0))
        XCTAssertEqual(engine.log.filter { !$0.skipped }.count, 24)
        engine.tick(now: t0 + 430)
        XCTAssertEqual(engine.log.last?.result?.durationSeconds, 90)
        XCTAssertTrue(engine.isFinished)
    }

    func testCustomDurationPreservesExactSecondsPastOneHour() {
        let exercise = CustomItem(exerciseID: "plank", sets: 1, goal: .seconds(3_727), restSeconds: 0)
        let workout = CustomWorkout(name: "Timed", items: [exercise])
        XCTAssertEqual(workout.plan.blocks.first?.sets.first?.target.timeLimitSeconds, 3_727)
    }

    func testFixedSupersetRoundCountSurvivesSavingAboveTen() throws {
        let a = CustomItem(exerciseID: "push-up", sets: 1, goal: .reps(10), restSeconds: 0)
        let b = CustomItem(exerciseID: "db-row", sets: 1, goal: .reps(10), restSeconds: 15)
        let group = CustomSuperset(exerciseIDs: [a.id, b.id], rounds: 1, restSeconds: 15)
        var workout = CustomWorkout(name: "Circuit", items: [a, b], supersets: [group])
        workout.updateSuperset(group.id, rounds: 50)
        workout.clampItems()
        let restored = try JSONDecoder().decode(CustomWorkout.self, from: JSONEncoder().encode(workout))
        XCTAssertEqual(restored.supersets?.first?.rounds, 50)
        XCTAssertEqual(restored.plan.blocks.map { $0.sets.count }, [50, 50])
        XCTAssertEqual(restored.plan.totalSets, 100)
    }

    func testUnlimitedRoundsPreviewDoesNotShowFixedSetCount() {
        var block = PlannedBlock.straightSets("push-up", count: 10, target: .reps(8), recovery: .none)
        XCTAssertEqual(PlanText.sets(block), "10 × 8 reps")
        block.unlimitedRounds = true
        XCTAssertEqual(PlanText.sets(block), "8 reps a round")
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
