import XCTest
@testable import ArizonaFit

final class TrainingLogTests: XCTestCase {
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Phoenix")!
        calendar.firstWeekday = 1
        return calendar
    }()

    func day(_ day: Int, hour: Int = 7) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    func workout(on date: Date, minutes: Int, sessionID: UUID? = nil, log: [LoggedSet] = []) -> CompletedWorkout {
        CompletedWorkout(programSessionID: sessionID, kind: nil, title: "W",
                         summary: WorkoutSummary(startedAt: date, endedAt: date.addingTimeInterval(TimeInterval(minutes * 60)),
                                                 activeSeconds: minutes * 60, completedSets: 1, skippedSets: 0, volume: 0, endedEarly: false),
                         log: log)
    }

    func testMinutesAddUpPerDayAndGoal() {
        let log = TrainingLog(workouts: [workout(on: day(10), minutes: 20), workout(on: day(10, hour: 18), minutes: 15),
                                         workout(on: day(11), minutes: 10)], calendar: calendar)
        XCTAssertEqual(log.minutes(on: day(10, hour: 23)), 35)
        XCTAssertTrue(log.goalMet(on: day(10), goalMinutes: 30))
        XCTAssertFalse(log.goalMet(on: day(11), goalMinutes: 30))
        XCTAssertEqual(log.goalDays(goalMinutes: 30).count, 1)
    }

    func testStreakAllowsOneRestDay() {
        // Workout days: 1, 3, 4, 6 (one rest day between) → streak 4 while alive.
        let log = TrainingLog(workouts: [1, 3, 4, 6].map { workout(on: day($0), minutes: 30) }, calendar: calendar)
        XCTAssertEqual(log.streak(now: day(6, hour: 20)), 4)
        XCTAssertEqual(log.streak(now: day(8)), 4)   // rest day 7, still alive on 8
        // Days 7 and 8 missed: the week of the 1st had 3 workout days, so its shield covers day 8.
        XCTAssertEqual(log.streak(now: day(9)), 4)
        XCTAssertEqual(log.streak(now: day(10)), 0)  // day 9 missed too, no shield left
    }

    func testStreakBreaksOnTwoMissedDays() {
        let log = TrainingLog(workouts: [1, 2, 5, 6].map { workout(on: day($0), minutes: 30) }, calendar: calendar)
        XCTAssertEqual(log.streak(now: day(6)), 2)
        XCTAssertEqual(TrainingLog(workouts: [], calendar: calendar).streak(now: day(6)), 0)
    }

    func testShortWorkoutsCountTowardStreakButNotGoalDays() {
        let log = TrainingLog(workouts: [workout(on: day(5), minutes: 30), workout(on: day(6), minutes: 5)], calendar: calendar)
        XCTAssertEqual(log.streak(now: day(6)), 2)
        XCTAssertEqual(log.goalDaysThisMonth(goalMinutes: 30, now: day(6)), 1)
    }

    func testWeeklyMinutes() {
        // Dec 2026: Sun 6th, Sun 13th start weeks.
        let log = TrainingLog(workouts: [workout(on: day(7), minutes: 30), workout(on: day(9), minutes: 20),
                                         workout(on: day(14), minutes: 40)], calendar: calendar)
        let weeks = log.weeklyMinutes(weeks: 3, now: day(15))
        XCTAssertEqual(weeks.map(\.minutes), [0, 50, 40])
        XCTAssertEqual(weeks.last?.weekStart, calendar.startOfDay(for: day(13)))
    }

    func external(on date: Date, minutes: Int) -> ExternalWorkout {
        ExternalWorkout(id: UUID(), activityName: "Run", symbol: "figure.run", sourceName: "Workout",
                        startDate: date, endDate: date.addingTimeInterval(TimeInterval(minutes * 60)),
                        durationSeconds: TimeInterval(minutes * 60), distanceMeters: 3000, activeCalories: 250)
    }

    func testWorkoutAppWorkoutsCountTowardGoalStreakAndWeeks() {
        let log = TrainingLog(workouts: [workout(on: day(7), minutes: 30)],
                              external: [external(on: day(8), minutes: 35), external(on: day(9), minutes: 10),
                                         external(on: day(9, hour: 18), minutes: 20)],
                              calendar: calendar)
        XCTAssertEqual(log.minutes(on: day(9)), 30)
        XCTAssertEqual(log.workoutCount(on: day(9)), 2)
        XCTAssertEqual(log.goalDays(goalMinutes: 30).count, 3)
        XCTAssertEqual(log.streak(now: day(9)), 3)
        XCTAssertEqual(log.weeklyMinutes(weeks: 1, now: day(9)).first?.minutes, 95)
    }

    /// A streak built only from Workout-app workouts across past days, including short ones.
    func testStreakFromHealthWorkoutsOnlyAcrossPastDays() {
        let log = TrainingLog(workouts: [],
                              external: [external(on: day(1), minutes: 12), external(on: day(2), minutes: 45),
                                         external(on: day(4), minutes: 20), external(on: day(5), minutes: 8),
                                         external(on: day(6, hour: 6), minutes: 25)],
                              calendar: calendar)
        XCTAssertEqual(log.streak(now: day(6, hour: 21)), 5)
        XCTAssertEqual(log.streak(now: day(7)), 5)
        XCTAssertEqual(log.goalDays(goalMinutes: 30).count, 1)
    }

    func testHistoryMergesNewestFirstButRecordsUseAppWorkoutsOnly() {
        let app = workout(on: day(7), minutes: 30)
        let other = external(on: day(8), minutes: 35)
        let log = TrainingLog(workouts: [app], external: [other], calendar: calendar)
        XCTAssertEqual(log.history.map(\.id), [other.id, app.id])
        XCTAssertTrue(log.personalRecords().isEmpty)
        XCTAssertTrue(log.completedSessionIDs.isEmpty)
    }

    func testNextSessionWalksProgramInOrder() {
        let program = ProgramGenerator().foundations(ProgramInputs(
            benchmark: BenchmarkResult(date: day(1), pushUps: 10, plankSeconds: 40, squatsIn60: 25, runWalkMeters: 1800),
            equipment: [], dailyGoalMinutes: 30, daysPerWeek: 3))
        let first = program.weeks[0].sessions[0]
        var log = TrainingLog(workouts: [], calendar: calendar)
        XCTAssertEqual(log.nextSession(in: program)?.session.id, first.id)
        XCTAssertEqual(log.progress(in: program).done, 0)

        let doneIDs = program.weeks[0].sessions.map(\.id)
        log = TrainingLog(workouts: doneIDs.map { workout(on: day(2), minutes: 30, sessionID: $0) }, calendar: calendar)
        XCTAssertEqual(log.nextSession(in: program)?.week, 2)
        XCTAssertEqual(log.progress(in: program).done, 3)

        let all = program.weeks.flatMap { $0.sessions.map(\.id) }
        log = TrainingLog(workouts: all.map { workout(on: day(2), minutes: 30, sessionID: $0) }, calendar: calendar)
        XCTAssertNil(log.nextSession(in: program))
    }

    func testPersonalRecordsAndLastSets() {
        func set(_ id: String, reps: Int? = nil, weight: Double? = nil, seconds: Int? = nil) -> LoggedSet {
            LoggedSet(position: WorkoutPosition(block: 0, set: 0), exerciseID: id, target: .reps(10),
                      result: SetResult(reps: reps, durationSeconds: seconds, weight: weight), skipped: false,
                      startedAt: day(1), endedAt: day(1))
        }
        let log = TrainingLog(workouts: [
            workout(on: day(1), minutes: 30, log: [set("goblet-squat", reps: 10, weight: 25), set("plank", seconds: 40)]),
            workout(on: day(3), minutes: 30, log: [set("goblet-squat", reps: 8, weight: 30)]),
        ], calendar: calendar)
        let squat = log.personalRecords().first { $0.exerciseID == "goblet-squat" }
        XCTAssertEqual(squat?.bestReps, 10)
        XCTAssertEqual(squat?.bestWeight, 30)
        XCTAssertEqual(squat?.date, day(3))
        XCTAssertEqual(log.lastSets(of: "goblet-squat").first?.result?.weight, 30)
        XCTAssertEqual(log.lastSets(of: "plank").first?.result?.durationSeconds, 40)
        XCTAssertTrue(log.lastSets(of: "db-row").isEmpty)
    }
}

final class PersistenceTests: XCTestCase {
    func testTrainingDataRoundTripsThroughFile() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("training.json")
        let store = JSONFileStore<TrainingData>(url: url)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        XCTAssertNil(try store.load())

        var data = TrainingData()
        data.hasCompletedOnboarding = true
        data.profile = TrainingProfile(equipment: [.dumbbells], daysPerWeek: 5, units: .metric)
        let benchmark = BenchmarkResult(date: Date(timeIntervalSince1970: 1_800_000_000), pushUps: 12, plankSeconds: 45,
                                        squatsIn60: 30, runWalkMeters: 2000, restingHeartRate: 62)
        data.benchmarks = [benchmark]
        data.program = ProgramGenerator().foundations(ProgramInputs(benchmark: benchmark, equipment: [.dumbbells],
                                                                    dailyGoalMinutes: 30))
        data.programStartedAt = benchmark.date
        try store.save(data)

        XCTAssertEqual(try store.load(), data)
        try store.delete()
        XCTAssertNil(try store.load())
    }

    func testUnitConversion() {
        XCTAssertEqual(UnitSystem.imperial.displayDistance(meters: 1609.344), 1, accuracy: 0.0001)
        XCTAssertEqual(UnitSystem.metric.meters(fromDisplay: 2.4), 2400, accuracy: 0.0001)
        XCTAssertEqual(UnitSystem.metric.weightIncrement, 2.5)
    }

    func testQuickWorkoutsUseAvailableExercises() {
        for equipment in [Set<Equipment>(), [.dumbbells]] {
            for plan in QuickWorkouts.all(equipment: equipment) {
                for block in plan.blocks {
                    let exercise = ExerciseLibrary.bundled.exercise(id: block.exerciseID)
                    XCTAssertNotNil(exercise, block.exerciseID)
                    XCTAssertTrue(exercise?.isAvailable(with: equipment) ?? false, block.exerciseID)
                }
            }
        }
    }
}
