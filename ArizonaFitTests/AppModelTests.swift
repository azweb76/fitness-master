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

    func testOneOffExerciseUsesItsConfiguredTargetsAndEquipmentLocation() throws {
        let model = makeModel()
        XCTAssertTrue(model.training.updateProfile { $0.setEquipment([.rogueEchoBike], at: "home") })
        var item = CustomItem(exerciseID: RogueEchoMachine.bike.exerciseID, sets: 2, goal: .seconds(90), restSeconds: 30)
        item.targetHeartRateZone = 3
        item.targetRPEBySet = [0: 6, 1: 8]

        model.start(oneOff: item, at: "home")

        let request = try XCTUnwrap(model.activeWorkout)
        let block = try XCTUnwrap(request.plan.blocks.first)
        XCTAssertEqual(request.plan.blocks.map(\.exerciseID), [item.exerciseID])
        XCTAssertEqual(request.plan.title, "Echo Airbike")
        XCTAssertEqual(request.equipmentLocationID, "home")
        XCTAssertTrue(request.equipmentCanStart == true)
        XCTAssertEqual(block.sets.map(\.target), [.duration(seconds: 90), .duration(seconds: 90)])
        XCTAssertEqual(block.sets.map(\.targetRPE), [6, 8])
        XCTAssertEqual(request.plan.heartRateZone(at: 0), 3)
        XCTAssertFalse(request.skipPreview)
        XCTAssertTrue(model.training.data.customWorkouts.isEmpty)
    }

    func testAWorkoutWithWeightsAlwaysOpensOnTheReadyScreen() throws {
        let model = makeModel()
        XCTAssertTrue(model.training.updateProfile { $0.setEquipment([.dumbbells], at: "home") })
        let rows = CustomWorkout(name: "Rows", items: [CustomItem(exerciseID: "db-row", sets: 3, goal: .reps(10), restSeconds: 60)])
        XCTAssertTrue(model.training.saveCustom(rows))
        // The workout page and the calendar ask to skip it.
        model.start(quick: rows.plan, skipPreview: true, source: .custom(rows.id))
        XCTAssertFalse(try XCTUnwrap(model.activeWorkout).skipPreview)
        model.activeWorkout = nil

        let pushUps = CustomWorkout(name: "Push", items: [CustomItem(exerciseID: "push-up", sets: 3, goal: .reps(10), restSeconds: 30)])
        XCTAssertTrue(model.training.saveCustom(pushUps))
        model.start(quick: pushUps.plan, skipPreview: true, source: .custom(pushUps.id))
        XCTAssertTrue(try XCTUnwrap(model.activeWorkout).skipPreview)
    }

    func testLiveWorkoutTextHasSpanish() throws {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "es", ofType: "lproj"))
        let spanish = try XCTUnwrap(Bundle(path: path))
        for key in ["Get your weights ready", "Nothing is timed or logged until you press Start.", "Rest left", "Walk time left",
                    "reps at %@", "Target RPE %lld out of 10"] {
            XCTAssertNotEqual(spanish.localizedString(forKey: key, value: key, table: nil), key)
        }
    }

    func testSavedWorkoutAndScheduledSessionPrepareWithTheirAssignedEquipment() throws {
        let model = makeModel()
        XCTAssertTrue(model.training.updateProfile {
            $0.setEquipment([.airBike], at: "gym")
            $0.setEquipment([.rower], at: "home")
        })
        let interval = CustomItem(exerciseID: "air-bike", sets: 3, goal: .seconds(30), restSeconds: 30)
        let workout = CustomWorkout(name: "Gym intervals", items: [interval], equipmentLocationID: "gym", kind: .hiit)
        XCTAssertTrue(model.training.saveCustom(workout))
        model.start(quick: workout.plan, source: .custom(workout.id))
        let standalone = try XCTUnwrap(model.activeWorkout)
        XCTAssertEqual(standalone.equipmentLocationID, "gym")
        XCTAssertEqual(standalone.plan.blocks.map(\.exerciseID), ["air-bike"])
        XCTAssertEqual(standalone.kind, .hiit)

        model.activeWorkout = nil
        var data = model.training.data
        let now = Date()
        data.useSavedPlans(now: now, calendar: .current)
        XCTAssertTrue(model.training.replaceAll(with: data))
        let today = TrainingDay(now, calendar: .current).weekday(in: .current)
        let assignment = CustomTrainingPlan.Assignment(kind: .hiit, source: .customWorkout(workout.id))
        let draft = CustomTrainingPlan(name: "Intervals", weekdays: [today: [assignment]])
        XCTAssertTrue(model.training.saveCustomTrainingPlan(draft, replacing: nil, activate: true, now: now))

        let session = try XCTUnwrap(model.training.data.scheduledSession(on: now)?.session)
        XCTAssertEqual(session.equipmentLocationID, "gym")
        guard case .session = model.dailyRecommendation(now: now).primary else {
            return XCTFail("Today should prepare the workout at the assigned gym")
        }
        let watch = WatchContext.make(from: model.training.data, now: now, includesBuiltInWorkouts: false)
        XCTAssertEqual(watch.programWorkout(on: now)?.plan.blocks.map(\.exerciseID), ["air-bike"])
        XCTAssertEqual(watch.quick.first?.equipmentLocationID, "gym")

        model.start(session)
        XCTAssertEqual(model.activeWorkout?.equipmentLocationID, "gym")
        XCTAssertEqual(model.activeWorkout?.plan.blocks.map(\.exerciseID), ["air-bike"])
    }

    func testFlaggedWorkoutCanUseOriginalMovementsWithoutChangingProfile() throws {
        let model = makeModel()
        XCTAssertTrue(model.training.updateProfile {
            $0.lowImpact = true
            $0.lowSpinalLoad = true
            $0.equipment = [.barbell]
        })
        let plan = WorkoutPlan(title: "Strength", blocks: [
            .straightSets("jump-squat", count: 1, target: .reps(8), recovery: .none),
            .straightSets("barbell-deadlift", count: 1, target: .reps(6), recovery: .none)
        ])
        model.start(quick: plan)
        let adapted = try XCTUnwrap(model.activeWorkout)
        XCTAssertNotEqual(adapted.plan.blocks.map(\.exerciseID), plan.blocks.map(\.exerciseID))
        let original = try XCTUnwrap(model.selectOriginalMovements(true, requestID: adapted.id))
        XCTAssertEqual(original.plan.blocks, plan.blocks)
        XCTAssertTrue(original.equipmentCanStart == true)
        XCTAssertTrue(model.training.profile.lowImpact && model.training.profile.lowSpinalLoad)
        let restored = try XCTUnwrap(model.selectOriginalMovements(false, requestID: adapted.id))
        XCTAssertEqual(restored.plan.blocks, adapted.plan.blocks)
    }

    func testMovementSettingsUpdateTheSameSavedSessionOnPhoneAndWatch() throws {
        let model = makeModel()
        let plan = WorkoutPlan(title: "Strength", blocks: [
            .straightSets("jump-squat", count: 1, target: .reps(8), recovery: .none),
            .straightSets("barbell-deadlift", count: 1, target: .reps(6), recovery: .none)
        ])
        let session = ProgramSession(kind: .strengthA, plan: plan)
        var data = TrainingData()
        data.profile.equipment = [.barbell]
        data.program = Program(title: "Plan", weeks: [ProgramWeek(number: 1, isDeload: false, sessions: [session])])
        XCTAssertTrue(model.training.replaceAll(with: data))

        XCTAssertTrue(model.training.updateProfile {
            $0.lowImpact = true
            $0.lowSpinalLoad = true
        })
        model.start(session)
        let adapted = try XCTUnwrap(model.activeWorkout)
        XCTAssertEqual(adapted.lowImpactChanges.map(\.from), ["jump-squat"])
        XCTAssertEqual(adapted.spinalLoadChanges?.map(\.from), ["barbell-deadlift"])
        let watchAdapted = try XCTUnwrap(WatchContext.make(from: model.training.data).next)
        XCTAssertEqual(watchAdapted.plan.blocks, adapted.plan.blocks)
        XCTAssertEqual(watchAdapted.appliedMovementReplacements, [.highImpact, .spinalLoad])

        model.activeWorkout = nil
        XCTAssertTrue(model.training.updateProfile {
            $0.lowImpact = false
            $0.lowSpinalLoad = false
        })
        model.start(session)
        let restored = try XCTUnwrap(model.activeWorkout)
        let watchRestored = try XCTUnwrap(WatchContext.make(from: model.training.data).next)
        XCTAssertEqual(restored.plan.blocks, plan.blocks)
        XCTAssertEqual(watchRestored.plan.blocks, plan.blocks)
        XCTAssertNil(watchRestored.appliedMovementReplacements)
        XCTAssertEqual(adapted.programSessionID, restored.programSessionID)
        XCTAssertEqual(adapted.programTargets?.positionsByBlock, restored.programTargets?.positionsByBlock)
        XCTAssertEqual(model.training.data.program, data.program)
    }

    func testScheduledStrengthPreviewAndLaunchUseSavedJacksReplacementAtCurrentLocation() throws {
        let model = makeModel()
        let now = Date()
        let source = "jumping-jacks"
        let replacement = "air-bike"
        let warmUp = PlannedBlock(source, section: .warmUp,
                                  sets: [PlannedSet(.duration(seconds: 60), recovery: .rest(15))])
        let original = WorkoutPlan(title: "Strength A · Week 1", blocks: [
            warmUp, PlannedBlock("push-up", sets: [PlannedSet(.reps(8))])
        ])
        let adapted = LowImpact.adjust(original).plan
        var older = adapted
        older.blocks[0].movementSourceID = nil
        for savedPlan in [original, adapted, older] {
            var data = TrainingData()
            data.profile.planDuration = .ongoing
            data.profile.lowImpact = true
            data.profile.setEquipment([.airBike], at: "gym")
            ExerciseReplacementMode.lowImpact.save(replacement, for: source, in: &data.profile)
            let session = ProgramSession(kind: .strengthA, plan: savedPlan)
            let program = Program(title: "Plan", weeks: [ProgramWeek(number: 1, isDeload: false, sessions: [session])])
            data.program = program
            let day = TrainingDay(now, calendar: .current).adding(1, calendar: .current)
            data.trainingSchedule = TrainingSchedule(programID: program.id, weekdays: [2, 4, 6],
                entries: [.init(id: session.id, kind: session.kind, day: day)], updatedAt: now)
            XCTAssertTrue(model.training.replaceAll(with: data))
            model.training.retryLoad()

            let loaded = try XCTUnwrap(model.training.data.program?.weeks.first?.sessions.first)
            let loadedSchedule = try XCTUnwrap(model.training.data.activeSchedule)
            let sourcePlan = model.training.log.prescription(for: loaded).plan
            let preview = model.previewPrescription(for: sourcePlan)
            model.start(loaded)
            let launch = try XCTUnwrap(model.activeWorkout)
            XCTAssertEqual(preview.plan.blocks.first?.exerciseID, LowImpact.stepJacks)
            XCTAssertEqual(preview.plan.blocks, launch.plan.blocks)
            XCTAssertEqual(preview.lowImpactChanges, launch.lowImpactChanges)
            XCTAssertEqual(preview.lowImpactChanges, [
                .init(from: source, to: LowImpact.stepJacks, unavailablePreferredReplacement: replacement)
            ])

            let gym = try XCTUnwrap(model.selectWorkoutEquipment("gym", requestID: launch.id))
            XCTAssertEqual(gym.plan.blocks.first?.exerciseID, replacement)
            XCTAssertNil(gym.lowImpactChanges.first?.unavailablePreferredReplacement)
            XCTAssertEqual(gym.programTargets, launch.programTargets)

            model.activeWorkout = nil
            XCTAssertTrue(model.training.updateProfile { $0.equipment.insert(.airBike) })
            let updatedPreview = model.previewPrescription(for: sourcePlan)
            model.start(loaded)
            let updatedLaunch = try XCTUnwrap(model.activeWorkout)
            XCTAssertEqual(updatedPreview.plan.blocks.first?.exerciseID, replacement)
            XCTAssertEqual(updatedPreview.plan.blocks.first?.sets, warmUp.sets)
            XCTAssertEqual(updatedPreview.plan.blocks, updatedLaunch.plan.blocks)
            XCTAssertEqual(updatedPreview.lowImpactChanges, updatedLaunch.lowImpactChanges)
            XCTAssertEqual(updatedLaunch.programTargets, launch.programTargets)
            XCTAssertEqual(model.training.data.program, program)
            XCTAssertEqual(model.training.data.activeSchedule, loadedSchedule)
            model.activeWorkout = nil
        }
    }

    func testEquipmentLocationsIsolatedAcrossProfiles() throws {
        let model = makeModel()
        let owner = model.household.active
        let guest = try XCTUnwrap(model.household.add(name: "Guest"))
        XCTAssertTrue(model.training.updateProfile { $0.setDefaultEquipmentLocation("gym") })

        model.switchPerson(to: guest)
        XCTAssertEqual(model.training.profile.defaultEquipmentLocationID, EquipmentLocation.homeID)
        XCTAssertTrue(model.training.updateProfile { $0.setEquipment([.bands], at: "travel") })
        model.switchPerson(to: owner)
        XCTAssertEqual(model.training.profile.defaultEquipmentLocationID, "gym")
        XCTAssertEqual(model.training.profile.equipmentLocation("travel")?.equipment, [])
        model.switchPerson(to: guest)
        XCTAssertEqual(model.training.profile.equipmentLocation("travel")?.equipment, [.bands])
    }

    func testTemporaryEquipmentSwitchPreservesProgramAndRemainingPositions() throws {
        let model = makeModel()
        let plan = WorkoutPlan(title: "Strength", blocks: [
            .straightSets("barbell-bench-press", count: 3, target: .reps(10), recovery: .none)
        ])
        let session = ProgramSession(kind: .strengthA, plan: plan)
        var data = TrainingData()
        data.profile.setDefaultEquipmentLocation("gym")
        data.profile.setEquipment([.barbell, .barbellRack, .bench], at: "gym")
        data.program = Program(title: "Plan", weeks: [ProgramWeek(number: 1, isDeload: false, sessions: [session])])
        XCTAssertTrue(model.training.replaceAll(with: data))

        model.start(session)
        let gym = try XCTUnwrap(model.activeWorkout)
        XCTAssertEqual(gym.plan, plan)
        let travel = try XCTUnwrap(model.selectWorkoutEquipment("travel", requestID: gym.id))
        XCTAssertEqual(travel.id, gym.id)
        XCTAssertEqual(travel.programSessionID, session.id)
        XCTAssertEqual(travel.programTargets?.positionsByBlock, gym.programTargets?.positionsByBlock)
        XCTAssertEqual(travel.programTargets?.adapted, true)
        XCTAssertEqual(travel.equipmentChanges?.first?.from, "barbell-bench-press")
        var travelProfile = data.profile
        travelProfile.equipment = []
        XCTAssertTrue(WorkoutRequirements(plan: travel.plan, profile: travelProfile).fitsEquipment)
        XCTAssertEqual(model.training.data.program, data.program)
        XCTAssertEqual(model.training.profile.defaultEquipmentLocationID, "gym")
        XCTAssertEqual(model.selectWorkoutEquipment("gym", requestID: gym.id)?.plan, plan)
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

    func testFinishRecordsOnlyWorkoutsWithCompletedSets() async {
        let model = makeModel()
        let plan = WorkoutPlan(title: "Test", blocks: [.straightSets("push-up", count: 2, target: .reps(5), recovery: .none)])

        var skipped = WorkoutEngine(plan: plan)
        skipped.start(at: Date())
        skipped.end(at: Date())
        model.start(quick: plan)
        guard let preview = model.activeWorkout else { return XCTFail("Expected workout") }
        guard case .noSets = await model.saveFinishedWorkout(skipped, request: preview) else {
            return XCTFail("Expected no sets")
        }
        model.activeWorkout = nil
        XCTAssertTrue(model.training.data.workouts.isEmpty)

        var done = WorkoutEngine(plan: plan)
        let start = Date()
        done.start(at: start)
        done.completeSet(SetResult(reps: 5), at: start + 20)
        done.completeSet(SetResult(reps: 5), at: start + 40)
        let session = ProgramSession(kind: .strengthA, plan: plan)
        model.start(session)
        guard let workout = model.activeWorkout else { return XCTFail("Expected workout") }
        guard case .saved = await model.saveFinishedWorkout(done, request: workout) else {
            return XCTFail("Expected saved workout")
        }
        XCTAssertEqual(model.training.data.workouts.count, 1)
        XCTAssertEqual(model.training.data.workouts.first?.programSessionID, session.id)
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

    func testFailedWorkoutWriteCanBeRetriedFromSummary() async throws {
        let model = makeModel()
        XCTAssertTrue(model.training.completeOnboarding(profile: TrainingProfile()))
        let obstacle = folder.appendingPathComponent("training.json.previous")
        try FileManager.default.createDirectory(at: obstacle, withIntermediateDirectories: false)
        let plan = WorkoutPlan(title: "Test", blocks: [.straightSets("push-up", count: 1, target: .reps(5), recovery: .none)])
        let start = Date()
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: start)
        engine.completeSet(SetResult(reps: 5), at: start + 20)

        model.start(quick: plan)
        let request = try XCTUnwrap(model.activeWorkout)
        guard case .failed = await model.saveFinishedWorkout(engine, request: request, at: start + 20) else {
            return XCTFail("Expected a storage failure")
        }
        XCTAssertTrue(model.training.data.workouts.isEmpty)
        XCTAssertEqual(try model.training.workoutCheckpointFile.load()?.request.id, request.id)
        try FileManager.default.removeItem(at: obstacle)

        let restarted = makeModel()
        restarted.resumeWorkout()
        let checkpoint = try XCTUnwrap(restarted.resumedWorkout)
        XCTAssertTrue(checkpoint.engine.isFinished)
        guard case .saved = await restarted.saveFinishedWorkout(checkpoint.engine, request: checkpoint.request, at: start + 30) else {
            return XCTFail("Expected recovered workout to save")
        }
        XCTAssertEqual(makeModel().training.data.workouts.map(\.id), [request.id])
        XCTAssertNil(try restarted.training.workoutCheckpointFile.load())
    }

    func testStartingBenchmarkSessionOpensBenchmarkFlow() {
        let model = makeModel()
        let session = ProgramSession(kind: .benchmark, plan: FitnessBenchmark.plan())
        model.start(session)
        XCTAssertNil(model.activeWorkout)
        XCTAssertEqual(model.benchmark?.programSessionID, session.id)
        model.benchmark = nil

        let strength = ProgramSession(kind: .strengthA, plan: QuickWorkouts.all(equipment: [])[0])
        model.start(strength)
        XCTAssertEqual(model.activeWorkout?.programSessionID, strength.id)
    }

    func testTimedWorkoutRelaunchFreezesClockAndRetainsCompletedSet() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let original = makeModel()
        let plan = WorkoutPlan(title: "Timed", blocks: [
            .straightSets("plank", count: 2, target: .duration(seconds: 30), recovery: .rest(15))
        ])
        original.start(quick: plan)
        let request = try XCTUnwrap(original.activeWorkout)
        var engine = WorkoutEngine(plan: request.plan)
        engine.start(at: start)
        engine.tick(now: start + 30)
        XCTAssertNil(original.checkpointWorkout(engine, request: request, at: start + 35))

        let restarted = makeModel()
        guard case .available(let recovery) = restarted.workoutRecovery else {
            return XCTFail("Expected checkpoint after rebuilding the app model")
        }
        XCTAssertEqual(recovery.completedSets, 1)
        XCTAssertEqual(recovery.request.id, request.id)
        restarted.start(quick: plan)
        XCTAssertNil(restarted.activeWorkout)
        restarted.resumeWorkout()
        XCTAssertEqual(restarted.activeWorkout?.id, request.id)

        var restored = try XCTUnwrap(restarted.resumedWorkout).pausedEngine()
        let restartTime = start + 3_635
        restored.tick(now: restartTime)
        XCTAssertEqual(restored.log, engine.log)
        XCTAssertEqual(restored.activeSeconds(at: restartTime), 35)
        XCTAssertEqual(restored.remainingSeconds(at: restartTime), 10)
        restored.resume(at: restartTime)
        restored.tick(now: restartTime + 10)
        XCTAssertEqual(restored.currentPosition, WorkoutPosition(block: 0, set: 1))
        XCTAssertEqual(restored.remainingSeconds(at: restartTime + 10), 30)
    }

    func testRecoveryCanSaveCompletedSetsAndNeverReplaySavedCheckpoint() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let original = makeModel()
        let plan = WorkoutPlan(title: "Strength", blocks: [
            .straightSets("push-up", count: 3, target: .reps(5), recovery: .rest(30))
        ])
        let session = ProgramSession(kind: .strengthA, plan: plan)
        original.start(session)
        let request = try XCTUnwrap(original.activeWorkout)
        var engine = WorkoutEngine(plan: request.plan)
        engine.start(at: start)
        engine.completeSet(SetResult(reps: 5), at: start + 10)
        engine.pause(at: start + 15)
        let checkpointError = await original.checkpointWorkoutInBackground(engine, request: request, at: start + 40)
        XCTAssertNil(checkpointError)
        let restarted = makeModel()
        restarted.resumeWorkout(saveCompletedSets: true)
        let checkpoint = try XCTUnwrap(restarted.resumedWorkout)
        XCTAssertEqual(checkpoint.engine.summary?.activeSeconds, 15)
        XCTAssertEqual(checkpoint.engine.summary?.completedSets, 1)
        XCTAssertEqual(checkpoint.engine.summary?.endedEarly, true)
        guard case .saved = await restarted.saveFinishedWorkout(checkpoint.engine, request: request, at: start + 600) else {
            return XCTFail("Expected completed sets to save")
        }
        guard case .saved = await restarted.saveFinishedWorkout(checkpoint.engine, request: request, at: start + 601) else {
            return XCTFail("Expected a duplicate save to succeed without replay")
        }
        let lateCheckpointError = await restarted.checkpointWorkoutInBackground(engine, request: request, at: start + 602)
        XCTAssertNil(lateCheckpointError)
        XCTAssertNil(try restarted.training.workoutCheckpointFile.load())
        XCTAssertEqual(restarted.training.data.workouts.count, 1)
        XCTAssertEqual(restarted.training.data.workouts.first?.programSessionID, session.id)
        XCTAssertNil(try restarted.training.workoutCheckpointFile.load())

        try restarted.training.workoutCheckpointFile.save(checkpoint)
        let relaunchedAfterSave = makeModel()
        XCTAssertEqual(relaunchedAfterSave.workoutRecovery, .none)
        XCTAssertEqual(relaunchedAfterSave.training.data.workouts.map(\.id), [request.id])
        XCTAssertNil(try relaunchedAfterSave.training.workoutCheckpointFile.load())
    }

    func testCheckpointBelongsToItsProfileAndDiscardClearsOnlyThatProfile() throws {
        let model = makeModel()
        let guest = try XCTUnwrap(model.household.add(name: "Guest"))
        let owner = model.household.active
        let plan = WorkoutPlan(title: "Personal", blocks: [
            .straightSets("push-up", count: 2, target: .reps(8), recovery: .none)
        ])
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        model.start(quick: plan)
        let request = try XCTUnwrap(model.activeWorkout)
        var engine = WorkoutEngine(plan: request.plan)
        engine.start(at: start)
        let ownerFile = model.training.workoutCheckpointFile
        XCTAssertNil(model.checkpointWorkout(engine, request: request, at: start + 5))
        let checkpoint = try XCTUnwrap(ownerFile.load())
        model.activeWorkout = nil

        model.switchPerson(to: guest)
        XCTAssertEqual(model.workoutRecovery, .none)
        try model.training.workoutCheckpointFile.save(checkpoint)
        model.refreshWorkoutRecovery()
        XCTAssertEqual(model.workoutRecovery, .unreadable)
        model.discardWorkout()
        XCTAssertEqual(model.workoutRecovery, .none)
        XCTAssertNotNil(try ownerFile.load())

        model.switchPerson(to: owner)
        XCTAssertEqual(model.workoutRecovery, .available(checkpoint))
        model.discardWorkout()
        XCTAssertNil(try ownerFile.load())
        XCTAssertTrue(model.training.data.workouts.isEmpty)
    }

    func testCorruptAndUnsupportedCheckpointArePreservedUntilDiscard() throws {
        let model = makeModel()
        let file = model.training.workoutCheckpointFile
        let plan = WorkoutPlan(title: "Unsupported", blocks: [
            .straightSets("plank", count: 1, target: .duration(seconds: 30), recovery: .none)
        ])
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: start)
        let newer = WorkoutCheckpoint(version: 999, profile: .owner, request: .init(plan: plan),
                                      engine: engine, savedAt: start)
        try file.save(newer)

        for bytes in [try Data(contentsOf: file.url), Data("broken checkpoint".utf8)] {
            try bytes.write(to: file.url, options: .atomic)
            model.refreshWorkoutRecovery()
            XCTAssertEqual(model.workoutRecovery, .unreadable)
            model.start(quick: plan)
            XCTAssertNil(model.activeWorkout)
            XCTAssertEqual(try Data(contentsOf: file.url), bytes)
            model.discardWorkout()
            XCTAssertEqual(model.workoutRecovery, .none)
        }
    }

    func testOneSceneOwnsWorkoutPresentation() {
        let model = makeModel()
        let first = UUID(), second = UUID()
        model.start(quick: QuickWorkouts.justFive)
        model.claimWorkoutPresentation(for: first)
        model.claimWorkoutPresentation(for: second)
        XCTAssertEqual(model.workoutPresenter, first)
        model.activeWorkout = nil
        XCTAssertNil(model.workoutPresenter)
    }


    func testIntervalRecoveryKeepsAddedSupersetRoundAndTimeCap() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let plan = IntervalWorkouts.amrap([IntervalMove(ExerciseLibrary.ID.airSquat, reps: 10),
                                           IntervalMove(ExerciseLibrary.ID.pushUp, reps: 5)], minutes: 4)
        let original = makeModel()
        original.start(quick: plan)
        let request = try XCTUnwrap(original.activeWorkout)
        var engine = WorkoutEngine(plan: request.plan)
        engine.start(at: start)
        engine.completeSet(SetResult(reps: 10), at: start + 10)
        engine.addRound()
        XCTAssertNil(original.checkpointWorkout(engine, request: request, at: start + 20))
        let restarted = makeModel()
        restarted.resumeWorkout()
        var restored = try XCTUnwrap(restarted.resumedWorkout).pausedEngine()
        let restartTime = start + 600
        XCTAssertTrue(restored.isInSuperset)
        XCTAssertEqual(restored.currentPosition, WorkoutPosition(block: 1, set: 0))
        XCTAssertEqual(restored.plan.totalSets, request.plan.totalSets + 2)
        XCTAssertEqual(restored.capRemainingSeconds(at: restartTime), 220)
        restored.resume(at: restartTime)
        restored.tick(now: restartTime + 220)
        XCTAssertEqual(restored.summary?.activeSeconds, 240)
    }

    func testNewOutdoorWorkoutSavesWithoutRouteTracking() async throws {
        let model = makeModel()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let plan = WorkoutPlan(title: "Walk", blocks: [
            .straightSets(ExerciseLibrary.ID.briskWalk, count: 1, target: .duration(seconds: 30), recovery: .none)
        ])
        model.start(quick: plan)
        let request = try XCTUnwrap(model.activeWorkout)
        var engine = WorkoutEngine(plan: request.plan)
        engine.start(at: start)
        XCTAssertNil(model.checkpointWorkout(engine, request: request, at: start + 10))
        XCTAssertNil(try model.training.workoutCheckpointFile.load()?.route)
        engine.tick(now: start + 30)
        guard case .saved = await model.saveFinishedWorkout(engine, request: request, at: start + 30) else {
            return XCTFail("Expected the walk to save")
        }
        XCTAssertNil(try XCTUnwrap(model.training.data.workouts.first).route)
    }

    func testRecoveredRouteAndHeartRateAreKeptWithFinishedWorkout() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let original = makeModel()
        let plan = WorkoutPlan(title: "Walk", blocks: [
            .straightSets(ExerciseLibrary.ID.briskWalk, count: 1, target: .duration(seconds: 30), recovery: .none)
        ])
        let request = ActiveWorkoutRequest(plan: plan, kind: .cardio)
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: start)
        let points = [
            RoutePoint(latitude: 33, longitude: -112, timestamp: start + 1, horizontalAccuracy: 3, segment: 0),
            RoutePoint(latitude: 33.0001, longitude: -112, timestamp: start + 10, horizontalAccuracy: 3, segment: 0),
            RoutePoint(latitude: 34, longitude: -112, timestamp: start + 620, horizontalAccuracy: 3, segment: 1),
            RoutePoint(latitude: 34.0001, longitude: -112, timestamp: start + 630, horizontalAccuracy: 3, segment: 1)
        ]
        let track = RouteTrack(points: points)
        let samples = [HeartRateSample(date: start + 2, bpm: 110), HeartRateSample(date: start + 8, bpm: 120)]
        try original.training.workoutCheckpointFile.save(WorkoutCheckpoint(
            profile: .owner, request: request, engine: engine, savedAt: start + 20,
            heartRate: samples, route: track, maxHeartRate: 180))
        let restarted = makeModel()
        restarted.resumeWorkout()
        XCTAssertEqual(restarted.resumedWorkout?.route, track)
        XCTAssertEqual(track.movingSeconds, 19)
        var restored = try XCTUnwrap(restarted.resumedWorkout).pausedEngine()
        restored.resume(at: start + 620)
        restored.tick(now: start + 630)
        guard case .saved = await restarted.saveFinishedWorkout(restored, request: request, at: start + 630) else {
            return XCTFail("Expected the resumed walk to save")
        }
        let saved = try XCTUnwrap(restarted.training.data.workouts.first)
        XCTAssertEqual(saved.route, track)
        XCTAssertEqual(saved.heartRate, HeartRateStats(samples: samples))
        XCTAssertEqual(saved.summary.activeSeconds, 30)
        XCTAssertEqual(restored.completedPauses, [DateInterval(start: start + 20, end: start + 620)])
    }


    func testRecoveredEchoPowerAndHeartRateAreSavedTogether() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let original = makeModel()
        let plan = WorkoutPlan(title: "Air bike", blocks: [
            .straightSets("air-bike", count: 1, target: .duration(seconds: 30), recovery: .none)
        ])
        let request = ActiveWorkoutRequest(plan: plan, kind: .cardio)
        let beforePause = EchoPowerSample(date: start + 4, machine: .bike, watts: 140, segment: 0)
        let afterPause = EchoPowerSample(date: start + 64, machine: .bike, watts: 180, segment: 1)
        let heartRate = [HeartRateSample(date: start + 4, bpm: 110)]
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: start)
        engine.echoPowerSamples = [beforePause]
        try original.training.workoutCheckpointFile.save(WorkoutCheckpoint(
            profile: .owner, request: request, engine: engine, savedAt: start + 10, heartRate: heartRate))

        let restarted = makeModel()
        restarted.resumeWorkout()
        var restored = try XCTUnwrap(restarted.resumedWorkout).pausedEngine()
        XCTAssertEqual(restored.echoPowerSamples, [beforePause])
        restored.resume(at: start + 60)
        restored.echoPowerSamples?.append(afterPause)
        restored.tick(now: start + 80)
        guard case .saved = await restarted.saveFinishedWorkout(restored, request: request, at: start + 80) else {
            return XCTFail("Expected the resumed session to save")
        }
        let saved = try XCTUnwrap(makeModel().training.data.workouts.first)
        XCTAssertEqual(saved.echoTrace, EchoWorkoutTrace(power: [beforePause, afterPause], heartRate: heartRate))
    }

    private func game(lasting seconds: TimeInterval, watts: Int = 140, from start: Date) throws -> WorkoutEngine {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Level 1", blocks: [
            PlannedBlock(RogueEchoMachine.bike.exerciseID, sets: [PlannedSet(.maxDuration)]),
        ]))
        engine.start(at: start)
        return try XCTUnwrap(engine.endingGame(at: start + seconds, on: .bike,
                                               totals: FitnessMachineSummary(peakPowerWatts: watts), power: []))
    }

    func testShortGameIsSavedAsOneWorkout() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000), id = UUID()
        let model = makeModel()
        XCTAssertNil(model.gameWorkout(try game(lasting: 30, watts: 0, from: start), id: id))
        let short = try XCTUnwrap(model.gameWorkout(try game(lasting: 12, from: start), id: id))
        for _ in 1...2 {
            guard case .saved = await model.saveGameWorkout(short) else { return XCTFail("Expected the game to save") }
        }
        await model.saveInterruptedGames()
        let workouts = makeModel().training.data.workouts
        XCTAssertEqual(workouts.map(\.id), [id])
        XCTAssertEqual(workouts.first?.kind, .cardio)
        XCTAssertEqual(workouts.first?.summary.activeSeconds, 12)
        let left = await GameWorkoutFiles(folder: model.training.gameWorkoutsFolder).load()
        XCTAssertTrue(left.isEmpty)
    }

    func testGameCutOffByTheAppClosingIsSavedOnce() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000), id = UUID()
        let playing = makeModel()
        let early = try XCTUnwrap(playing.gameWorkout(try game(lasting: 30, from: start), id: id))
        playing.keepOpenGame(early, inBackground: true)
        playing.keepOpenGame(try XCTUnwrap(playing.gameWorkout(try game(lasting: 50, from: start), id: id)), inBackground: false)
        // The game is still on screen.
        await playing.saveInterruptedGames()
        XCTAssertTrue(playing.training.data.workouts.isEmpty)

        let relaunched = makeModel()
        await relaunched.saveInterruptedGames()
        await relaunched.saveInterruptedGames()
        XCTAssertEqual(relaunched.training.data.workouts.map(\.id), [id])
        XCTAssertEqual(relaunched.training.data.workouts.first?.summary.activeSeconds, 50)

        // A deleted game stays deleted.
        relaunched.training.deleteWorkout(id: id)
        relaunched.keepOpenGame(early, inBackground: false)
        let last = makeModel()
        await last.saveInterruptedGames()
        XCTAssertTrue(last.training.data.workouts.isEmpty)
    }

    func testFinishingRemainingExercisesFromSummaryAdvancesProgramOnce() async throws {
        let plan = WorkoutPlan(title: "Test", blocks: [
            .straightSets("push-up", count: 2, target: .reps(5), recovery: .none)
        ])
        let model = makeModel()
        let a = ProgramSession(kind: .strengthA, plan: plan)
        let b = ProgramSession(kind: .strengthB, plan: plan)
        var data = TrainingData()
        data.program = Program(title: "Test", weeks: [ProgramWeek(number: 1, isDeload: false, sessions: [a, b])])
        XCTAssertTrue(model.training.replaceAll(with: data))
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        model.start(a)
        let request = try XCTUnwrap(model.activeWorkout)
        var engine = WorkoutEngine(plan: request.plan)
        engine.start(at: date)
        engine.completeSet(SetResult(reps: 5), at: date + 10)
        engine.end(at: date + 15)
        guard case .saved = await model.saveFinishedWorkout(engine, request: request, at: date + 15) else {
            return XCTFail("Partial work should save")
        }
        XCTAssertEqual(model.remainingSession(after: request)?.id, a.id)
        model.finishRemainingExercises(in: a)
        let continued = try XCTUnwrap(model.activeWorkout)
        XCTAssertNotEqual(continued.id, request.id)
        XCTAssertEqual(continued.plan.totalSets, 1)
        var remainder = WorkoutEngine(plan: continued.plan)
        remainder.start(at: date + 60)
        remainder.completeSet(SetResult(reps: 5), at: date + 70)
        guard case .saved = await model.saveFinishedWorkout(remainder, request: continued, at: date + 70) else {
            return XCTFail("Continuation should save")
        }
        XCTAssertEqual(model.training.log.completedSessionIDs, [a.id])
        XCTAssertEqual(model.training.log.nextSession(in: try XCTUnwrap(data.program))?.session.id, b.id)
        XCTAssertEqual(model.training.data.workouts.reduce(0) { $0 + $1.summary.completedSets }, 2)
        XCTAssertEqual(model.training.data.workouts.reduce(0) { $0 + $1.summary.activeSeconds }, 25)
    }


    func testScheduledRetestAdvancesOnlyAfterResultsAreSaved() async throws {
        let model = makeModel()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let plan = WorkoutPlan(title: "Re-test", blocks: [
            .straightSets("push-up", count: 1, target: .reps(5), recovery: .none)
        ])
        let session = ProgramSession(kind: .benchmark, plan: plan)
        var data = TrainingData()
        data.program = Program(title: "Test", weeks: [ProgramWeek(number: 4, isDeload: false, sessions: [session])],
                               level: .foundations)
        XCTAssertTrue(model.training.replaceAll(with: data))
        model.start(session)
        let request = try XCTUnwrap(model.benchmark)
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: date)
        engine.completeSet(SetResult(reps: 5), at: date + 10)
        guard case .saved = await model.saveBenchmarkWorkout(engine, request: request) else {
            return XCTFail("Expected benchmark activity to save")
        }
        XCTAssertEqual(model.training.log.programStatus(for: session.id), .partial)
        XCTAssertEqual(model.training.log.nextSession(in: try XCTUnwrap(data.program))?.session.id, session.id)
        let result = BenchmarkResult(date: date, pushUps: 5, plankSeconds: 30, squatsIn60: 15, runWalkMeters: 1600)
        XCTAssertTrue(model.training.recordBenchmark(result, goalMinutes: 30, scheduledWorkoutID: request.id))
        XCTAssertTrue(model.training.log.completedSessionIDs.contains(session.id))
        XCTAssertEqual(model.training.currentLevel, .build)
    }


    func testWorkoutFavoritesPersistAcrossLoadsAndStayWithTheirProfile() throws {
        let model = makeModel()
        let owner = model.household.active
        let guest = try XCTUnwrap(model.household.add(name: "Guest"))
        let custom = CustomWorkout(name: "Favorite strength", items: [
            CustomItem(exerciseID: "push-up", sets: 2, goal: .reps(5), restSeconds: 20)
        ])
        XCTAssertTrue(model.training.saveCustom(custom))
        XCTAssertTrue(model.training.setWorkoutFavorite(.custom(custom.id), isFavorite: true))
        XCTAssertTrue(model.training.setWorkoutFavorite(.builtIn(.core), isFavorite: true))
        model.switchPerson(to: guest)
        XCTAssertTrue(model.training.data.favoriteWorkoutIDs.isEmpty)
        XCTAssertTrue(model.training.setWorkoutFavorite(.interval(.tabata), isFavorite: true))
        XCTAssertEqual(try model.household.trainingFile(for: guest).load()?.favoriteWorkoutIDs, [.interval(.tabata)])

        model.switchPerson(to: owner)
        XCTAssertEqual(model.training.data.favoriteWorkoutIDs, [.custom(custom.id), .builtIn(.core)])
        model.training.deleteCustom(id: custom.id)
        XCTAssertFalse(model.training.data.favoriteWorkoutIDs.contains(.custom(custom.id)))
        XCTAssertFalse(model.training.setWorkoutFavorite(.custom(custom.id), isFavorite: true))
        XCTAssertEqual(makeModel().training.data.favoriteWorkoutIDs, [.builtIn(.core)])
    }

    func testRepeatUsesSavedInputsAndCreatesANewWorkoutWithoutProgramCredit() async throws {
        let model = makeModel()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let plan = WorkoutPlan(title: "Recorded strength", blocks: [
            .straightSets("goblet-squat", count: 1, target: .reps(8), recovery: .none)
        ])
        let session = ProgramSession(kind: .strengthA, plan: plan)
        model.start(session)
        let request = try XCTUnwrap(model.activeWorkout)
        var engine = WorkoutEngine(plan: request.plan)
        engine.start(at: date)
        engine.completeSet(SetResult(reps: 7, weight: 20), at: date + 20)
        guard case .saved = await model.saveFinishedWorkout(engine, request: request, at: date + 20) else {
            return XCTFail("Expected the original workout to save")
        }
        model.activeWorkout = nil
        XCTAssertTrue(model.training.updateProfile { $0.units = .metric })

        let relaunched = makeModel()
        let history = TrainingHistory(log: relaunched.training.log)
        guard case .app(let original)? = history.matching(.init(query: "Recorded strength")).first?.entry else {
            return XCTFail("Expected to find the original workout in training history")
        }
        let recent = try XCTUnwrap(RecentWorkout(original))
        XCTAssertFalse(recent.reconstructed)
        XCTAssertEqual(recent.workout.id, request.id)
        relaunched.repeatWorkout(recent)
        let repeated = try XCTUnwrap(relaunched.activeWorkout)
        XCTAssertNotEqual(repeated.id, request.id)
        XCTAssertNil(repeated.programSessionID)
        XCTAssertNil(repeated.challengeDay)
        XCTAssertEqual(repeated.prefersSavedInputs, true)
        XCTAssertEqual(repeated.plan.blocks.first?.sets.first?.target, .reps(7))
        XCTAssertEqual(repeated.plan.blocks.first?.sets.first?.weight, 9.1)

        var repetition = WorkoutEngine(plan: repeated.plan)
        repetition.start(at: date + 120)
        repetition.completeSet(SetResult(reps: 7, weight: 9.1), at: date + 140)
        guard case .saved = await relaunched.saveFinishedWorkout(repetition, request: repeated, at: date + 140) else {
            return XCTFail("Expected the repeat to save")
        }
        XCTAssertEqual(Set(relaunched.training.data.workouts.map(\.id)), [request.id, repeated.id])
        XCTAssertEqual(relaunched.training.log.completedSessionIDs, [session.id])
    }


    func testTodaySiriAndWidgetShareTheTimeBudgetRecommendation() throws {
        let model = makeModel()
        let date = Date()
        let plan = WorkoutPlan(title: "Long workout", blocks: [
            .straightSets("push-up", count: 1, target: .duration(seconds: 1200), recovery: .none)
        ])
        let session = ProgramSession(kind: .strengthA, plan: plan)
        var data = TrainingData()
        data.hasCompletedOnboarding = true
        data.benchmarks = [BenchmarkResult(date: date, pushUps: 5, plankSeconds: 30, squatsIn60: 15, runWalkMeters: 1500)]
        data.program = Program(title: "Plan", weeks: [ProgramWeek(number: 1, isDeload: false, sessions: [session])])
        XCTAssertTrue(model.training.replaceAll(with: data))
        model.updateCoachTimeBudget(5)
        let primary = model.dailyRecommendation().primary
        guard case .routine(let routine) = primary else { return XCTFail("Expected short routine") }
        XCTAssertEqual(model.coachWidgetSnapshot()?.nextWorkout, CoachCopy.title(primary))
        model.startTodaysWorkout()
        XCTAssertEqual(model.activeWorkout?.workoutSource, routine.source)
        XCTAssertNil(model.activeWorkout?.programSessionID)
        XCTAssertTrue(model.training.data.workouts.isEmpty)

        model.activeWorkout = nil
        let owner = model.household.active
        let guest = try XCTUnwrap(model.household.add(name: "Guest"))
        model.switchPerson(to: guest)
        XCTAssertNil(model.coachTimeBudget)
        XCTAssertNil(model.coachWidgetSnapshot())
        model.switchPerson(to: owner)
        XCTAssertEqual(model.coachTimeBudget?.value(on: date), 5)
        XCTAssertNil(model.coachTimeBudget?.value(on: date + 86_400))
    }


    func testTrainingReminderPreviewsOnlyItsMatchingSession() throws {
        let model = makeModel()
        let plan = ZoneTwo.make(exerciseID: ExerciseLibrary.ID.briskWalk, minutes: 30)
        let session = ProgramSession(kind: .zoneTwo, plan: plan)
        var data = TrainingData()
        data.hasCompletedOnboarding = true
        data.benchmarks = [BenchmarkResult(date: Date(), pushUps: 5, plankSeconds: 30, squatsIn60: 15, runWalkMeters: 1500)]
        data.program = Program(title: "Plan", weeks: [ProgramWeek(number: 1, isDeload: false, sessions: [session])])
        XCTAssertTrue(model.training.replaceAll(with: data))
        model.selectedTab = .settings

        model.startTodaysWorkout(matching: UUID())
        XCTAssertEqual(model.selectedTab, .today)
        XCTAssertNil(model.activeWorkout)

        model.startTodaysWorkout(matching: session.id)
        let request = try XCTUnwrap(model.activeWorkout)
        XCTAssertEqual(request.programSessionID, session.id)
        XCTAssertFalse(request.skipPreview)
        XCTAssertTrue(model.training.data.workouts.isEmpty)

        model.startTodaysWorkout(matching: session.id)
        XCTAssertEqual(model.activeWorkout?.id, request.id)
    }

    func testSiriAndTodayPreviewTheSameShortenedSession() throws {
        let model = makeModel()
        let date = Date()
        model.health.customMaxHeartRate = 180
        let plan = ZoneTwo.make(exerciseID: ExerciseLibrary.ID.briskWalk, minutes: 30)
        let scheduled = ProgramSession(kind: .zoneTwo, plan: plan)
        var data = TrainingData()
        data.hasCompletedOnboarding = true
        data.benchmarks = [BenchmarkResult(date: date, pushUps: 5, plankSeconds: 30, squatsIn60: 15, runWalkMeters: 1500)]
        data.program = Program(title: "Plan", weeks: [ProgramWeek(number: 1, isDeload: false, sessions: [scheduled])])
        XCTAssertTrue(model.training.replaceAll(with: data))
        model.updateCoachTimeBudget(15)
        let recommendation = model.dailyRecommendation()
        guard case .shortened(let session, let indoors, let minutes) = recommendation.primary else {
            return XCTFail("Expected the shortened scheduled session")
        }
        XCTAssertEqual(session.scheduled.id, scheduled.id)
        XCTAssertFalse(indoors)
        XCTAssertEqual(minutes, 15)
        XCTAssertEqual(model.coachWidgetSnapshot()?.nextWorkout, CoachCopy.title(recommendation.primary))
        model.startTodaysWorkout()
        let request = try XCTUnwrap(model.activeWorkout)
        XCTAssertFalse(request.skipPreview)
        XCTAssertEqual(request.programSessionID, scheduled.id)
        XCTAssertEqual(request.plan.targetZone, ZoneTwo.zone)
        XCTAssertEqual(request.zoneRange, HeartRateRange(zone: ZoneTwo.zone, maxHeartRate: 180))
        XCTAssertEqual(WorkoutEstimate.seconds(for: request.plan), 900)
        XCTAssertEqual(model.training.data.program?.weeks.first?.sessions.first?.plan, plan)

        XCTAssertNil(model.selectWorkoutDuration(10, requestID: request.id))
        XCTAssertEqual(model.activeWorkout, request)
        XCTAssertNotNil(model.durationFallback(within: 5))
        let restored = try XCTUnwrap(model.selectWorkoutDuration(nil, requestID: request.id))
        XCTAssertEqual(restored.plan, plan)
        XCTAssertNil(restored.durationSelection)
    }


    func testSavedWorkoutFeedbackCanBeEditedAndRemovedAcrossRelaunches() async throws {
        let model = makeModel()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let plan = WorkoutPlan(title: "Test", blocks: [
            .straightSets("push-up", count: 1, target: .reps(5), recovery: .none)
        ])
        model.start(quick: plan)
        let request = try XCTUnwrap(model.activeWorkout)
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: date)
        engine.completeSet(SetResult(reps: 5), at: date + 15)
        guard case .saved = await model.saveFinishedWorkout(engine, request: request, at: date + 15) else {
            return XCTFail("Expected a saved workout")
        }
        XCTAssertTrue(model.training.setWorkoutFeedback(.init(difficulty: .tooEasy, exertion: 5,
                                                              discomfort: [.wrist], notes: "  Tight wrist  "),
                                                        for: request.id, now: date + 30))
        let relaunched = makeModel()
        let original = try XCTUnwrap(relaunched.training.data.workouts.first)
        let first = try XCTUnwrap(relaunched.training.data.workoutFeedback[request.id])
        XCTAssertEqual(first.feedback?.notes, "Tight wrist")
        XCTAssertEqual(first.feedback?.discomfort, [.wrist])
        XCTAssertTrue(relaunched.training.setWorkoutFeedback(.init(difficulty: .justRight), for: request.id, now: date + 30))
        XCTAssertEqual(makeModel().training.data.workouts, [original])
        XCTAssertEqual(makeModel().training.data.workoutFeedback[request.id]?.feedback?.difficulty, .justRight)

        let owner = relaunched.household.active
        let guest = try XCTUnwrap(relaunched.household.add(name: "Guest"))
        relaunched.switchPerson(to: guest)
        XCTAssertTrue(relaunched.training.data.workoutFeedback.isEmpty)
        XCTAssertFalse(relaunched.training.setWorkoutFeedback(.init(difficulty: .tooHard), for: request.id))
        relaunched.switchPerson(to: owner)
        XCTAssertTrue(relaunched.training.setWorkoutFeedback(nil, for: request.id, now: date + 30))
        let afterRemoval = makeModel()
        XCTAssertEqual(afterRemoval.training.data.workouts.map(\.id), [request.id])
        XCTAssertNotNil(afterRemoval.training.data.workoutFeedback[request.id])
        XCTAssertNil(afterRemoval.training.data.workoutFeedback[request.id]?.feedback)
        afterRemoval.training.deleteWorkout(id: request.id)
        XCTAssertNil(afterRemoval.training.data.workoutFeedback[request.id])
    }

}
