import XCTest
@testable import ArizonaFit

@MainActor
final class WorkoutWeightReviewTests: XCTestCase {
    func testReviewPreservesOriginalNumbersAndNormalizesHistoryAndRecords() throws {
        let file = JSONFileStore<TrainingData>(url: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("training.json"))
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        let training = TrainingStore(file: file)
        let workout = try makeWorkout()
        XCTAssertTrue(training.record(workout))
        XCTAssertTrue(training.updateProfile { $0.units = .metric })
        XCTAssertTrue(training.reviewWeightUnits(.imperial, for: workout.id))
        let reloaded = TrainingStore(file: file)
        let saved = try XCTUnwrap(reloaded.data.workouts.first)
        XCTAssertEqual(saved.log, workout.log)
        XCTAssertEqual(saved.summary, workout.summary)
        XCTAssertEqual(saved.loggedWeightUnits, .imperial)
        XCTAssertNotNil(saved.weightUnitsReviewedAt)
        XCTAssertEqual(reloaded.log.lastSets(of: "goblet-squat").first?.result?.weight, 22.6796185)
        XCTAssertEqual(reloaded.log.personalRecords().first?.bestWeight, 22.6796185)
        XCTAssertTrue(DataExport.setsCSV(reloaded.data).contains(",50,lb,"))
    }

    func testNewestExplicitReviewSurvivesSyncInEitherDirectionAndDeletionWins() throws {
        var original = TrainingData()
        let workout = try makeWorkout()
        original.workouts = [workout]
        var older = original
        older.workouts[0].loggedWeightUnits = .metric
        older.workouts[0].weightUnitsReviewedAt = workout.date + 10
        var newer = older
        newer.workouts[0].loggedWeightUnits = .imperial
        newer.workouts[0].weightUnitsReviewedAt = workout.date + 20

        XCTAssertEqual(TrainingMerge.merge(local: older, remote: newer).workouts, newer.workouts)
        XCTAssertEqual(TrainingMerge.merge(local: newer, remote: older).workouts, newer.workouts)
        XCTAssertEqual(TrainingMerge.merge(local: original, remote: newer).workouts, newer.workouts)
        original.deletedWorkoutIDs.insert(workout.id)
        XCTAssertTrue(TrainingMerge.merge(local: newer, remote: original).workouts.isEmpty)
    }

    private func makeWorkout() throws -> CompletedWorkout {
        let plan = WorkoutPlan(title: "Lift", blocks: [
            .straightSets("goblet-squat", count: 1, target: .reps(10), recovery: .none)
        ])
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: now)
        engine.completeSet(SetResult(reps: 10, weight: 50), at: now + 30)
        return CompletedWorkout(title: plan.title, summary: try XCTUnwrap(engine.summary), log: engine.log)
    }
}
