import XCTest
@testable import ArizonaFit

final class MuscleProgressTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testDailyLoadUsesWeightedSetTimeAndExcludesRestAndUnrelatedSets() throws {
        let workout = workout([
            set("db-floor-press", reps: 10, weight: 20, starts: 0, lasts: 30),
            set("db-floor-press", reps: 5, weight: 40, starts: 150, lasts: 30),
            set("push-up", reps: 15, starts: 200, lasts: 30),
            set("goblet-squat", reps: 10, weight: 30, starts: 250, lasts: 90),
            set("db-floor-press", reps: 5, weight: 40, starts: 400, lasts: 20, skipped: true),
        ])
        let progress = MuscleProgress(muscle: .chest, workouts: [workout], weeks: 4,
                                      now: start + 3600, units: .imperial)
        XCTAssertEqual(progress.workoutCount, 1)
        XCTAssertEqual(progress.totals.sets, 3)
        XCTAssertEqual(progress.totals.reps, 30)
        XCTAssertEqual(progress.totals.load, 400)
        XCTAssertEqual(progress.totals.setSeconds, 90)
        XCTAssertEqual(progress.exercises.map(\.id), ["db-floor-press", "push-up"])
        XCTAssertEqual(try XCTUnwrap(progress.days.first).loadPerMinute, 400)
    }

    func testDailyLoadConvertsWeightAndUsesOnlySetsWithPositiveTime() throws {
        var pounds = workout([
            set("db-floor-press", reps: 10, weight: 50, starts: 0, lasts: 30),
            set("db-floor-press", reps: 10, weight: 50, starts: 60, lasts: 0),
        ])
        pounds.loggedWeightUnits = .imperial
        let kilograms = workout([set("db-floor-press", reps: 10, weight: 20, starts: 300, lasts: 90)])
        let progress = MuscleProgress(muscle: .chest, workouts: [pounds, kilograms], weeks: 4,
                                      now: start + 3600, units: .metric)
        XCTAssertEqual(progress.workoutCount, 2)
        XCTAssertEqual(progress.days.count, 1)
        XCTAssertEqual(progress.totals.load, 1000 * 0.45359237 + 200, accuracy: 0.001)
        let day = try XCTUnwrap(progress.days.first)
        XCTAssertEqual(day.setSeconds, 120)
        XCTAssertEqual(day.loadPerMinute, (500 * 0.45359237 + 200) / 2, accuracy: 0.001)
    }

    private func set(_ id: String, reps: Int, weight: Double? = nil, starts: TimeInterval,
                     lasts: TimeInterval, skipped: Bool = false) -> LoggedSet {
        LoggedSet(position: WorkoutPosition(block: 0, set: 0), exerciseID: id, target: .reps(reps),
                  result: SetResult(reps: reps, weight: weight), skipped: skipped,
                  startedAt: start + starts, endedAt: start + starts + lasts)
    }

    private func workout(_ sets: [LoggedSet]) -> CompletedWorkout {
        let started = sets[0].startedAt
        let ended = sets.last?.endedAt ?? started
        return CompletedWorkout(kind: .strengthA, title: "Strength",
                                summary: WorkoutSummary(startedAt: started, endedAt: ended,
                                                        activeSeconds: Int(ended.timeIntervalSince(started)),
                                                        completedSets: sets.filter { !$0.skipped }.count,
                                                        skippedSets: sets.filter(\.skipped).count,
                                                        volume: 0, endedEarly: false),
                                log: sets)
    }
}
