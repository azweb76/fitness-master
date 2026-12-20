import XCTest
@testable import ArizonaFit

final class EquipmentLocationTests: XCTestCase {
    func testLegacyEquipmentMigratesToHomeAndSurvivesRoundTrip() throws {
        let legacy = Data(#"{"equipment":["barbell","bench"],"lowImpact":true}"#.utf8)
        let profile = try JSONDecoder().decode(TrainingProfile.self, from: legacy)
        XCTAssertEqual(profile.defaultEquipmentLocationID, EquipmentLocation.homeID)
        XCTAssertEqual(profile.defaultEquipmentLocation.equipment, [.barbell, .bench])
        XCTAssertEqual(profile.equipmentLocation("gym")?.equipment, [.gym])
        XCTAssertEqual(profile.equipmentLocation("travel")?.equipment, [])
        XCTAssertEqual(profile.equipmentLocation("outdoors")?.equipment, [])
        XCTAssertTrue(profile.lowImpact)
        XCTAssertEqual(try JSONDecoder().decode(TrainingProfile.self, from: JSONEncoder().encode(profile)), profile)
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
}
