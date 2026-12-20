import XCTest
@testable import ArizonaFit

@MainActor
final class AppModelTests: XCTestCase {
    private var suite = ""
    private var folder: URL!

    override func setUp() {
        super.setUp()
        suite = "AppModelTests.\(UUID().uuidString)"
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    private func makeModel() -> AppModel {
        let defaults = UserDefaults(suiteName: suite)!
        let store = TrainingStore(file: JSONFileStore(url: folder.appendingPathComponent("training.json")))
        let household = HouseholdStore(file: JSONFileStore(url: folder.appendingPathComponent("household.json")))
        return AppModel(defaults: defaults, training: store, household: household)
    }

    func testDailyGoalDefaultsAndPersists() {
        let model = makeModel()
        XCTAssertEqual(model.dailyGoalMinutes, AppModel.defaultDailyGoalMinutes)
        model.dailyGoalMinutes = 45
        XCTAssertEqual(makeModel().dailyGoalMinutes, 45)
    }

    func testBenchmarkBuildsProgramAndPersists() {
        let model = makeModel()
        model.training.completeOnboarding(profile: TrainingProfile(equipment: [], daysPerWeek: 3, units: .metric))
        // The store saves dates as ISO 8601, which keeps whole seconds only.
        let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        let result = BenchmarkResult(date: now, pushUps: 12, plankSeconds: 45, squatsIn60: 30, runWalkMeters: 2000)
        model.training.recordBenchmark(result, goalMinutes: 30)

        let reloaded = makeModel().training
        XCTAssertTrue(reloaded.data.hasCompletedOnboarding)
        XCTAssertEqual(reloaded.data.benchmarks, [result])
        XCTAssertEqual(reloaded.data.program?.weeks.first?.sessions.count, 3)
    }

    func testFinishRecordsOnlyWorkoutsWithCompletedSets() {
        let model = makeModel()
        let plan = WorkoutPlan(title: "Test", blocks: [.straightSets("push-up", count: 2, target: .reps(5), recovery: .none)])

        var skipped = WorkoutEngine(plan: plan)
        skipped.start(at: Date())
        skipped.end(at: Date())
        model.finish(skipped, programSessionID: nil, kind: nil)
        XCTAssertTrue(model.training.data.workouts.isEmpty)

        var done = WorkoutEngine(plan: plan)
        let start = Date()
        done.start(at: start)
        done.completeSet(SetResult(reps: 5), at: start + 20)
        done.completeSet(SetResult(reps: 5), at: start + 40)
        let sessionID = UUID()
        model.finish(done, programSessionID: sessionID, kind: .strengthA)
        XCTAssertEqual(model.training.data.workouts.count, 1)
        XCTAssertEqual(model.training.data.workouts.first?.programSessionID, sessionID)
    }

    func testGuestCannotUseOwnersHeartRateSettingsForZoneTwo() throws {
        let model = makeModel()
        model.health.customMaxHeartRate = 190
        XCTAssertEqual(model.workoutMaxHeartRate, 190)
        let guest = try XCTUnwrap(model.household.add(name: "Guest"))
        model.switchPerson(to: guest)
        XCTAssertEqual(model.household.active.id, guest.id)
        XCTAssertNil(model.workoutMaxHeartRate)
        XCTAssertNil(model.workoutReadiness)
        model.startZoneTwo(ZoneTwo.make(exerciseID: ExerciseLibrary.ID.briskWalk, minutes: 20))
        XCTAssertNil(model.activeWorkout?.zoneRange)
        model.activeWorkout = nil
        model.switchPerson(to: model.household.household.primary)
        XCTAssertEqual(model.workoutMaxHeartRate, 190)
    }

    func testFailedWorkoutWriteCanBeRetriedFromSummary() throws {
        let model = makeModel()
        XCTAssertTrue(model.training.completeOnboarding(profile: TrainingProfile()))
        let obstacle = folder.appendingPathComponent("training.json.previous")
        try FileManager.default.createDirectory(at: obstacle, withIntermediateDirectories: false)
        let plan = WorkoutPlan(title: "Test", blocks: [.straightSets("push-up", count: 1, target: .reps(5), recovery: .none)])
        let start = Date()
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: start)
        engine.completeSet(SetResult(reps: 5), at: start + 20)

        XCTAssertFalse(model.finish(engine, programSessionID: nil, kind: nil))
        XCTAssertTrue(model.training.data.workouts.isEmpty)
        XCTAssertNotNil(model.training.saveError)
        try FileManager.default.removeItem(at: obstacle)
        XCTAssertTrue(model.finish(engine, programSessionID: nil, kind: nil))
        XCTAssertEqual(makeModel().training.data.workouts.count, 1)
    }

    func testStartingBenchmarkSessionOpensBenchmarkFlow() {
        let model = makeModel()
        let session = ProgramSession(kind: .benchmark, plan: FitnessBenchmark.plan())
        model.start(session)
        XCTAssertNil(model.activeWorkout)
        XCTAssertEqual(model.benchmark?.programSessionID, session.id)

        let strength = ProgramSession(kind: .strengthA, plan: QuickWorkouts.all(equipment: [])[0])
        model.start(strength)
        XCTAssertEqual(model.activeWorkout?.programSessionID, strength.id)
    }
}
