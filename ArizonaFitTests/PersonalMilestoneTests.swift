import XCTest
@testable import ArizonaFit

final class PersonalMilestoneTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    func testUsesMeasuredBenchmarksAndCompletedSets() {
        let old = start - 60
        let estimated = BenchmarkResult(date: old, pushUps: 30, plankSeconds: 80, estimated: true)
        let measured = BenchmarkResult(date: old + 1, pushUps: 15, plankSeconds: 40)
        var workout = workout(at: start)
        workout.log = [set(id: ExerciseLibrary.ID.pushUp, at: start, result: SetResult(reps: 50), skipped: true),
                       set(id: ExerciseLibrary.ID.pushUp, at: start, result: SetResult(reps: 20))]

        let activity = MilestoneActivity(log: TrainingLog(workouts: [workout]), benchmarks: [estimated, measured],
                                         legacyUnits: .imperial, now: start + 300)
        let pushUps = activity.progress(for: MilestoneTarget(metric: .pushUps, amount: 20))
        XCTAssertEqual(pushUps.value, 20)
        XCTAssertEqual(pushUps.reachedAt, start + 10)
        let hold = activity.progress(for: MilestoneTarget(metric: .hold, amount: 40, exerciseID: ExerciseLibrary.ID.plank))
        XCTAssertEqual(hold.value, 40)
        XCTAssertEqual(hold.reachedAt, old + 1)
    }

    func testWeightAndDistanceUseCanonicalUnits() {
        let exercise = "goblet-squat"
        var workout = workout(at: start)
        workout.loggedWeightUnits = .imperial
        workout.log = [set(id: exercise, at: start, result: SetResult(reps: 8, weight: 44.1))]
        let run = imported(at: start, meters: UnitSystem.metersPerMile)
        let activity = MilestoneActivity(log: TrainingLog(workouts: [workout], external: [run]), benchmarks: [],
                                         legacyUnits: .metric, now: start + 300)
        let weight = activity.progress(for: MilestoneTarget(metric: .weight, amount: 20, exerciseID: exercise))
        XCTAssertEqual(weight.value, 44.1 / BodyComposition.poundsPerKilogram, accuracy: 1e-9)
        XCTAssertNotNil(weight.reachedAt)
        let distance = activity.progress(for: MilestoneTarget(metric: .distance, amount: UnitSystem.metersPerMile))
        XCTAssertEqual(distance.reachedAt, run.endDate)
    }

    func testConsistencyUsesStartWeekAndActualFinishTime() throws {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 18)))
        let sunday = workout(at: monday - 30)
        let nextWeek = imported(at: monday + 90, meters: 500)
        let farFuture = imported(at: monday + 604_800, meters: 500)
        let activity = MilestoneActivity(log: TrainingLog(workouts: [sunday], external: [nextWeek, farFuture],
                                                          calendar: calendar),
                                         benchmarks: [], legacyUnits: .metric, now: monday + 360)
        let result = activity.progress(for: MilestoneTarget(metric: .consistency, amount: 2))
        XCTAssertEqual(result.value, 2)
        XCTAssertEqual(result.reachedAt, nextWeek.endDate)
    }

    @MainActor
    func testAwardSurvivesEditingRelaunchAndDeletionMerge() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        let store = TrainingStore(file: file)
        let id = UUID()
        let goal = MilestoneTarget(metric: .workouts, amount: 1)
        XCTAssertTrue(store.saveMilestone(id: id, title: "First workout", target: goal, now: start))
        XCTAssertTrue(store.record(workout(at: start)))
        let award = try XCTUnwrap(store.data.milestoneAwards[id])
        XCTAssertEqual(award.earnedAt, start + 60)

        let beforeEdit = store.data
        XCTAssertTrue(store.saveMilestone(id: id, title: "Ten workouts",
                                          target: MilestoneTarget(metric: .workouts, amount: 10), now: start + 120))
        let reloaded = TrainingStore(file: file)
        XCTAssertEqual(reloaded.data.milestones[id]?.target.amount, 10)
        XCTAssertEqual(reloaded.data.milestoneAwards[id], award)
        XCTAssertEqual(TrainingMerge.merge(local: beforeEdit, remote: reloaded.data).milestones[id]?.title, "Ten workouts")

        reloaded.deleteMilestone(id: id)
        let merged = TrainingMerge.merge(local: beforeEdit, remote: reloaded.data)
        XCTAssertNil(merged.milestones[id])
        XCTAssertEqual(merged.milestoneAwards[id], award)
        XCTAssertTrue(merged.deletedMilestoneIDs.contains(id))
    }

    @MainActor
    func testOwnerOnlyHealthAndExplicitEventCompletion() {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        let store = TrainingStore(file: file, isPrimaryUser: false)
        let health = [imported(at: start, meters: 1_000)]
        let distance = UUID()
        let event = UUID()
        XCTAssertTrue(store.saveMilestone(id: distance, title: "Distance", target: MilestoneTarget(metric: .distance, amount: 500),
                                          external: health, now: start + 120))
        XCTAssertTrue(store.saveMilestone(id: event, title: "Charity run", target: MilestoneTarget(metric: .event, amount: 1),
                                          external: health, now: start + 120))
        XCTAssertTrue(store.data.milestoneAwards.isEmpty)
        XCTAssertTrue(store.completeMilestoneEvent(id: event, now: start + 180))
        XCTAssertFalse(store.completeMilestoneEvent(id: event, now: start + 240))
        XCTAssertEqual(store.data.milestoneAwards[event]?.earnedAt, start + 180)
        XCTAssertTrue(store.data.workouts.isEmpty)
    }

    private func temporaryFile() -> JSONFileStore<TrainingData> {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return JSONFileStore(url: folder.appendingPathComponent("training.json"))
    }

    private func workout(at date: Date) -> CompletedWorkout {
        CompletedWorkout(title: "Workout", summary: WorkoutSummary(startedAt: date, endedAt: date + 60,
                                                                     activeSeconds: 60, completedSets: 1, skippedSets: 0,
                                                                     volume: 0, endedEarly: false), log: [])
    }

    private func imported(at date: Date, meters: Double) -> ExternalWorkout {
        ExternalWorkout(id: UUID(), activityName: "Run", symbol: "figure.run", sourceName: "Health", startDate: date,
                        endDate: date + 60, durationSeconds: 60, distanceMeters: meters, activeCalories: nil)
    }

    private func set(id: String, at date: Date, result: SetResult, skipped: Bool = false) -> LoggedSet {
        LoggedSet(position: WorkoutPosition(block: 0, set: 0), exerciseID: id, target: .reps(8), result: result,
                  skipped: skipped, startedAt: date, endedAt: date + 10)
    }
}
