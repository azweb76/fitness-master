import XCTest
@testable import ArizonaFit

final class EquipmentLocationTests: XCTestCase {
    func testRogueEquipmentEnablesItsExerciseAndRequiresItsMonitorOnlyAtThatLocation() throws {
        for machine in RogueEchoMachine.allCases {
            let exercise = try XCTUnwrap(ExerciseLibrary.bundled.exercise(id: machine.exerciseID))
            let location = EquipmentLocation(id: "gym", name: "", equipment: [machine.equipment])
            XCTAssertTrue(exercise.isAvailable(with: location.equipment))
            XCTAssertTrue(AITrainingDraft.allows(exercise, at: location))
            XCTAssertEqual(RogueEchoMachine.required(for: exercise.id, equipment: location.equipment), machine)
            XCTAssertNil(RogueEchoMachine.required(for: exercise.id, equipment: [machine.genericEquipment]))
        }
    }

    func testExercisesListFindsRogueEchoModelsByNameAtHome() throws {
        let equipment = Set(RogueEchoMachine.allCases.map(\.equipment))
        let profile = TrainingProfile(equipment: equipment)
        let filter = ExerciseFilter(search: "Rogue Echo", myEquipmentOnly: true)
        XCTAssertEqual(Set(filter.results(equipment: profile.equipment).map(\.id)),
                       Set(RogueEchoMachine.allCases.map(\.exerciseID)))

        for machine in RogueEchoMachine.allCases {
            let exercise = try XCTUnwrap(ExerciseLibrary.bundled.exercise(id: machine.exerciseID))
            let name = machine.equipment.displayName
            XCTAssertEqual(exercise.displayName(with: profile.equipment), name)
            XCTAssertEqual(exercise.displayName(with: [machine.genericEquipment]), exercise.name)
            XCTAssertEqual(ExerciseFilter(search: name, myEquipmentOnly: true).results(equipment: profile.equipment).first?.id,
                           machine.exerciseID)
        }
    }

    func testLegacyEquipmentMigratesToHomeAndSurvivesRoundTrip() throws {
        let legacy = Data(#"{"equipment":["barbell","bench"],"lowImpact":true}"#.utf8)
        let profile = try JSONDecoder().decode(TrainingProfile.self, from: legacy)
        XCTAssertEqual(profile.defaultEquipmentLocationID, EquipmentLocation.homeID)
        XCTAssertEqual(profile.defaultEquipmentLocation.equipment, [.barbell, .bench])
        XCTAssertEqual(profile.equipmentLocation("gym")?.equipment, [])
        XCTAssertEqual(profile.equipmentLocation("travel")?.equipment, [])
        XCTAssertEqual(profile.equipmentLocation("outdoors")?.equipment, [])
        XCTAssertTrue(profile.lowImpact)
        XCTAssertFalse(profile.lowSpinalLoad)
        XCTAssertEqual(try JSONDecoder().decode(TrainingProfile.self, from: JSONEncoder().encode(profile)), profile)
    }

    func testLegacyGymAccessDoesNotEnableUnlistedMachines() throws {
        let data = Data(#"{"equipmentLocations":[{"id":"gym","name":"","equipment":["gym","treadmill"]}],"defaultEquipmentLocationID":"gym"}"#.utf8)
        let profile = try JSONDecoder().decode(TrainingProfile.self, from: data)
        XCTAssertEqual(profile.defaultEquipmentLocationID, "gym")
        XCTAssertEqual(profile.equipment, [.gym, .treadmill])
        XCTAssertFalse(Equipment.inventoryOptions.contains(.gym))
        let available = ExerciseLibrary.bundled.available(with: profile.equipment).map(\.id)
        XCTAssertTrue(available.contains(OutdoorCardio.treadmillRun))
        XCTAssertFalse(available.contains("leg-press"))
        XCTAssertFalse(available.contains("air-bike"))
    }

    func testDeletingDefaultCustomLocationFallsBackToHome() throws {
        var profile = TrainingProfile(equipment: [.bands])
        let custom = try XCTUnwrap(profile.addEquipmentLocation(named: " Cabin "))
        profile.setEquipment([.dumbbells], at: custom)
        profile.renameEquipmentLocation(custom, to: "Weekend cabin")
        profile.setDefaultEquipmentLocation(custom)
        XCTAssertEqual(profile.defaultEquipmentLocation.name, "Weekend cabin")
        XCTAssertEqual(profile.equipment, [.dumbbells])
        profile.removeEquipmentLocation(custom)
        profile.removeEquipmentLocation(EquipmentLocation.homeID)
        XCTAssertNil(profile.equipmentLocation(custom))
        XCTAssertEqual(profile.defaultEquipmentLocationID, EquipmentLocation.homeID)
        XCTAssertEqual(profile.equipment, [.bands])
    }

    func testUnavailableMainWorkCannotStartEvenIfWarmupRemains() {
        let plan = WorkoutPlan(title: "Workout", blocks: [
            .straightSets("push-up", count: 1, target: .reps(5), recovery: .none, section: .warmUp),
            .straightSets("unavailable-exercise", count: 1, target: .reps(10), recovery: .none)
        ])
        let adapted = EquipmentPrescription(plan: plan, targets: ProgramWorkoutTargets(plan: plan),
                                           profile: TrainingProfile(), equipment: [])
        XCTAssertEqual(adapted.plan.blocks.map(\.exerciseID), ["push-up"])
        XCTAssertEqual(adapted.targets?.waivedPositions, [WorkoutPosition(block: 1, set: 0)])
        XCTAssertFalse(adapted.canStart)
    }

    func testSubstitutionRespectsLowImpactAndUsesItsOwnLoad() throws {
        let plan = WorkoutPlan(title: "Workout", blocks: [
            PlannedBlock("barbell-bench-press", sets: [PlannedSet(.reps(10), weight: 100)])
        ])
        var profile = TrainingProfile()
        profile.lowImpact = true
        let adapted = EquipmentPrescription(plan: plan, targets: nil, profile: profile, equipment: [])
        let replacement = try XCTUnwrap(adapted.plan.blocks.first)
        XCTAssertEqual(adapted.changes.first?.to, replacement.exerciseID)
        XCTAssertFalse(LowImpact.isHighImpact(replacement.exerciseID))
        XCTAssertNil(replacement.sets.first?.weight)
    }

    func testMovementPreferencesComposeAndPreserveIntervalPrescription() throws {
        var profile = TrainingProfile(equipment: [.barbell])
        profile.lowImpact = true
        profile.lowSpinalLoad = true
        let interval = IntervalWorkouts.emom([
            .init("barbell-deadlift", reps: 6), .init("jump-squat", reps: 8)
        ], minutes: 4)
        let targets = ProgramWorkoutTargets(plan: interval)
        let adapted = EquipmentPrescription(plan: interval, targets: targets, profile: profile,
                                           equipment: profile.equipment)
        XCTAssertTrue(adapted.canStart)
        XCTAssertEqual(adapted.plan.blocks.map(\.exerciseID),
                       ["glute-bridge", "squat-calf-raise", "glute-bridge", "squat-calf-raise"])
        XCTAssertEqual(adapted.plan.interval, interval.interval)
        XCTAssertEqual(adapted.plan.blocks.flatMap(\.sets), interval.blocks.flatMap(\.sets))
        XCTAssertEqual(adapted.spinalLoadChanges, [.init(from: "barbell-deadlift", to: "glute-bridge")])
        XCTAssertEqual(adapted.targets?.positionsByBlock, targets.positionsByBlock)
        XCTAssertEqual(adapted.targets?.adapted, true)
        XCTAssertEqual(try JSONDecoder().decode(TrainingProfile.self, from: JSONEncoder().encode(profile)), profile)
    }

}
