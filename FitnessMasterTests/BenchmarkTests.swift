import XCTest
@testable import FitnessMaster

final class BenchmarkTests: XCTestCase {
    let t0 = Date(timeIntervalSinceReferenceDate: 2_000_000)

    func testLevelsFromThresholds() {
        XCTAssertEqual(BenchmarkTest.pushUps.level(for: 0), 1)
        XCTAssertEqual(BenchmarkTest.pushUps.level(for: 4), 1)
        XCTAssertEqual(BenchmarkTest.pushUps.level(for: 5), 2)
        XCTAssertEqual(BenchmarkTest.pushUps.level(for: 39), 4)
        XCTAssertEqual(BenchmarkTest.pushUps.level(for: 40), 5)
        XCTAssertEqual(BenchmarkTest.plank.level(for: 75), 3)
        XCTAssertEqual(BenchmarkTest.runWalk12.level(for: 2450), 4)
    }

    func testThresholdsAreAscending() {
        for test in BenchmarkTest.allCases {
            XCTAssertEqual(test.levelThresholds, test.levelThresholds.sorted(), test.rawValue)
            XCTAssertEqual(test.levelThresholds.count, 4)
        }
    }

    func testWeakAreasLowestFirstAndSkipsMissing() {
        let result = BenchmarkResult(date: t0, pushUps: 30, plankSeconds: 20, squatsIn60: 35, runWalkMeters: nil)
        XCTAssertEqual(result.levels, [.pushStrength: 4, .coreEndurance: 1, .legStrength: 3])
        XCTAssertEqual(result.weakAreas, [.coreEndurance, .legStrength, .pushStrength])
        XCTAssertFalse(result.isComplete)
    }

    func testComparisonCountsRestingHeartRateDown() {
        let before = BenchmarkResult(date: t0, pushUps: 10, plankSeconds: 40, squatsIn60: 25, runWalkMeters: 1800, restingHeartRate: 70)
        let after = BenchmarkResult(date: t0, pushUps: 14, plankSeconds: 40, squatsIn60: 28, runWalkMeters: 1750, restingHeartRate: 66)
        let comparison = BenchmarkComparison(baseline: before, retest: after)
        XCTAssertEqual(comparison.compared, 5)
        XCTAssertEqual(comparison.improved, 3)
        XCTAssertTrue(comparison.meetsSuccessMetric)
    }

    func testBenchmarkPlanUsesLibraryExercises() {
        let plan = FitnessBenchmark.plan()
        for block in plan.blocks {
            XCTAssertNotNil(ExerciseLibrary.bundled.exercise(id: block.exerciseID), block.exerciseID)
        }
        XCTAssertEqual(plan.blocks.filter { $0.section == .main }.count, BenchmarkTest.allCases.count)
    }

    /// Runs the benchmark through the engine end to end and reads the result back.
    func testRunBenchmarkThroughEngine() {
        var engine = WorkoutEngine(plan: FitnessBenchmark.plan())
        var now = t0
        engine.start(at: now)
        now += 60; engine.tick(now: now)             // jumping jacks end
        now += 15; engine.tick(now: now)             // rest
        now += 60; engine.tick(now: now)             // stretch ends
        engine.skipRest(at: now)
        now += 45; engine.completeSet(SetResult(reps: 22), at: now)       // push-ups
        engine.skipRest(at: now)
        now += 75; engine.completeSet(SetResult(), at: now)               // plank held 75 s
        engine.skipRest(at: now)
        now += 60; engine.tick(now: now)                                  // squat clock out
        engine.completeSet(SetResult(reps: 33), at: now)
        engine.skipRest(at: now)
        now += 720; engine.tick(now: now)                                 // 12-min run/walk
        XCTAssertTrue(engine.isFinished)

        let result = FitnessBenchmark.result(from: engine.log, date: now, runWalkMeters: 2100, restingHeartRate: 64)
        XCTAssertEqual(result.pushUps, 22)
        XCTAssertEqual(result.plankSeconds, 75)
        XCTAssertEqual(result.squatsIn60, 33)
        XCTAssertEqual(result.runWalkMeters, 2100)
        XCTAssertTrue(result.isComplete)
        XCTAssertEqual(result.levels, [.pushStrength: 3, .coreEndurance: 3, .legStrength: 3, .cardioBase: 3])
    }

    func testSkippedRunLeavesDistanceEmpty() {
        var engine = WorkoutEngine(plan: FitnessBenchmark.plan())
        engine.start(at: t0)
        engine.end(at: t0 + 10)
        let result = FitnessBenchmark.result(from: engine.log, date: t0, runWalkMeters: 2000)
        XCTAssertNil(result.runWalkMeters)
        XCTAssertNil(result.pushUps)
    }
}
