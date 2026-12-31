import XCTest
@testable import ArizonaFit

final class ProgramLevelTests: XCTestCase {
    let generator = ProgramGenerator()
    let benchmark = BenchmarkResult(date: Date(timeIntervalSinceReferenceDate: 0), pushUps: 20, plankSeconds: 70,
                                    squatsIn60: 35, runWalkMeters: 2100)

    func inputs(_ equipment: Set<Equipment>, goal: Int = 60) -> ProgramInputs {
        ProgramInputs(benchmark: benchmark, equipment: equipment, dailyGoalMinutes: goal, daysPerWeek: 4)
    }

    func testLevelsChainAndTitles() {
        XCTAssertEqual(ProgramLevel.foundations.next, .build)
        XCTAssertEqual(ProgramLevel.build.next, .peak)
        XCTAssertEqual(ProgramLevel.peak.next, .peak)
        for level in ProgramLevel.allCases {
            let program = generator.program(level, inputs([.dumbbells]))
            XCTAssertEqual(program.title, level.title)
            XCTAssertEqual(program.resolvedLevel, level)
            XCTAssertEqual(program.weeks.last?.sessions.last?.kind, .benchmark)
        }
    }

    func testBuildHasMoreVolumeThanFoundations() {
        func totalSets(_ level: ProgramLevel) -> Int {
            generator.program(level, inputs([.dumbbells])).weeks.flatMap(\.sessions)
                .filter { $0.kind == .strengthA }.map(\.plan.totalSets).reduce(0, +)
        }
        XCTAssertGreaterThan(totalSets(.build), totalSets(.foundations))
    }

    func testPeakLowersRepsOnWeightedLifts() {
        func gobletReps(_ level: ProgramLevel) -> Int? {
            let block = generator.program(level, inputs([.dumbbells])).weeks[0].sessions[0].plan.blocks
                .first { $0.exerciseID == "goblet-squat" }
            if case .reps(let reps) = block?.sets.first?.target { return reps }
            return nil
        }
        XCTAssertLessThan(gobletReps(.peak)!, gobletReps(.foundations)!)
    }

    func testCardioGetsHarderByLevel() {
        func firstRun(_ level: ProgramLevel) -> Int {
            let cardio = generator.program(level, inputs([])).weeks[0].sessions.first { $0.kind == .cardio }!
            let run = cardio.plan.blocks.first { $0.exerciseID == ExerciseLibrary.ID.easyRun }!
            if case .duration(let seconds) = run.sets[0].target { return seconds }
            return 0
        }
        XCTAssertLessThan(firstRun(.foundations), firstRun(.build))
    }

    func testPlanUsesIndividuallyListedEquipment() {
        let owned: Set<Equipment> = [.barbell, .barbellRack, .bench, .cableMachine, .legPress]
        let program = generator.program(.build, inputs(owned))
        let ids = Set(program.weeks.flatMap { $0.sessions.flatMap { $0.plan.blocks.map(\.exerciseID) } })
        XCTAssertTrue(ids.isSuperset(of: ["barbell-back-squat", "barbell-bench-press", "barbell-deadlift",
                                          "lat-pulldown", "leg-press", "seated-cable-row"]))
        for id in ids {
            XCTAssertTrue(ExerciseLibrary.bundled.exercise(id: id)?.isAvailable(with: owned) ?? false, id)
        }
    }

    func testOldProgramWithoutLevelDecodesAsFoundations() throws {
        var program = generator.foundations(inputs([]))
        program.level = nil
        let data = try JSONEncoder().encode(program)
        let decoded = try JSONDecoder().decode(Program.self, from: data)
        XCTAssertEqual(decoded.resolvedLevel, .foundations)
    }
}

final class WeakAreaTests: XCTestCase {
    let now = Date(timeIntervalSinceReferenceDate: 10_000_000)

    func workout(daysAgo: Double, sets: [LoggedSet]) -> CompletedWorkout {
        let date = now.addingTimeInterval(-daysAgo * 86_400)
        return CompletedWorkout(title: "W", summary: WorkoutSummary(startedAt: date, endedAt: date, activeSeconds: 1800,
                                                                    completedSets: sets.count, skippedSets: 0, volume: 0,
                                                                    endedEarly: false), log: sets)
    }

    func set(_ id: String, target: SetTarget, reps: Int? = nil, seconds: Int? = nil, skipped: Bool = false) -> LoggedSet {
        LoggedSet(position: WorkoutPosition(block: 0, set: 0), exerciseID: id, target: target,
                  result: skipped ? nil : SetResult(reps: reps, durationSeconds: seconds),
                  skipped: skipped, startedAt: now, endedAt: now)
    }

    func testBenchmarkDrivesRankingWithoutHistory() {
        let benchmark = BenchmarkResult(date: now, pushUps: 30, plankSeconds: 20, squatsIn60: 45, runWalkMeters: 2500)
        let ranked = WeakAreaAnalyzer().rank(benchmark: benchmark, workouts: [], now: now)
        XCTAssertEqual(ranked.first?.area, .coreEndurance)
        XCTAssertEqual(ranked.first?.level, 1)
    }

    func testRecentMissesPullAnAreaDown() {
        let benchmark = BenchmarkResult(date: now, pushUps: 20, plankSeconds: 70, squatsIn60: 35, runWalkMeters: 2100) // all 3
        let misses = workout(daysAgo: 2, sets: [
            set("push-up", target: .reps(12), reps: 8),
            set("push-up", target: .reps(12), skipped: true),
            set("goblet-squat", target: .reps(10), reps: 10),
        ])
        let old = workout(daysAgo: 30, sets: [set("plank", target: .duration(seconds: 60), seconds: 10)])
        let ranked = WeakAreaAnalyzer().rank(benchmark: benchmark, workouts: [misses, old], now: now)
        XCTAssertEqual(ranked.first?.area, .pushStrength)
        XCTAssertEqual(ranked.first?.missedSets, 2)
        XCTAssertEqual(ranked.first { $0.area == .coreEndurance }?.totalSets, 0) // outside window
    }

    func testMissedTargetRules() {
        XCTAssertTrue(WeakAreaAnalyzer.missedTarget(set("plank", target: .duration(seconds: 40), seconds: 30)))
        XCTAssertFalse(WeakAreaAnalyzer.missedTarget(set("plank", target: .duration(seconds: 40), seconds: 40)))
        XCTAssertFalse(WeakAreaAnalyzer.missedTarget(set("push-up", target: .maxReps, reps: 1)))
    }

    func testFocusPlansUseAvailableExercisesAndAreShort() {
        for equipment in [Set<Equipment>(), [.dumbbells]] {
            for area in FitnessArea.allCases {
                for level in 1...5 {
                    let plan = FocusSessions.plan(for: area, level: level, equipment: equipment)
                    XCTAssertLessThanOrEqual(WorkoutEstimate.seconds(for: plan), 16 * 60, "\(area) L\(level)")
                    for block in plan.blocks {
                        let exercise = ExerciseLibrary.bundled.exercise(id: block.exerciseID)
                        XCTAssertTrue(exercise?.isAvailable(with: equipment) ?? false, block.exerciseID)
                    }
                }
            }
        }
    }

    func testRetestSchedule() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(RetestSchedule.status(lastBenchmark: nil, now: start, calendar: calendar), .notTaken)
        XCTAssertEqual(RetestSchedule.status(lastBenchmark: start, now: start + 10 * 86_400, calendar: calendar), .upcoming(daysLeft: 18))
        XCTAssertEqual(RetestSchedule.status(lastBenchmark: start, now: start + 28 * 86_400, calendar: calendar), .due(daysOver: 0))
    }
}

final class ChallengeTests: XCTestCase {
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testCatalogShapes() {
        for challenge in ChallengeCatalog.all {
            XCTAssertEqual(challenge.days.count, 30)
            XCTAssertEqual(challenge.days.filter(\.isRest).map(\.number), [7, 14, 21, 28])
            XCTAssertNotNil(ExerciseLibrary.bundled.exercise(id: challenge.exerciseID), challenge.id)
        }
        XCTAssertEqual(ChallengeCatalog.plankLadder.day(1)?.target, .duration(seconds: 20))
        XCTAssertEqual(ChallengeCatalog.plankLadder.day(30)?.target, .duration(seconds: 136))
        XCTAssertEqual(ChallengeCatalog.pushUps100.day(30)?.target, .reps(22))   // 107 / 5 rounded up
        XCTAssertEqual(ChallengeCatalog.pushUps100.day(30)?.sets, 5)
        XCTAssertEqual(ChallengeCatalog.pushUps100.plan(for: ChallengeCatalog.pushUps100.day(1)!).totalSets, 5)
    }

    func done(_ day: Int, of id: String) -> CompletedWorkout {
        CompletedWorkout(title: "C", summary: WorkoutSummary(startedAt: start, endedAt: start, activeSeconds: 300,
                                                             completedSets: 1, skippedSets: 0, volume: 0, endedEarly: false),
                         log: [], challengeDay: ChallengeDayRef(challengeID: id, day: day))
    }

    func testProgressCatchUpAndBehind() {
        let enrollment = ChallengeEnrollment(challengeID: "plank-ladder", startedAt: start)
        let workouts = [done(1, of: "plank-ladder"), done(2, of: "plank-ladder"), done(1, of: "push-ups-100")]
        let progress = ChallengeProgress(challenge: ChallengeCatalog.plankLadder, enrollment: enrollment,
                                         workouts: workouts, now: start + 5 * 86_400, calendar: calendar)
        XCTAssertEqual(progress.calendarDay, 6)
        XCTAssertEqual(progress.completedDays, [1, 2])
        XCTAssertEqual(progress.nextDay?.number, 3)
        XCTAssertEqual(progress.daysBehind, 4)
        XCTAssertFalse(progress.isComplete)
        XCTAssertEqual(progress.fractionComplete, 2.0 / 26.0, accuracy: 0.0001)
    }

    func testRestDayAndCompletion() {
        let enrollment = ChallengeEnrollment(challengeID: "plank-ladder", startedAt: start)
        let restDay = ChallengeProgress(challenge: ChallengeCatalog.plankLadder, enrollment: enrollment,
                                        workouts: [], now: start + 6 * 86_400, calendar: calendar)
        XCTAssertTrue(restDay.isRestDayToday)

        let all = ChallengeCatalog.plankLadder.trainingDays.map { done($0.number, of: "plank-ladder") }
        let finished = ChallengeProgress(challenge: ChallengeCatalog.plankLadder, enrollment: enrollment,
                                         workouts: all, now: start + 90 * 86_400, calendar: calendar)
        XCTAssertTrue(finished.isComplete)
        XCTAssertEqual(finished.calendarDay, 30)
    }
}

final class MigrationTests: XCTestCase {
    /// JSON saved by the Phase 1 build (no challenges, no reminder, no challengeDay, no program level).
    func testPhase1SaveStillLoads() throws {
        let json = """
        {"benchmarks":[],"hasCompletedOnboarding":true,
         "profile":{"daysPerWeek":5,"equipment":["dumbbells"],"units":"metric"},
         "workouts":[{"id":"7C9E6679-7425-40DE-944B-E07FC1F90AE7","title":"Strength A",
           "summary":{"startedAt":"2026-12-10T14:00:00Z","endedAt":"2026-12-10T14:30:00Z","activeSeconds":1800,
                      "completedSets":10,"skippedSets":0,"volume":0,"endedEarly":false},"log":[]}]}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try decoder.decode(TrainingData.self, from: Data(json.utf8))
        XCTAssertTrue(data.hasCompletedOnboarding)
        XCTAssertEqual(data.profile.daysPerWeek, 5)
        XCTAssertEqual(data.profile.units, .metric)
        XCTAssertFalse(data.profile.reminder.isEnabled)
        XCTAssertEqual(data.workouts.count, 1)
        XCTAssertNil(data.workouts[0].challengeDay)
        XCTAssertTrue(data.challenges.isEmpty)
        XCTAssertNil(data.program)
    }
}

final class QuickLogTests: XCTestCase {
    let end = Date(timeIntervalSinceReferenceDate: 50_000_000)
    let library = ExerciseLibrary.bundled

    func testRepsLogBuildsWorkout() {
        let workout = QuickLog.workout(exercise: library.exercise(id: "push-up")!, sets: 1, reps: 20, seconds: nil,
                                       weight: nil, endingAt: end)
        XCTAssertEqual(workout.title, "20 Push-up")
        XCTAssertEqual(workout.log.count, 1)
        XCTAssertEqual(workout.log[0].result?.reps, 20)
        XCTAssertEqual(workout.summary.endedAt, end)
        XCTAssertEqual(workout.summary.activeSeconds, 60)   // 60 s floor
        XCTAssertNil(workout.programSessionID)
    }

    func testTimedAndWeightedSets() {
        let plank = QuickLog.workout(exercise: library.exercise(id: "plank")!, sets: 1, reps: nil, seconds: 90,
                                     weight: nil, endingAt: end)
        XCTAssertEqual(plank.title, "Plank 1:30")
        XCTAssertEqual(plank.log[0].result?.durationSeconds, 90)
        XCTAssertEqual(plank.minutes, 1.5)

        let goblet = QuickLog.workout(exercise: library.exercise(id: "goblet-squat")!, sets: 3, reps: 10, seconds: nil,
                                      weight: 30, endingAt: end)
        XCTAssertEqual(goblet.title, "3 × 10 Goblet squat")
        XCTAssertEqual(goblet.log.count, 3)
        XCTAssertEqual(goblet.summary.volume, 900)
        XCTAssertEqual(goblet.summary.activeSeconds, 30 * 3 + 60 * 2)
        XCTAssertTrue(goblet.log.allSatisfy { $0.result?.weight == 30 })
    }

    func testMatcherFindsSpokenNames() {
        XCTAssertEqual(ExerciseMatcher.matches("pushups").first?.id, "push-up")
        XCTAssertEqual(ExerciseMatcher.matches("Push ups").first?.id, "push-up")
        XCTAssertEqual(ExerciseMatcher.matches("squats").first?.id, "air-squat")
        XCTAssertEqual(ExerciseMatcher.matches("plank").first?.id, "plank")
        XCTAssertEqual(ExerciseMatcher.matches("jog").first?.id, "easy-run")
        XCTAssertEqual(ExerciseMatcher.matches("lunges").first?.id, "reverse-lunge")
        XCTAssertTrue(ExerciseMatcher.matches("goblet").contains { $0.id == "goblet-squat" })
        XCTAssertTrue(ExerciseMatcher.matches("").isEmpty)
    }
}

final class ReminderTextTests: XCTestCase {
    func testBodies() {
        let session = ProgramSession(kind: .strengthA, plan: WorkoutPlan(title: "A", blocks: []))
        XCTAssertEqual(ReminderText.body(nextSession: session, week: 2, streak: 4, goalMinutes: 30),
                       "Next up: Strength A · Week 2. Keep your 4-day streak going.")
        let retest = ProgramSession(kind: .benchmark, plan: WorkoutPlan(title: "B", blocks: []))
        XCTAssertEqual(ReminderText.body(nextSession: retest, week: 4, streak: 0, goalMinutes: 30), "Your re-test is up next.")
        XCTAssertEqual(ReminderText.body(nextSession: nil, week: nil, streak: 1, goalMinutes: 20), "Get your 20 minutes in today.")
    }
}

final class ProgressStatsTests: XCTestCase {
    let now = Date(timeIntervalSinceReferenceDate: 60_000_000)

    func external(daysAgo: Double, minutes: Double, meters: Double?, hr: Double?, run: Bool) -> ExternalWorkout {
        let start = now.addingTimeInterval(-daysAgo * 86_400)
        return ExternalWorkout(id: UUID(), activityName: run ? "Run" : "Cycle", symbol: "figure.run", sourceName: "Workout",
                               startDate: start, endDate: start.addingTimeInterval(minutes * 60),
                               durationSeconds: minutes * 60, distanceMeters: meters, activeCalories: nil,
                               averageHeartRate: hr, isRun: run)
    }

    func testZones() {
        XCTAssertEqual(HeartRateZones.maxHeartRate(age: 40), 180)
        XCTAssertEqual(HeartRateZones.zone(averageHeartRate: 100, maxHeartRate: 180), 1)
        XCTAssertEqual(HeartRateZones.zone(averageHeartRate: 130, maxHeartRate: 180), 3)
        XCTAssertEqual(HeartRateZones.zone(averageHeartRate: 170, maxHeartRate: 180), 5)
    }

    func testPacesAndZoneCounts() {
        let log = TrainingLog(workouts: [], external: [
            external(daysAgo: 10, minutes: 30, meters: 5000, hr: 150, run: true),   // 6:00 /km
            external(daysAgo: 3, minutes: 25, meters: 5000, hr: 160, run: true),    // 5:00 /km
            external(daysAgo: 2, minutes: 60, meters: 20000, hr: 120, run: false),  // ride, no pace
            external(daysAgo: 100, minutes: 30, meters: 5000, hr: 150, run: true),  // too old
        ])
        let stats = ProgressStats(log: log)
        XCTAssertEqual(stats.runPaces(days: 90, now: now).map(\.secondsPerKm), [360, 300])
        XCTAssertEqual(stats.zoneCounts(days: 28, now: now, maxHeartRate: 180), [4: 2, 2: 1])
        XCTAssertTrue(stats.zoneCounts(days: 28, now: now, maxHeartRate: nil).isEmpty)
        XCTAssertEqual(ProgressStats.pace(300, units: .metric), "5:00 /km")
        XCTAssertEqual(ProgressStats.pace(300, units: .imperial), "8:03 /mi")
    }

    func testSetsByPattern() {
        let set = { (id: String) in
            LoggedSet(position: WorkoutPosition(block: 0, set: 0), exerciseID: id, target: .reps(10),
                      result: SetResult(reps: 10), skipped: false, startedAt: self.now, endedAt: self.now)
        }
        let workout = CompletedWorkout(title: "W", summary: WorkoutSummary(startedAt: now, endedAt: now, activeSeconds: 600,
                                                                           completedSets: 3, skippedSets: 0, volume: 0, endedEarly: false),
                                       log: [set("push-up"), set("push-up"), set("goblet-squat")])
        let stats = ProgressStats(log: TrainingLog(workouts: [workout]))
        let result = stats.setsByPattern(days: 28, now: now)
        XCTAssertEqual(result.map(\.pattern), [.push, .squat])
        XCTAssertEqual(result.map(\.sets), [2, 1])
    }
}

final class LiveActivitySnapshotTests: XCTestCase {
    let t0 = Date(timeIntervalSinceReferenceDate: 70_000_000)

    func plan() -> WorkoutPlan {
        WorkoutPlan(title: "S", blocks: [
            .straightSets("push-up", count: 2, target: .reps(10), recovery: .rest(60)),
            .straightSets("easy-run", count: 2, target: .duration(seconds: 60), recovery: .walk(30)),
        ])
    }

    func testWorkingRestingAndPaused() {
        var engine = WorkoutEngine(plan: plan())
        XCTAssertNil(WorkoutActivitySnapshot(engine: engine, now: t0))
        engine.start(at: t0)
        let working = WorkoutActivitySnapshot(engine: engine, now: t0)!
        XCTAssertEqual(working.exerciseName, "Push-up")
        XCTAssertEqual(working.detail, "Set 1 of 2 · 10 reps")
        XCTAssertNil(working.timerEnd)
        XCTAssertEqual(working.setsTotal, 4)

        engine.completeSet(SetResult(reps: 10), at: t0 + 20)
        let resting = WorkoutActivitySnapshot(engine: engine, now: t0 + 30)!
        XCTAssertTrue(resting.isResting)
        XCTAssertEqual(resting.exerciseName, "Rest")
        XCTAssertEqual(resting.timerEnd, t0 + 80)
        XCTAssertEqual(resting.setsDone, 1)

        engine.pause(at: t0 + 40)
        let paused = WorkoutActivitySnapshot(engine: engine, now: t0 + 100)!
        XCTAssertTrue(paused.isPaused)
        XCTAssertNil(paused.timerEnd)
        XCTAssertEqual(paused.pausedRemaining, 40)
    }

    func testWalkRecoveryAndFinish() {
        var engine = WorkoutEngine(plan: plan())
        engine.start(at: t0)
        engine.skipExercise(at: t0)
        engine.tick(now: t0 + 60)   // run 1 done → walk
        let walk = WorkoutActivitySnapshot(engine: engine, now: t0 + 61)!
        XCTAssertEqual(walk.exerciseName, "Walk")
        XCTAssertEqual(walk.symbol, "figure.walk")
        engine.end(at: t0 + 70)
        XCTAssertNil(WorkoutActivitySnapshot(engine: engine, now: t0 + 70))
    }

    func testExtendingCardioKeepsItsCurrentSetAndZone() {
        var plan = WorkoutPlan(title: "Bike", blocks: [
            .straightSets("echo-airbike", count: 2, target: .duration(seconds: 60), recovery: .rest(0)),
        ])
        plan.blocks[0].heartRateTarget = .zone(2)
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: t0)
        engine.extendCurrentTimedSet(by: 60, at: t0 + 50)
        engine.tick(now: t0 + 60)
        XCTAssertTrue(engine.log.isEmpty)
        XCTAssertEqual(engine.remainingSeconds(at: t0 + 60), 60)
        let range = HeartRateRange(low: 110, high: 130)
        let fresh = HeartRateSample(date: t0 + 59, bpm: 120)
        let snapshot = WorkoutActivitySnapshot(engine: engine, now: t0 + 60, heartRate: fresh, targetRange: range)
        XCTAssertEqual(snapshot?.timerEnd, t0 + 120)
        XCTAssertEqual(snapshot?.targetZone, 2)
        XCTAssertEqual(snapshot?.zoneStatus, .inZone)
        XCTAssertNil(WorkoutActivitySnapshot(engine: engine, now: t0 + 80, heartRate: fresh, targetRange: range)?.zoneStatus)
        engine.tick(now: t0 + 120)
        XCTAssertEqual(engine.log.first?.result?.durationSeconds, 120)
        XCTAssertEqual(engine.remainingSeconds(at: t0 + 120), 60)
    }

    func testAddMinutesRequiresAnActiveTimedSet() {
        let plan = WorkoutPlan(title: "Hold", blocks: [
            PlannedBlock("plank", sets: [PlannedSet(.duration(seconds: 60))]),
        ])
        var engine = WorkoutEngine(plan: plan)
        XCTAssertFalse(engine.canExtendCurrentTimedSet)
        engine.start(at: t0)
        engine.pause(at: t0 + 10)
        engine.extendCurrentTimedSet(by: 60, at: t0 + 20)
        XCTAssertEqual(engine.remainingSeconds(at: t0 + 20), 50)
        engine.resume(at: t0 + 20)
        engine.extendCurrentTimedSet(by: 300, at: t0 + 30)
        XCTAssertEqual(engine.remainingSeconds(at: t0 + 30), 340)
        engine.tick(now: t0 + 370)
        XCTAssertEqual(engine.log.first?.result?.durationSeconds, 360)
        XCTAssertFalse(engine.canExtendCurrentTimedSet)
    }
}

final class TrainingMergeTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_800_000_000)

    func workout(_ minutesAfter: Double) -> CompletedWorkout {
        let date = t.addingTimeInterval(minutesAfter * 60)
        return CompletedWorkout(title: "W\(Int(minutesAfter))",
                                summary: WorkoutSummary(startedAt: date, endedAt: date, activeSeconds: 600,
                                                        completedSets: 1, skippedSets: 0, volume: 0, endedEarly: false),
                                log: [])
    }

    func testUnionsWorkoutsAndBenchmarksAndHonoursDeletes() {
        let shared = workout(0)
        let onPhone = workout(10)
        let onPad = workout(20)
        var phone = TrainingData()
        phone.workouts = [shared, onPhone]
        phone.benchmarks = [BenchmarkResult(date: t, pushUps: 10)]
        var pad = TrainingData()
        pad.hasCompletedOnboarding = true
        pad.workouts = [shared, onPad]
        pad.deletedWorkoutIDs = [onPhone.id]
        pad.benchmarks = [BenchmarkResult(date: t + 100, pushUps: 12)]

        let merged = TrainingMerge.merge(local: phone, remote: pad)
        XCTAssertTrue(merged.hasCompletedOnboarding)
        XCTAssertEqual(merged.workouts.map(\.id), [shared.id, onPad.id])
        XCTAssertEqual(merged.benchmarks.count, 2)
        XCTAssertEqual(merged.deletedWorkoutIDs, [onPhone.id])
    }

    func testNewerProfileProgramAndChallengesWin() {
        var local = TrainingData()
        local.profile.daysPerWeek = 3
        local.profileUpdatedAt = t
        local.programStartedAt = t + 50
        local.program = Program(title: "Local", weeks: [])
        local.challenges = [ChallengeEnrollment(challengeID: "plank-ladder", startedAt: t)]
        local.challengesUpdatedAt = t + 10

        var remote = TrainingData()
        remote.profile.daysPerWeek = 5
        remote.profileUpdatedAt = t + 1
        remote.programStartedAt = t
        remote.program = Program(title: "Remote", weeks: [])
        remote.challenges = []
        remote.challengesUpdatedAt = t + 20

        let merged = TrainingMerge.merge(local: local, remote: remote)
        XCTAssertEqual(merged.profile.daysPerWeek, 5)
        XCTAssertEqual(merged.program?.title, "Local")
        XCTAssertTrue(merged.challenges.isEmpty)
    }

    func testIdempotentAndOrderIndependentForWorkouts() {
        var a = TrainingData(); a.workouts = [workout(5), workout(1)]
        var b = TrainingData(); b.workouts = [workout(3)]
        let ab = TrainingMerge.merge(local: a, remote: b)
        XCTAssertEqual(TrainingMerge.merge(local: a, remote: ab), ab)
        XCTAssertEqual(ab.workouts.map(\.date), TrainingMerge.merge(local: b, remote: a).workouts.map(\.date))
        XCTAssertEqual(ab.workouts.map(\.date), ab.workouts.map(\.date).sorted())
    }

    func testRoundTripsThroughSyncEncoding() throws {
        var data = TrainingData()
        data.workouts = [workout(0)]
        data.deletedWorkoutIDs = [UUID()]
        data.profileUpdatedAt = t
        let encoded = try JSONFileStore<TrainingData>.encode(data)
        XCTAssertEqual(try JSONFileStore<TrainingData>.decode(encoded), data)
    }
}

final class WatchPayloadTests: XCTestCase {
    private func dataWithProgram() -> TrainingData {
        var data = TrainingData()
        let benchmark = BenchmarkResult(date: Date(timeIntervalSinceReferenceDate: 0), pushUps: 20, plankSeconds: 60,
                                        squatsIn60: 35, runWalkMeters: 2000)
        data.benchmarks = [benchmark]
        data.program = ProgramGenerator().program(.foundations, ProgramInputs(
            benchmark: benchmark, equipment: data.profile.equipment, dailyGoalMinutes: 30, daysPerWeek: 3))
        data.profile.units = .metric
        return data
    }

    func testContextOffersNextSessionAndQuickWorkouts() throws {
        let data = dataWithProgram()
        let context = WatchContext.make(from: data)
        let expected = try XCTUnwrap(TrainingLog(workouts: []).nextSession(in: XCTUnwrap(data.program)))
        XCTAssertEqual(context.next?.programSessionID, expected.session.id)
        XCTAssertEqual(context.next?.plan, expected.session.plan)
        XCTAssertFalse(context.quick.isEmpty)
        XCTAssertEqual(context.units, .metric)
    }

    func testContextRoundTripsThroughMessage() throws {
        let now = Date(timeIntervalSinceReferenceDate: 1000)
        var context = WatchContext.make(from: dataWithProgram(), now: now)
        let option = try XCTUnwrap(context.next)
        context.datedWorkouts = [.init(day: TrainingDay(now, calendar: .current), option: option)]
        context.fasting = WatchFastingSnapshot(revision: 7, isEnabled: true, startedAt: now,
                                               goalDate: now + 57_600, weeklyGoal: 4, completedThisWeek: 2,
                                               week: Calendar.current.dateInterval(of: .weekOfYear, for: now))
        XCTAssertEqual(WatchContext(message: try context.message()), context)
        XCTAssertNil(WatchContext(message: [:]))
    }

    func testWorkoutTransferRoundTrips() throws {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        let summary = WorkoutSummary(startedAt: start, endedAt: start + 600, activeSeconds: 540,
                                     completedSets: 6, skippedSets: 0, volume: 0, endedEarly: false)
        let workout = CompletedWorkout(programSessionID: UUID(), kind: .strengthA, title: "Strength A",
                                       summary: summary, log: [])
        XCTAssertEqual(WatchWorkoutTransfer.workout(from: try WatchWorkoutTransfer.message(for: workout)), workout)
    }
}

final class HouseholdTests: XCTestCase {
    func testStartsWithPrimaryActive() {
        let household = Household()
        XCTAssertEqual(household.members.count, 1)
        XCTAssertTrue(household.active.isPrimary)
        XCTAssertEqual(Household.fileName(for: household.primary), "training.json")
    }

    func testAddSwitchRemove() throws {
        var household = Household()
        let sam = try XCTUnwrap(household.add(name: "  Sam "))
        XCTAssertEqual(sam.name, "Sam")
        XCTAssertNil(household.add(name: "   "))
        household.activate(id: sam.id)
        XCTAssertEqual(household.active, sam)
        XCTAssertEqual(Household.fileName(for: sam), "training-\(sam.id.uuidString).json")

        XCTAssertNil(household.remove(id: household.primary.id), "primary can't be removed")
        XCTAssertEqual(household.remove(id: sam.id), sam)
        XCTAssertTrue(household.active.isPrimary, "falls back to primary")
    }

    func testMemberLimitAndRename() {
        var household = Household()
        for index in 1..<Household.maxMembers { XCTAssertNotNil(household.add(name: "P\(index)")) }
        XCTAssertFalse(household.canAdd)
        XCTAssertNil(household.add(name: "Extra"))
        household.rename(id: household.primary.id, to: "Dan")
        XCTAssertEqual(household.primary.name, "Dan")
    }

    func testPersistsAndLoads() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("household-\(UUID()).json")
        let file = JSONFileStore<Household>(url: url)
        var household = Household()
        let kid = try XCTUnwrap(household.add(name: "Kid"))
        household.activate(id: kid.id)
        try file.save(household)
        XCTAssertEqual(Household.load(from: file), household)
        try file.delete()
        XCTAssertEqual(Household.load(from: file).members.count, 1)
    }

    func testAPersonKeepsTheirIDFromTheFirstLaunch() throws {
        let file = JSONFileStore<Household>(url: FileManager.default.temporaryDirectory.appendingPathComponent("household-\(UUID()).json"))
        defer { try? file.delete() }
        var created = 0
        let first = Household.load(from: file) { _ in created += 1 }
        XCTAssertEqual(Household.load(from: file) { _ in created += 1 }, first)
        XCTAssertEqual(created, 1)
    }

    func testADamagedHouseholdFileIsLeftAlone() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("household-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let damaged = Data("not json".utf8)
        try damaged.write(to: url)
        _ = Household.load(from: JSONFileStore(url: url)) { _ in XCTFail("Not a new household") }
        XCTAssertEqual(try Data(contentsOf: url), damaged)
    }
}

final class CustomWorkoutTests: XCTestCase {
    private let library = ExerciseLibrary.bundled

    private func sample() throws -> CustomWorkout {
        let pushUp = try XCTUnwrap(library.exercise(id: "push-up"))
        let plank = try XCTUnwrap(library.exercise(id: "plank"))
        return CustomWorkout(name: " Lunch burner ", items: [CustomItem(exercise: pushUp), CustomItem(exercise: plank)])
    }

    func testDefaultsFromExercise() throws {
        let item = CustomItem(exercise: try XCTUnwrap(library.exercise(id: "plank")))
        XCTAssertEqual(item.sets, 3)
        XCTAssertEqual(item.goal, .seconds(30))
        let run = CustomItem(exercise: try XCTUnwrap(library.exercise(id: "easy-run")))
        XCTAssertEqual(run.sets, 1)
        XCTAssertEqual(run.goal, .seconds(600))
    }

    func testPlanHasAllSetsAndNoTrailingRest() throws {
        let workout = try sample()
        let plan = workout.plan
        XCTAssertEqual(plan.title, "Lunch burner")
        XCTAssertEqual(plan.id, workout.id)
        XCTAssertEqual(plan.totalSets, 6)
        XCTAssertEqual(plan.blocks[0].sets[0].target, .reps(10))
        XCTAssertEqual(plan.blocks[1].sets[0].target, .duration(seconds: 30))
        XCTAssertEqual(plan.blocks.last?.sets.last?.recovery.seconds, 0)
        XCTAssertGreaterThan(plan.blocks[0].sets.last?.recovery.seconds ?? 0, 0)
    }

    func testClampsValues() {
        let item = CustomItem(exerciseID: "push-up", sets: 50, goal: .reps(0), weight: -5, restSeconds: 9999).clamped
        XCTAssertEqual(item.sets, 10)
        XCTAssertEqual(item.goal, .reps(1))
        XCTAssertNil(item.weight)
        XCTAssertEqual(item.restSeconds, 600)
    }

    func testValidityAndRunsInEngine() throws {
        XCTAssertFalse(CustomWorkout(name: "  ", items: try sample().items).isValid)
        XCTAssertFalse(CustomWorkout(name: "Empty", items: []).isValid)
        var engine = WorkoutEngine(plan: try sample().plan)
        engine.start(at: Date(timeIntervalSinceReferenceDate: 0))
        XCTAssertEqual(engine.currentBlock?.exerciseID, "push-up")
    }

    func testMergeKeepsNewerEditAndHonorsDeletes() throws {
        var a = TrainingData(), b = TrainingData()
        var shared = try sample()
        shared.updatedAt = Date(timeIntervalSinceReferenceDate: 10)
        var edited = shared
        edited.name = "Renamed"
        edited.updatedAt = Date(timeIntervalSinceReferenceDate: 20)
        a.customWorkouts = [shared]
        b.customWorkouts = [edited, CustomWorkout(name: "Gone", items: [])]
        b.deletedCustomWorkoutIDs = []
        var merged = TrainingMerge.merge(local: a, remote: b)
        XCTAssertEqual(merged.customWorkouts.map(\.name), ["Gone", "Renamed"])

        a.deletedCustomWorkoutIDs = [b.customWorkouts[1].id]
        merged = TrainingMerge.merge(local: a, remote: b)
        XCTAssertEqual(merged.customWorkouts.map(\.name), ["Renamed"])
    }

    func testWatchContextIncludesCustomWorkouts() throws {
        var data = TrainingData()
        data.customWorkouts = [try sample()]
        let context = WatchContext.make(from: data)
        XCTAssertEqual(context.quick.first?.title, "Lunch burner")
    }
}

final class WatchTodayTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)

    func testContextCarriesTodayAndExercises() {
        let now = Date()
        var data = TrainingData()
        data.profile.equipment = []
        let summary = WorkoutSummary(startedAt: now.addingTimeInterval(-1200), endedAt: now, activeSeconds: 1200,
                                     completedSets: 5, skippedSets: 0, volume: 0, endedEarly: false)
        data.workouts = [CompletedWorkout(title: "Quick", summary: summary, log: [])]
        let context = WatchContext.make(from: data, goalMinutes: 40, now: now)
        XCTAssertEqual(context.today?.minutes ?? 0, 20, accuracy: 0.01)
        XCTAssertEqual(context.today?.goalMinutes, 40)
        XCTAssertEqual(context.today?.streak, 1)
        XCTAssertTrue(context.exerciseIDs.contains("push-up"))
        XCTAssertFalse(context.exerciseIDs.contains("goblet-squat"), "no dumbbells")
    }

    func testAddingWatchMinutes() {
        let day = Date(timeIntervalSinceReferenceDate: 86_400 * 100 + 3600 * 10)
        let today = WatchToday(day: day, minutes: 10, goalMinutes: 30, streak: 0)
        let same = today.adding(minutes: 15, now: day.addingTimeInterval(3600), calendar: calendar)
        XCTAssertEqual(same.minutes, 25)
        XCTAssertEqual(same.streak, 1)
        XCTAssertEqual(same.progress, 25.0 / 30.0, accuracy: 0.001)
        let nextDay = today.adding(minutes: 0, now: day.addingTimeInterval(86_400), calendar: calendar)
        XCTAssertEqual(nextDay.minutes, 0)
    }

    func testOldSavedContextStillDecodes() throws {
        let json = #"{"quick":[],"units":"metric"}"#.data(using: .utf8)!
        let context = try JSONFileStore<WatchContext>.decode(json)
        XCTAssertEqual(context.units, .metric)
        XCTAssertNil(context.today)
        XCTAssertNil(context.datedWorkouts)
        XCTAssertNil(context.fasting)
        XCTAssertTrue(context.exerciseIDs.isEmpty)
    }
}

final class DeskBreakScheduleTests: XCTestCase {
    func testOffMeansNoSlots() {
        XCTAssertTrue(DeskBreakSchedule.slots(for: DeskBreakSettings()).isEmpty)
    }

    func testWorkdaySlotsEvery90Minutes() {
        let settings = DeskBreakSettings(isEnabled: true, intervalMinutes: 90, startHour: 9, endHour: 17)
        let slots = DeskBreakSchedule.slots(for: settings)
        let monday = slots.filter { $0.weekday == 2 }.map { "\($0.hour):\($0.minute)" }
        XCTAssertEqual(monday, ["10:30", "12:0", "13:30", "15:0", "16:30"])
        XCTAssertEqual(Set(slots.map(\.weekday)), Set(2...6))
        XCTAssertEqual(slots.count, 25)
    }

    func testCapsSlotCount() {
        let settings = DeskBreakSettings(isEnabled: true, intervalMinutes: 15, startHour: 0, endHour: 24)
        XCTAssertEqual(DeskBreakSchedule.slots(for: settings).count, DeskBreakSchedule.maxSlots)
    }

    func testCappedSlotsCoverTheComingDaysFirst() {
        let settings = DeskBreakSettings(isEnabled: true, intervalMinutes: 30, startHour: 8, endHour: 18)
        // Thursday: 19 slots a day, so 50 slots cover Thu, Fri and part of Mon.
        let slots = DeskBreakSchedule.slots(for: settings, startingFrom: 5)
        XCTAssertEqual(slots.count, DeskBreakSchedule.maxSlots)
        XCTAssertEqual(slots.first?.weekday, 5)
        XCTAssertEqual(Set(slots.map(\.weekday)), [5, 6, 2])
    }

    func testSaturdayStartsWithMonday() {
        let settings = DeskBreakSettings(isEnabled: true, intervalMinutes: 120, startHour: 9, endHour: 17)
        XCTAssertEqual(DeskBreakSchedule.slots(for: settings, startingFrom: 7).first?.weekday, 2)
    }

    func testOldProfileDecodesWithDeskBreaksOff() throws {
        let profile = try JSONFileStore<TrainingProfile>.decode(#"{"daysPerWeek":3}"#.data(using: .utf8)!)
        XCTAssertFalse(profile.deskBreaks.isEnabled)
        XCTAssertEqual(profile.daysPerWeek, 3)
    }
}

final class CustomSupersetTests: XCTestCase {
    func testLinkedItemsShareAGroup() {
        var items = ["push-up", "db-row", "air-squat", "plank", "glute-bridge"].map {
            CustomItem(exerciseID: $0, sets: 3, goal: .reps(10), restSeconds: 60)
        }
        items[0].supersetWithNext = true          // push-up + row
        items[2].supersetWithNext = true          // squat + plank + bridge
        items[3].supersetWithNext = true
        let workout = CustomWorkout(name: "SS", items: items)
        XCTAssertEqual(workout.supersetGroups, [1, 1, 2, 2, 2])
        let plan = workout.plan
        XCTAssertEqual(plan.blocks.map(\.supersetGroup), [1, 1, 2, 2, 2])
        XCTAssertEqual(Array(plan.setOrder.prefix(3)).map(\.block), [0, 1, 0])
    }

    func testLastItemLinkIsIgnoredAndOldItemsDecode() throws {
        var item = CustomItem(exerciseID: "plank", sets: 1, goal: .seconds(30), restSeconds: 0)
        item.supersetWithNext = true
        XCTAssertEqual(CustomWorkout(name: "One", items: [item]).supersetGroups, [nil])
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","exerciseID":"plank","sets":2,"goal":{"seconds":{"_0":30}},"restSeconds":30}"#
        let decoded = try JSONFileStore<CustomItem>.decode(json.data(using: .utf8)!)
        XCTAssertFalse(decoded.isSupersetWithNext)
    }
}

final class WatchWidgetSnapshotTests: XCTestCase {
    func testRoundTripsThroughDefaults() throws {
        let suite = "WidgetSnapshotTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let day = Calendar.current.startOfDay(for: Date())
        let snapshot = WatchWidgetSnapshot(today: WatchToday(day: day, minutes: 12, goalMinutes: 30, streak: 3),
                                           nextTitle: "Strength B")
        snapshot.save(to: defaults)
        XCTAssertEqual(WatchWidgetSnapshot.load(from: defaults), snapshot)
    }

    func testNewDayResetsMinutesKeepsStreak() {
        let calendar = Calendar(identifier: .gregorian)
        let day = Date(timeIntervalSinceReferenceDate: 86_400 * 200)
        let snapshot = WatchWidgetSnapshot(today: WatchToday(day: day, minutes: 25, goalMinutes: 30, streak: 4), nextTitle: nil)
        XCTAssertEqual(snapshot.resolved(now: day + 3600, calendar: calendar), snapshot)
        let tomorrow = snapshot.resolved(now: day + 86_400 + 3600, calendar: calendar)
        XCTAssertEqual(tomorrow.today?.minutes, 0)
        XCTAssertEqual(tomorrow.today?.streak, 4)
    }
}

final class SittingChallengeTests: XCTestCase {
    func testSittingChallengesBuildRoutinesFromKnownExercises() {
        let library = ExerciseLibrary.bundled
        for challenge in [ChallengeCatalog.pelvicTiltFix, ChallengeCatalog.postureReset, ChallengeCatalog.hipMobility, ChallengeCatalog.deskBreaks] {
            XCTAssertEqual(challenge.days.count, 30)
            XCTAssertFalse(challenge.helps.isEmpty, challenge.id)
            XCTAssertNotNil(library.exercise(id: challenge.exerciseID), challenge.id)
            for day in challenge.trainingDays {
                let plan = challenge.plan(for: day)
                XCTAssertGreaterThan(plan.blocks.count, 1, "\(challenge.id) day \(day.number)")
                XCTAssertTrue(plan.blocks.allSatisfy { library.exercise(id: $0.exerciseID) != nil }, challenge.id)
                XCTAssertLessThanOrEqual(WorkoutEstimate.seconds(for: plan) / 60, 16, challenge.id)
            }
        }
    }

    func testRoutinesProgressWeekByWeek() throws {
        let challenge = ChallengeCatalog.pelvicTiltFix
        let first = challenge.plan(for: try XCTUnwrap(challenge.day(1)))
        let last = challenge.plan(for: try XCTUnwrap(challenge.day(29)))
        XCTAssertGreaterThan(WorkoutEstimate.seconds(for: last), WorkoutEstimate.seconds(for: first))
        XCTAssertTrue(last.blocks.contains { $0.exerciseID == "glute-bridge-march" })
        XCTAssertTrue(ChallengeCatalog.all.allSatisfy { !$0.helps.isEmpty })
        XCTAssertEqual(Set(ChallengeCatalog.all.map(\.id)).count, ChallengeCatalog.all.count)
    }
}

final class HeartRateTests: XCTestCase {
    func testWatchHeartRatePreservesMeasurementTimeAndAcceptsOlderMessages() {
        let receivedAt = Date(timeIntervalSinceReferenceDate: 100)
        let measured = HeartRateSample(date: receivedAt - 30, bpm: 120)
        XCTAssertEqual(HeartRateRelay.sample(from: HeartRateRelay.message(for: measured), receivedAt: receivedAt), measured)
        XCTAssertEqual(HeartRateRelay.sample(from: [HeartRateRelay.bpmKey: 120.0], receivedAt: receivedAt),
                       HeartRateSample(date: receivedAt, bpm: 120))
        XCTAssertNil(HeartRateRelay.sample(from: [:], receivedAt: receivedAt))
    }

    func testParsesUInt8AndUInt16Measurements() {
        XCTAssertEqual(HeartRateMeasurement.bpm(from: [0x00, 72]), 72)
        XCTAssertEqual(HeartRateMeasurement.bpm(from: [0x01, 0x2C, 0x01]), 300)
        XCTAssertEqual(HeartRateMeasurement.bpm(from: [0x16, 150, 0x00, 0x00]), 150)   // with RR intervals
        XCTAssertNil(HeartRateMeasurement.bpm(from: []))
        XCTAssertNil(HeartRateMeasurement.bpm(from: [0x01, 0x2C]))
    }

    func testStatsIgnoreGlitches() throws {
        let t = Date(timeIntervalSinceReferenceDate: 0)
        let stats = try XCTUnwrap(HeartRateStats(samples: [
            HeartRateSample(date: t, bpm: 100), HeartRateSample(date: t + 5, bpm: 140),
            HeartRateSample(date: t + 10, bpm: 0), HeartRateSample(date: t + 15, bpm: 255),
        ]))
        XCTAssertEqual(stats.average, 120)
        XCTAssertEqual(stats.max, 140)
        XCTAssertEqual(stats.min, 100)
        XCTAssertNil(HeartRateStats(samples: []))
    }

    func testRecorderThrottles() {
        let t = Date(timeIntervalSinceReferenceDate: 0)
        var recorder = HeartRateRecorder()
        recorder.add(100, at: t)
        recorder.add(101, at: t + 1)
        recorder.add(102, at: t + 2)
        recorder.add(5, at: t + 10)
        XCTAssertEqual(recorder.samples.map(\.bpm), [100, 102])
        XCTAssertEqual(recorder.stats?.average, 101)
    }

    func testOldWorkoutsDecodeWithoutHeartRate() throws {
        let summary = WorkoutSummary(startedAt: Date(timeIntervalSinceReferenceDate: 0), endedAt: Date(timeIntervalSinceReferenceDate: 60),
                                     activeSeconds: 60, completedSets: 1, skippedSets: 0, volume: 0, endedEarly: false)
        var workout = CompletedWorkout(title: "T", summary: summary, log: [])
        let data = try JSONFileStore<CompletedWorkout>.encode(workout)
        XCTAssertNil(try JSONFileStore<CompletedWorkout>.decode(data).heartRate)
        workout.heartRate = HeartRateStats(average: 120, max: 150, min: 90)
        XCTAssertEqual(try JSONFileStore<CompletedWorkout>.decode(JSONFileStore<CompletedWorkout>.encode(workout)), workout)
    }
}
