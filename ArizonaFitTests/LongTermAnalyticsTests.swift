import XCTest
@testable import ArizonaFit

final class LongTermAnalyticsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "America/Phoenix")!
        return calendar
    }

    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 1, day: 6, hour: 12))!
    }

    func testPeriodsUseCalendarBucketsAndExcludeUpperBoundary() {
        let log = TrainingLog(workouts: [], calendar: calendar)
        for (period, expected) in [(AnalyticsPeriod.fourWeeks, 4), (.twelveWeeks, 12), (.sixMonths, 6), (.year, 12)] {
            let result = LongTermAnalytics(period: period, log: log, benchmarks: [], units: .metric, now: now)
            XCTAssertEqual(result.buckets.count, expected)
            XCTAssertEqual(result.buckets.first?.start, result.range.lowerBound)
            XCTAssertTrue(result.range.contains(result.range.lowerBound))
            XCTAssertFalse(result.range.contains(now))
        }
        let old = calendar.date(from: DateComponents(year: 2022, month: 9, day: 14))!
        let result = LongTermAnalytics(period: .allTime, log: log,
                                       benchmarks: [BenchmarkResult(date: old, plankSeconds: 20)],
                                       units: .metric, now: now)
        XCTAssertEqual(result.bucketComponent, .year)
        XCTAssertEqual(result.buckets.count, 5)
    }

    func testWeekStartsStayAtLocalMidnightAcrossDaylightSavingTime() {
        var dstCalendar = calendar
        dstCalendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let now = dstCalendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!
        let result = LongTermAnalytics(period: .fourWeeks, log: TrainingLog(workouts: [], calendar: dstCalendar),
                                       benchmarks: [], units: .metric, now: now)
        XCTAssertEqual(result.buckets.map { dstCalendar.component(.hour, from: $0.start) }, [0, 0, 0, 0])
        XCTAssertEqual(result.buckets[3].start.timeIntervalSince(result.buckets[2].start), 167 * 3600)
    }

    func testMetricsUseEligibleObservedRecordsAndNormalizedUnits() throws {
        let start = AnalyticsPeriod.fourWeeks.range(now: now, earliest: nil, calendar: calendar).lowerBound
        let first = workout(start, bpm: 20)
        var second = workout(start + 300, bpm: 30)
        second.loggedWeightUnits = .imperial
        let runs = [run(start, seconds: 300, meters: 1000), run(start + 600, seconds: 1000, meters: 2000)]
        var walk = run(start + 1800, seconds: 120, meters: 500)
        walk.isRun = false
        let log = TrainingLog(workouts: [workout(start - 1), first, second, workout(now)],
                              external: runs + [walk, run(now, seconds: 600, meters: 1000)], calendar: calendar)
        let measured = BenchmarkResult(date: start, pushUps: 0)
        let estimates = BenchmarkResult(date: start + 20, pushUps: 10, estimated: true)
        let future = BenchmarkResult(date: now, pushUps: 15)
        let result = LongTermAnalytics(period: .fourWeeks, log: log, benchmarks: [measured, estimates, future],
                                       units: .metric, now: now)
        let bucket = try XCTUnwrap(result.buckets.first)
        XCTAssertEqual(bucket.minutes, 20 + 1420.0 / 60, accuracy: 0.0001)
        XCTAssertEqual(bucket.workoutDays, 1)
        XCTAssertEqual(bucket.completedSets, 2)
        XCTAssertEqual(bucket.loadVolume, 50 + 50 * 0.45359237, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(bucket.pace), 1300.0 / 3, accuracy: 0.0001)
        XCTAssertEqual(bucket.recovery, 25)
        XCTAssertEqual(bucket.recoveryCount, 2)
        XCTAssertEqual(result.benchmarks, [measured])
        XCTAssertEqual(try XCTUnwrap(result.strength.first?.allTimeBest), 10 * (1 + 5.0 / 30), accuracy: 0.0001)
        XCTAssertTrue(result.assumesLegacyWeightUnits)
        XCTAssertNil(result.buckets.last?.pace)
        XCTAssertNil(result.buckets.last?.recovery)
    }

    func testPaceIncludesOnlyClearlyIdentifiedRunRoutes() throws {
        let start = now - 3600
        let route = RouteTrack(points: [
            RoutePoint(latitude: 0, longitude: 0, timestamp: start, horizontalAccuracy: 2),
            RoutePoint(latitude: 0, longitude: 0.01, timestamp: start + 300, horizontalAccuracy: 2)
        ])
        var ran = workout(start)
        ran.route = route
        ran.log[0].exerciseID = ExerciseLibrary.ID.easyRun
        var mixed = ran
        mixed.log[1].skipped = false
        mixed.log[1].exerciseID = ExerciseLibrary.ID.briskWalk
        var walked = ran
        walked.log[0].exerciseID = ExerciseLibrary.ID.briskWalk
        let log = TrainingLog(workouts: [ran, mixed, walked], calendar: calendar)
        let result = LongTermAnalytics(period: .fourWeeks, log: log, benchmarks: [], units: .metric, now: now)
        XCTAssertGreaterThan(route.distanceMeters, 500)
        XCTAssertEqual(result.buckets.last?.runMeters, route.distanceMeters)
        XCTAssertEqual(result.buckets.last?.runSeconds, 300)
    }

    private func workout(_ date: Date, bpm: Double? = nil) -> CompletedWorkout {
        let set = LoggedSet(position: WorkoutPosition(block: 0, set: 0), exerciseID: "goblet-squat",
                            target: .reps(5), result: SetResult(reps: 5, weight: 10), skipped: false,
                            startedAt: date, endedAt: date + 30)
        var skipped = set
        skipped.skipped = true
        return CompletedWorkout(kind: .strengthA, title: "Test",
                                summary: WorkoutSummary(startedAt: date, endedAt: date + 600,
                                                        activeSeconds: 600, completedSets: 1, skippedSets: 1,
                                                        volume: 50, endedEarly: false),
                                log: [set, skipped],
                                heartRateSummary: HeartRateSummary(zoneSeconds: [:], recoveryBpm: bpm))
    }

    private func run(_ date: Date, seconds: Double, meters: Double) -> ExternalWorkout {
        ExternalWorkout(id: UUID(), activityName: "Run", symbol: "figure.run", sourceName: "Workout",
                        startDate: date, endDate: date + seconds, durationSeconds: seconds,
                        distanceMeters: meters, activeCalories: nil, isRun: true)
    }
}
