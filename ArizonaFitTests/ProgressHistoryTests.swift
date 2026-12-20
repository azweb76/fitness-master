import XCTest
@testable import ArizonaFit

final class ProgressHistoryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    // Monday, January 5, 2026.
    private let monday = Date(timeIntervalSince1970: 1_767_571_200)

    private func workout(_ date: Date, title: String = "Garage, strength", reps: Int = 5,
                         minutes: Int = 20, partial: Bool = false) -> CompletedWorkout {
        let set = LoggedSet(position: WorkoutPosition(block: 0, set: 0), exerciseID: "goblet-squat",
                            target: .reps(10), result: SetResult(reps: reps, weight: 20), skipped: false,
                            startedAt: date, endedAt: date + 30)
        return CompletedWorkout(kind: .strengthA, title: title,
                                summary: WorkoutSummary(startedAt: date, endedAt: date + Double(minutes * 60),
                                                        activeSeconds: minutes * 60, completedSets: 1, skippedSets: 0,
                                                        volume: Double(reps * 20), endedEarly: partial),
                                log: [set])
    }

    private func healthWorkout(_ date: Date, minutes: Int = 15) -> ExternalWorkout {
        ExternalWorkout(id: UUID(), activityName: "Walking", symbol: "figure.walk", sourceName: "Workout",
                        startDate: date, endDate: date + Double(minutes * 60),
                        durationSeconds: Double(minutes * 60), distanceMeters: 1000, activeCalories: nil)
    }

    func testWeeklyFiguresUseRealRecordsAndCalendarBoundaries() {
        var data = TrainingData()
        data.profile.daysPerWeek = 4
        data.workouts = [workout(monday - 1), workout(monday + 900, reps: 7),
                         workout(monday + 86_400, reps: 8), workout(monday + 4 * 86_400)]
        let now = monday + 2 * 86_400
        let progress = WeeklyProgress(data: data, external: [healthWorkout(monday + 1)],
                                      dailyGoalMinutes: 30, now: now, calendar: calendar)
        XCTAssertEqual(progress.report?.workouts, 3)
        XCTAssertEqual(progress.report?.workoutDays, 2)
        XCTAssertEqual(progress.report?.minutes, 55)
        XCTAssertEqual(progress.goalDays, 1)
        XCTAssertEqual(progress.targetDays, 4)
        XCTAssertEqual(progress.targetMinutes, 120)
        XCTAssertEqual(progress.report?.records.count, 1)
        XCTAssertEqual(progress.strength?.exerciseID, "goblet-squat")
        XCTAssertNil(progress.balanceFocus)
    }

    func testSparseProgressShowsTotalsWithoutTrendOrFirstResultAsRecord() {
        var data = TrainingData()
        let empty = WeeklyProgress(data: data, external: [], dailyGoalMinutes: 30,
                                  now: monday + 1, calendar: calendar)
        XCTAssertNil(empty.report)
        XCTAssertEqual(empty.goalDays, 0)
        data.workouts = [workout(monday, reps: 3), workout(monday + 86_400, reps: 3)]
        let sparse = WeeklyProgress(data: data, external: [], dailyGoalMinutes: 30,
                                   now: monday + 2 * 86_400, calendar: calendar)
        XCTAssertEqual(sparse.report?.workoutDays, 2)
        XCTAssertTrue(sparse.report?.records.isEmpty == true)
        XCTAssertNil(sparse.strength)
        XCTAssertNil(sparse.balanceFocus)
    }

    func testHistoryCombinesFiltersAndExportsOnlyMatchingRows() throws {
        let first = workout(monday, reps: 4)
        let record = workout(monday + 86_399, reps: 7, partial: true)
        let later = workout(monday + 86_400, title: "Tuesday training", reps: 8, partial: true)
        let walk = healthWorkout(monday + 100)
        let index = TrainingHistory(log: TrainingLog(workouts: [later, record, first], external: [walk]))
        XCTAssertEqual(index.rows.map(\.id), [later.id, record.id, walk.id, first.id])
        let filters = TrainingHistory.Filters(query: "Garáge squat", start: monday, end: monday,
                                              activity: "Strength A", source: .arizonaFit, equipment: .dumbbells,
                                              completion: .partial, recordsOnly: true)
        let result = index.matching(filters, calendar: calendar)
        XCTAssertEqual(result.map(\.id), [record.id])
        let csv = DataExport.historyCSV(result)
        XCTAssertTrue(csv.contains(record.id.uuidString))
        XCTAssertTrue(csv.contains("\"Garage, strength\""))
        XCTAssertFalse(csv.contains(first.id.uuidString))
        XCTAssertFalse(csv.contains(walk.id.uuidString))
        let appleHealth = index.matching(.init(query: "WALK", source: .health("Workout"), completion: .unclassified))
        XCTAssertEqual(appleHealth.map(\.id), [walk.id])
        XCTAssertTrue(DataExport.historyCSV(appleHealth).contains("Walking,Walking,Workout,15,,1000"))
        XCTAssertEqual(index.rows.last?.isRecord, false)
    }

    func testGeneratedHistoryKeepsOldestWorkoutsSearchable() throws {
        let start = Date(timeIntervalSince1970: 1_500_000_000)
        let oldest = workout(start, title: "First garage session")
        let appWorkouts = [oldest] + (1..<2_200).map { day in
            workout(start + Double(day) * 86_400, title: "Training session \(day)", reps: 5 + day % 4)
        }
        let imports = (0..<2_200).map { healthWorkout(start + Double($0) * 86_400 + 600) }
        let clock = ContinuousClock()
        let indexStart = clock.now
        let index = TrainingHistory(log: TrainingLog(workouts: appWorkouts, external: imports))
        let indexElapsed = clock.now - indexStart
        XCTAssertEqual(index.rows.count, 4_400)
        let searchStart = clock.now
        for term in ["first garage", "first session", "goblet first", "first squat"] {
            XCTAssertEqual(index.matching(.init(query: term)).map(\.id), [oldest.id])
        }
        let searchElapsed = clock.now - searchStart
        print("Indexed 4,400 workouts in \(indexElapsed); four full-history searches in \(searchElapsed)")
        XCTAssertLessThan(indexElapsed, .seconds(3))
        XCTAssertLessThan(searchElapsed, .seconds(1))
        let recent = try XCTUnwrap(RecentWorkout(oldest))
        XCTAssertTrue(recent.reconstructed)
        XCTAssertEqual(recent.replay.plan.blocks.first?.exerciseID, "goblet-squat")
    }
}
