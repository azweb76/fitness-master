import XCTest
@testable import ArizonaFit

final class LowImpactTests: XCTestCase {
    private let library = ExerciseLibrary.bundled

    func testStandInsExistAndAreLowImpact() {
        for (from, to) in LowImpact.alternatives {
            XCTAssertNotNil(library.exercise(id: from), from)
            let stand = library.exercise(id: to)
            XCTAssertNotNil(stand, to)
            XCTAssertFalse(LowImpact.isHighImpact(to), to)
            if from == OutdoorCardio.treadmillRun {
                XCTAssertEqual(stand?.equipment, [.treadmill])
            } else {
                XCTAssertTrue(stand?.isBodyweight == true, to)
            }
            XCTAssertNotNil(FormGuides.guide(for: to), to)
        }
    }

    func testHIITClassHasNoJumpsOrRuns() {
        for equipment: Set<Equipment> in [[], [.dumbbells], [.dumbbells, .kettlebell, .bands], Set(Equipment.inventoryOptions)] {
            for focus in HIITClass.Focus.allCases {
                for minutes in HIITClass.lengths {
                    for seed in [0, 1, 2, 7] {
                        let plan = HIITClass.make(focus: focus, minutes: minutes, equipment: equipment, seed: seed, lowImpact: true)
                        let estimate = WorkoutEstimate.seconds(for: plan) / 60
                        XCTAssertEqual(estimate, Double(minutes), accuracy: 4, "\(focus) \(minutes) min")
                        XCTAssertTrue(plan.title.hasSuffix("low impact"))
                        for block in plan.blocks {
                            XCTAssertFalse(LowImpact.isHighImpact(block.exerciseID), "\(block.exerciseID) in \(focus)")
                            XCTAssertNotEqual(block.exerciseID, OutdoorCardio.treadmill)
                            XCTAssertTrue(library.exercise(id: block.exerciseID)?.isAvailable(with: equipment) == true,
                                          "\(block.exerciseID) with \(equipment)")
                        }
                        // The two burst moves in a cardio station are still different.
                        let station = Set(plan.blocks.filter { $0.label == "Cardio 2" }.map(\.exerciseID))
                        XCTAssertEqual(station.count, 2, "\(focus) \(equipment) seed \(seed)")
                    }
                }
            }
        }
        // Off by default: the regular class keeps its jumps.
        let regular = HIITClass.make(focus: .power, minutes: 45, equipment: [], seed: 0)
        XCTAssertTrue(regular.blocks.contains { LowImpact.isHighImpact($0.exerciseID) })
    }

    func testAdjustSwapsAndKeepsSets() {
        let plan = WorkoutPlan(title: "Mix", blocks: [
            PlannedBlock("jumping-jacks", sets: [PlannedSet(.duration(seconds: 45), recovery: .rest(15))]),
            PlannedBlock("burpee", sets: [PlannedSet(.reps(10), recovery: .rest(30)), PlannedSet(.reps(10), recovery: .rest(30))]),
            PlannedBlock(ExerciseLibrary.ID.pushUp, sets: [PlannedSet(.reps(12), recovery: .rest(60))]),
            PlannedBlock(ExerciseLibrary.ID.easyRun, sets: [PlannedSet(.duration(seconds: 120), recovery: .walk(60))]),
            PlannedBlock("jumping-jacks", sets: [PlannedSet(.duration(seconds: 30), recovery: .none)]),
        ])
        let adjusted = LowImpact.adjust(plan)
        XCTAssertEqual(adjusted.plan.blocks.map(\.exerciseID),
                       [LowImpact.stepJacks, LowImpact.stepBackBurpee, ExerciseLibrary.ID.pushUp,
                        ExerciseLibrary.ID.briskWalk, LowImpact.stepJacks])
        XCTAssertEqual(adjusted.plan.blocks.map(\.sets), plan.blocks.map(\.sets))
        XCTAssertEqual(adjusted.changes.map(\.from), ["jumping-jacks", "burpee", ExerciseLibrary.ID.easyRun])
        XCTAssertNotEqual(adjusted.plan.id, plan.id)

        let calm = WorkoutPlan(title: "Calm", blocks: [PlannedBlock(ExerciseLibrary.ID.pushUp, sets: [PlannedSet(.reps(12))])])
        XCTAssertTrue(LowImpact.adjust(calm).changes.isEmpty)
        XCTAssertEqual(LowImpact.adjust(calm).plan, calm)
    }

    func testReplacementChoicesRequireEquipmentAtTheLocation() throws {
        let exercise = try XCTUnwrap(library.exercise(id: "jumping-jacks"))
        for mode in ExerciseReplacementMode.allCases {
            let home = mode.candidates(for: exercise, equipment: []).map(\.id)
            XCTAssertTrue(home.contains(LowImpact.stepJacks))
            XCTAssertFalse(home.contains("air-bike"))
            XCTAssertTrue(mode.candidates(for: exercise, equipment: [.airBike]).contains { $0.id == "air-bike" })
            XCTAssertFalse(mode.candidates(for: exercise, equipment: [.gym]).contains { $0.id == "air-bike" })
        }
    }

    func testSettingIsSavedAndOldSavesDefaultOff() throws {
        var profile = TrainingProfile()
        XCTAssertFalse(profile.lowImpact)
        profile.lowImpact = true
        let decoded = try JSONDecoder().decode(TrainingProfile.self, from: JSONEncoder().encode(profile))
        XCTAssertTrue(decoded.lowImpact)
        let old = try JSONDecoder().decode(TrainingProfile.self, from: Data(#"{"daysPerWeek":3}"#.utf8))
        XCTAssertFalse(old.lowImpact)
    }

    func testWatchGetsLowImpactWorkouts() {
        var data = TrainingData()
        data.profile.equipment = []
        data.profile.lowImpact = true
        let context = WatchContext.make(from: data)
        XCTAssertFalse(context.quick.isEmpty)
        for option in context.quick {
            XCTAssertFalse(option.plan.blocks.contains { LowImpact.isHighImpact($0.exerciseID) }, option.title)
        }
    }

    @MainActor
    func testSavedRunReplacementFollowsTheWorkoutLocation() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let store = TrainingStore(file: JSONFileStore(url: file.appendingPathComponent("training.json")))
        let run = ExerciseLibrary.ID.easyRun
        XCTAssertTrue(store.updateProfile { profile in
            profile.equipment = [.airBike]
            profile.lowImpact = true
            ExerciseReplacementMode.lowImpact.save("air-bike", for: run, in: &profile)
        })
        store.retryLoad()

        let session = ProgramSession(kind: .cardio, plan: WorkoutPlan(title: "Run / walk", blocks: [
            PlannedBlock(ExerciseLibrary.ID.briskWalk, section: .warmUp, sets: [PlannedSet(.duration(seconds: 60))]),
            PlannedBlock(ExerciseLibrary.ID.briskWalk, sets: [PlannedSet(.duration(seconds: 120), recovery: .walk(60))]),
        ]))
        let pending = store.log.prescription(for: session)
        let home = EquipmentPrescription(plan: pending.plan, targets: pending.targets,
                                         profile: store.profile, equipment: store.profile.equipment)
        XCTAssertEqual(home.plan.blocks.map(\.exerciseID), [ExerciseLibrary.ID.briskWalk, "air-bike"])
        XCTAssertEqual(home.plan.blocks[1].sets.first?.target, .duration(seconds: 120))
        XCTAssertEqual(home.plan.blocks[1].sets.first?.recovery, .rest(60))
        XCTAssertEqual(home.lowImpactChanges, [.init(from: run, to: "air-bike")])
        XCTAssertEqual(home.targets?.positionsByBlock, pending.targets.positionsByBlock)

        let travel = EquipmentPrescription(plan: pending.plan, targets: pending.targets, profile: store.profile, equipment: [])
        XCTAssertEqual(travel.plan.blocks[1].exerciseID, ExerciseLibrary.ID.briskWalk)
        XCTAssertEqual(travel.lowImpactChanges, [
            .init(from: run, to: ExerciseLibrary.ID.briskWalk, unavailablePreferredReplacement: "air-bike")
        ])
        XCTAssertTrue(store.updateProfile { ExerciseReplacementMode.lowImpact.save(nil, for: run, in: &$0) })
        store.retryLoad()
        XCTAssertNil(ExerciseReplacementMode.lowImpact.selection(for: run, in: store.profile))

        XCTAssertTrue(store.updateProfile { $0.lowImpact = false })
        let restored = EquipmentPrescription(plan: pending.plan, targets: pending.targets, profile: store.profile, equipment: [])
        XCTAssertEqual(restored.plan.blocks.map(\.exerciseID), [ExerciseLibrary.ID.briskWalk, run])
        XCTAssertTrue(restored.lowImpactChanges.isEmpty)
        XCTAssertEqual(restored.targets?.positionsByBlock, pending.targets.positionsByBlock)
    }

    func testSpinalLoadReplacementOverridesTheAutomaticChoice() {
        let equipment: Set<Equipment> = [.dumbbells, .bench]
        var profile = TrainingProfile(equipment: equipment)
        profile.lowSpinalLoad = true
        let source = "db-rdl"
        let original = WorkoutPlan(title: "Strength", blocks: [PlannedBlock(source, sets: [PlannedSet(.reps(10))])])
        let stored = LowSpinalLoad.adjust(original, profile: profile,
                                         equipment: equipment, library: library).plan
        ExerciseReplacementMode.lowSpinalLoad.save("db-hip-thrust", for: source, in: &profile)
        let result = EquipmentPrescription(plan: stored, targets: nil, profile: profile, equipment: equipment)
        XCTAssertEqual(result.plan.blocks.first?.exerciseID, "db-hip-thrust")
        XCTAssertEqual(result.spinalLoadChanges, [.init(from: source, to: "db-hip-thrust")])
        let fallback = EquipmentPrescription(plan: stored, targets: nil, profile: profile, equipment: [.dumbbells])
        XCTAssertEqual(fallback.plan.blocks.first?.exerciseID, "glute-bridge")
        profile.lowSpinalLoad = false
        XCTAssertEqual(WorkoutPreparation(original, profile: profile).plan, original)
        XCTAssertEqual(WorkoutPreparation(stored, profile: profile).plan.blocks.map(\.exerciseID), [source])
    }
}
