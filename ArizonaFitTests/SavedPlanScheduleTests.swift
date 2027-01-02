import XCTest
@testable import ArizonaFit

@MainActor
final class SavedPlanScheduleTests: XCTestCase {
    private let calendar = Calendar.current

    private var monday: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12))!
    }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: monday)!
    }

    private func withStore(_ run: (TrainingStore) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try run(TrainingStore(file: .init(url: folder.appendingPathComponent("training.json")), savedPlansOnly: true))
    }

    private func savedWorkout(_ name: String) -> CustomWorkout {
        CustomWorkout(name: name, items: [.init(exerciseID: "push-up", sets: 1, goal: .reps(8), restSeconds: 0)])
    }

    private func workoutAssignment(_ workout: CustomWorkout) -> CustomTrainingPlan.Assignment {
        .init(kind: .strengthA, source: .customWorkout(workout.id))
    }

    func testOverlappingPlansStayIndependentAndStoppingOneResumesItsNextRotationOnly() throws {
        try withStore { store in
            let upper = savedWorkout("Upper")
            let lower = savedWorkout("Lower")
            let core = savedWorkout("Core")
            for workout in [upper, lower, core] { XCTAssertTrue(store.saveCustom(workout, now: monday)) }

            let strength = CustomTrainingPlan(name: "Strength", weekdays: [2: [workoutAssignment(upper), workoutAssignment(lower)]])
            let accessory = CustomTrainingPlan(name: "Accessory", weekdays: [2: [workoutAssignment(core)]])
            XCTAssertTrue(store.saveCustomTrainingPlan(strength, replacing: nil, activate: true, now: monday))
            XCTAssertTrue(store.saveCustomTrainingPlan(accessory, replacing: nil, activate: true, now: monday))

            @MainActor func workouts(on date: Date) -> Set<String> {
                Set(store.data.scheduledSessions(on: date).map { $0.session.plan.title })
            }
            XCTAssertEqual(workouts(on: monday), ["Upper", "Core"])
            XCTAssertEqual(workouts(on: day(7)), ["Lower", "Core"])
            let watch = WatchContext.make(from: store.data, now: monday, includesBuiltInWorkouts: false)
            XCTAssertEqual(Set(watch.programWorkouts(on: monday).map(\.title)), ["Upper", "Core"])
            XCTAssertEqual(Set(watch.quick.map(\.title)), ["Upper", "Lower", "Core"])

            let saved = try XCTUnwrap(store.data.customTrainingPlans.first { $0.id == strength.id })
            XCTAssertTrue(store.saveCustomTrainingPlan(saved, replacing: saved, activate: false, stop: true, now: day(1)))
            XCTAssertEqual(workouts(on: day(7)), ["Core"])
            let stopped = try XCTUnwrap(store.data.customTrainingPlans.first { $0.id == strength.id })
            XCTAssertTrue(store.saveCustomTrainingPlan(stopped, replacing: stopped, activate: true, now: day(20)))
            XCTAssertEqual(workouts(on: day(21)), ["Lower", "Core"])
            XCTAssertEqual(workouts(on: day(28)), ["Upper", "Core"])
            store.retryLoad()
            XCTAssertEqual(workouts(on: day(21)), ["Lower", "Core"])
        }
    }

    func testEditsMadeDuringAWorkoutReachItOnceItIsDiscarded() throws {
        try withStore { store in
            var bike = CustomWorkout(name: "Bike", items: [
                .init(exerciseID: "air-bike", sets: 6, goal: .seconds(30), restSeconds: 60)
            ])
            XCTAssertTrue(store.saveCustom(bike, now: monday))
            let plan = CustomTrainingPlan(name: "Plan", weekdays: [2: [workoutAssignment(bike)]])
            XCTAssertTrue(store.saveCustomTrainingPlan(plan, replacing: nil, activate: true, now: monday))
            let session = try XCTUnwrap(store.data.scheduledSession(on: monday)?.session)

            var engine = WorkoutEngine(plan: session.plan)
            engine.start(at: monday)
            try store.workoutCheckpointFile.save(WorkoutCheckpoint(
                profile: .owner, request: .init(plan: session.plan, programSessionID: session.id),
                engine: engine, savedAt: monday + 5))
            bike.items[0].goal = .seconds(45)
            XCTAssertTrue(store.saveCustom(bike, now: monday + 10))
            XCTAssertEqual(store.data.programSession(id: session.id)?.plan, session.plan)

            try store.workoutCheckpointFile.delete()
            store.refreshSavedPlanSchedule(now: monday + 20, calendar: calendar)
            XCTAssertEqual(store.data.programSession(id: session.id)?.plan.blocks[0].sets.first?.target,
                           .duration(seconds: 45))
        }
    }

    func testWorkoutPageTextShowsWeightRestAndSupersetEdits() {
        var workout = CustomWorkout(name: "Mixed", items: [
            .init(exerciseID: "db-row", sets: 3, goal: .reps(10), weight: 20, restSeconds: 60),
            .init(exerciseID: "push-up", sets: 3, goal: .reps(8), restSeconds: 45),
        ])
        XCTAssertEqual(PlanText.load(workout.plan.blocks[0], units: .imperial), "20 lb · 60 s rest")
        XCTAssertEqual(PlanText.load(workout.plan.blocks[1], units: .imperial), "45 s rest")
        XCTAssertNil(PlanText.superset(in: workout.plan, containing: 0))

        workout.items[0].weightBySet = [2: 25]
        XCTAssertTrue(workout.makeSuperset(blockIDs: Set(workout.items.map(\.id))))
        XCTAssertEqual(PlanText.load(workout.plan.blocks[0], units: .imperial), "20–25 lb")
        XCTAssertNil(PlanText.load(workout.plan.blocks[1], units: .imperial))
        XCTAssertEqual(PlanText.superset(in: workout.plan, containing: 0), "3 rounds · 45 s rest")
    }

    func testMigrationRemovesWholePlansWithPresetsAndRetainsWorkoutHistory() throws {
        var data = TrainingData()
        let custom = savedWorkout("Mine")
        let keep = CustomTrainingPlan(name: "Keep", weekdays: [2: [workoutAssignment(custom)]])
        let discard = CustomTrainingPlan(name: "Remove", weekdays: [2: [
            workoutAssignment(custom), .init(kind: .easy, source: .template(QuickWorkouts.mobility))
        ]])
        data.customWorkouts = [custom]
        data.customTrainingPlans = [keep, discard]
        let old = CompletedWorkout(kind: .benchmark, title: "Past benchmark",
            summary: WorkoutSummary(startedAt: day(-1), endedAt: day(-1) + 60, activeSeconds: 60,
                                    completedSets: 1, skippedSets: 0, volume: 0, endedEarly: false), log: [])
        data.workouts = [old]
        data.useSavedPlans(now: monday, calendar: calendar)
        XCTAssertEqual(data.customTrainingPlans, [keep])
        XCTAssertEqual(data.workouts, [old])
        XCTAssertEqual(data.removedBuiltInPlanIDs, [discard.id])
        XCTAssertEqual(TrainingMerge.merge(local: data, remote: {
            var legacy = TrainingData()
            legacy.customTrainingPlans = [keep, discard]
            return legacy
        }()).customTrainingPlans, [keep])
    }

    func testDeletingRunningPlanKeepsHistoryAndOtherPlansAndWinsOverSync() throws {
        try withStore { store in
            let workout = savedWorkout("Strength")
            XCTAssertTrue(store.saveCustom(workout, now: monday))
            let assignment = workoutAssignment(workout)
            let first = CustomTrainingPlan(name: "First", weekdays: [2: [assignment]])
            let second = CustomTrainingPlan(name: "Second", weekdays: [2: [assignment]])
            XCTAssertTrue(store.saveCustomTrainingPlan(first, replacing: nil, activate: true, now: monday))
            XCTAssertTrue(store.saveCustomTrainingPlan(second, replacing: nil, activate: true, now: monday))
            let sessionID = try XCTUnwrap(store.data.trainingSchedule?.entries.first { $0.planID == first.id }?.id)
            let completed = CompletedWorkout(programSessionID: sessionID, title: workout.name,
                summary: WorkoutSummary(startedAt: monday, endedAt: monday + 60, activeSeconds: 60,
                                        completedSets: 1, skippedSets: 0, volume: 0, endedEarly: false), log: [])
            XCTAssertTrue(store.record(completed))
            let peer = store.data
            let saved = try XCTUnwrap(peer.customTrainingPlans.first { $0.id == first.id })

            XCTAssertTrue(store.deleteCustomTrainingPlan(saved, now: monday, calendar: calendar))
            store.retryLoad()
            XCTAssertEqual(store.data.customTrainingPlans.map(\.id), [second.id])
            XCTAssertEqual(store.data.customWorkouts.map(\.id), [workout.id])
            XCTAssertEqual(store.data.workouts.map(\.id), [completed.id])
            XCTAssertTrue(store.data.trainingSchedule?.entries.contains { $0.id == sessionID } == true)
            XCTAssertNil(store.data.savedPlanRuns?[first.id])
            XCTAssertEqual(store.data.trainingSchedule?.entries.filter { $0.day == TrainingDay(day(7), calendar: calendar) }
                .compactMap(\.planID), [second.id])

            for merged in [TrainingMerge.merge(local: store.data, remote: peer),
                           TrainingMerge.merge(local: peer, remote: store.data)] {
                XCTAssertEqual(merged.deletedCustomPlanIDs, [first.id])
                XCTAssertEqual(merged.customTrainingPlans.map(\.id), [second.id])
                XCTAssertNil(merged.savedPlanRuns?[first.id])
            }
            XCTAssertFalse(store.saveCustomTrainingPlan(saved, replacing: nil, activate: false, now: day(1)))
        }
    }

    func testPlanCountsCalendarDaysAndPausesTheCountdownWhileStopped() throws {
        try withStore { store in
            let workout = savedWorkout("Training")
            XCTAssertTrue(store.saveCustom(workout, now: monday))
            let assignment = workoutAssignment(workout)
            let draft = CustomTrainingPlan(name: "Two weeks", duration: .days(14),
                                           weekdays: [2: [assignment], 5: [assignment]])

            XCTAssertTrue(store.saveCustomTrainingPlan(draft, replacing: nil, activate: false, now: day(-10)))
            let saved = try XCTUnwrap(store.data.customTrainingPlans.first)
            XCTAssertNil(store.data.planEndDay(saved, calendar: calendar))
            XCTAssertTrue(store.saveCustomTrainingPlan(saved, replacing: saved, activate: true, now: monday))
            XCTAssertEqual(store.data.planEndDay(saved, calendar: calendar), TrainingDay(day(13), calendar: calendar))

            let running = try XCTUnwrap(store.data.customTrainingPlans.first)
            XCTAssertTrue(store.saveCustomTrainingPlan(running, replacing: running, activate: false, stop: true, now: day(3)))
            XCTAssertEqual(store.data.savedPlanRuns?[running.id]?.elapsedDaysBeforeStart, 3)
            XCTAssertNil(store.data.scheduledSession(on: day(7)))
            store.retryLoad()

            let stopped = try XCTUnwrap(store.data.customTrainingPlans.first)
            XCTAssertTrue(store.saveCustomTrainingPlan(stopped, replacing: stopped, activate: true, now: day(21)))
            XCTAssertEqual(store.data.planEndDay(stopped, calendar: calendar), TrainingDay(day(31), calendar: calendar))
            XCTAssertNotNil(store.data.scheduledSession(on: day(31)))
            XCTAssertNil(store.data.scheduledSession(on: day(35)))
        }
    }

    func testMigratingARunningDateBasedPlanPreservesItsCutoff() {
        var data = TrainingData()
        data.useSavedPlans(now: monday, calendar: calendar)
        let cutoff = TrainingDay(day(16), calendar: calendar)
        let legacy = CustomTrainingPlan(name: "Existing plan", duration: .endsOn(cutoff))
        data.customTrainingPlans = [legacy]
        data.startSavedPlan(legacy, now: monday, calendar: calendar)

        data.useSavedPlans(now: day(4), calendar: calendar)

        XCTAssertEqual(data.customTrainingPlans.first?.duration, .days(17))
        XCTAssertEqual(data.customTrainingPlans.first.flatMap { data.planEndDay($0, calendar: calendar) }, cutoff)
    }

    func testFixedPlanCanEndWhileAnotherPlanKeepsRunning() throws {
        try withStore { store in
            let bike = savedWorkout("Bike")
            let weights = savedWorkout("Weights")
            XCTAssertTrue(store.saveCustom(bike, now: monday))
            XCTAssertTrue(store.saveCustom(weights, now: monday))
            let fixed = CustomTrainingPlan(name: "Fixed", duration: .days(3),
                                           weekdays: [2: [workoutAssignment(bike)]])
            let ongoing = CustomTrainingPlan(name: "Ongoing", weekdays: [2: [workoutAssignment(weights)]])
            XCTAssertTrue(store.saveCustomTrainingPlan(fixed, replacing: nil, activate: true, now: monday))
            XCTAssertTrue(store.saveCustomTrainingPlan(ongoing, replacing: nil, activate: true, now: monday))
            XCTAssertEqual(store.data.scheduledSessions(on: monday).count, 2)
            XCTAssertFalse(store.data.isPlanRunning(fixed, on: day(7)))
            XCTAssertEqual(store.data.scheduledSessions(on: day(7)).map { $0.session.plan.title }, ["Weights"])
        }
    }
}
