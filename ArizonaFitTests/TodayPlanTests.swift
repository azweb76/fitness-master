import XCTest
@testable import ArizonaFit

final class TodayPlanTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var benchmark: BenchmarkResult {
        BenchmarkResult(date: now, pushUps: 8, plankSeconds: 30, squatsIn60: 15, runWalkMeters: 1500)
    }

    func testPrimaryActionDistinguishesSetupMissingProgramAndFinishedBlock() {
        var data = TrainingData()
        XCTAssertEqual(TodayPlan(data: data).action, .benchmark)

        data.benchmarks = [benchmark]
        XCTAssertEqual(TodayPlan(data: data).action, .buildPlan)

        data.program = Program(title: "Block", weeks: [], level: .foundations)
        XCTAssertEqual(TodayPlan(data: data).action, .nextBlock(.build))
    }

    func testNextCardShowsRemainingPrescriptionAfterAPartialWorkout() throws {
        let plan = WorkoutPlan(title: "Walk", blocks: [
            .straightSets(ExerciseLibrary.ID.briskWalk, count: 2, target: .duration(seconds: 450), recovery: .none)
        ])
        let session = ProgramSession(kind: .cardio, plan: plan)
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: now)
        engine.tick(now: now + 450)
        engine.end(at: now + 450)
        let record = CompletedWorkout(programSessionID: session.id, kind: session.kind, title: plan.title,
                                      summary: try XCTUnwrap(engine.summary), log: engine.log,
                                      programCredit: ProgramWorkoutTargets(plan: plan).credit(for: engine))
        var data = TrainingData()
        data.benchmarks = [benchmark]
        data.program = Program(title: "Block", weeks: [ProgramWeek(number: 1, isDeload: false, sessions: [session])])
        data.workouts = [record]

        guard case .session(let next, let week, let weeks, let remaining, let partial) = TodayPlan(data: data).action else {
            return XCTFail("Expected scheduled workout")
        }
        XCTAssertEqual(next.id, session.id)
        XCTAssertEqual(week, 1)
        XCTAssertEqual(weeks, 1)
        XCTAssertTrue(partial)
        XCTAssertEqual(remaining.totalSets, 1)
        XCTAssertTrue(OutdoorCardio.isOutdoor(remaining))
    }

    func testScheduledRetestStaysThePrimaryAction() throws {
        var data = TrainingData()
        data.benchmarks = [benchmark]
        let session = ProgramSession(kind: .benchmark, plan: FitnessBenchmark.plan())
        data.program = Program(title: "Block", weeks: [ProgramWeek(number: 1, isDeload: false, sessions: [session])])
        guard case .session(let next, _, _, _, let partial) = TodayPlan(data: data).action else {
            return XCTFail("Expected scheduled re-test")
        }
        XCTAssertEqual(next.kind, .benchmark)
        XCTAssertFalse(partial)
    }

    func testWeeklyProgressCountsUniqueLocalDaysIncludingImportedWorkouts() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        calendar.firstWeekday = 2
        let week = try XCTUnwrap(calendar.dateInterval(of: .weekOfYear, for: now))
        let monday = week.start + 3600
        let tuesday = week.start + 25 * 3600
        let exercise = try XCTUnwrap(ExerciseLibrary.bundled.exercise(id: ExerciseLibrary.ID.pushUp))
        let own = QuickLog.workout(exercise: exercise, sets: 1, reps: 5, seconds: nil, weight: nil, endingAt: monday)
        func imported(at date: Date) -> ExternalWorkout {
            ExternalWorkout(id: UUID(), activityName: "Walk", symbol: "figure.walk", sourceName: "Workout",
                            startDate: date, endDate: date + 900, durationSeconds: 900,
                            distanceMeters: nil, activeCalories: nil)
        }
        let log = TrainingLog(workouts: [own], external: [imported(at: monday), imported(at: tuesday),
                                                       imported(at: week.start - 100), imported(at: tuesday + 86_400)],
                              calendar: calendar)
        XCTAssertEqual(TodayWeekProgress(log: log, now: tuesday + 3600, goal: 4).days, 2)
        XCTAssertEqual(TodayWeekProgress(log: log, now: tuesday + 3600, goal: 4).goal, 4)
    }
}
