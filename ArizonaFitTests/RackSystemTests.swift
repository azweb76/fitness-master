import XCTest
@testable import ArizonaFit

final class RackSystemTests: XCTestCase {
    private let library = ExerciseLibrary.bundled
    private let c20 = RackSystem.c20

    func testRacksHaveUniqueIDsAndOnlyAddListedEquipment() {
        XCTAssertEqual(Set(RackSystem.all.map(\.id)).count, RackSystem.all.count)
        for rack in RackSystem.all {
            XCTAssertEqual(Set(rack.items.map(\.id)).count, rack.items.count, rack.name)
            XCTAssertEqual(Set(rack.hardware).count, rack.hardware.count, rack.name)
            for item in rack.items {
                XCTAssertFalse(item.equipment.isEmpty, "\(rack.name): \(item.name)")
                XCTAssertTrue(item.equipment.isSubset(of: Set(Equipment.inventoryOptions)), "\(rack.name): \(item.name)")
            }
        }
    }

    func testC20ListsEverythingInTheBox() {
        // Force USA counts 22 included attachments; ten of them are storage and hardware.
        XCTAssertEqual(c20.items(.included).count + c20.hardware.count, 22)
        let added = c20.additions(selected: c20.startingSelection(owned: []), owned: [])
        XCTAssertEqual(added, [.barbellRack, .smithMachine, .cableMachine, .pullUpBar, .dipStation, .spotterArms, .landmine,
                               .bandPegs, .latBar, .cableStraightBar, .cableCurlBar, .cableHandles, .tricepsRope,
                               .closeGripHandle, .ankleCuff, .assistStrap])
    }

    func testAddOnsStartUntickedUnlessOwned() {
        let sliding = "Sliding Bench"
        XCTAssertTrue(c20.startingSelection(owned: []).isDisjoint(with: c20.items(.optional).map(\.id)))
        // A plain bench isn't the Sliding Bench.
        let owned = c20.startingSelection(owned: [.bench, .weightPlates])
        XCTAssertTrue(owned.isSuperset(of: ["Bench", "Weight plates"]))
        XCTAssertFalse(owned.contains(sliding))
        XCTAssertEqual(c20.additions(selected: [sliding], owned: [.bench]),
                       [.legPress, .hackSquat, .legCurlMachine, .legExtensionMachine, .preacherCurlStation])
    }

    func testUntickedItemsAreLeftOutAndOwnedOnesStay() throws {
        var profile = TrainingProfile(equipment: [.dumbbells, .cableMachine, .rogueEchoBike])
        profile.setEquipment([.kettlebell], at: "gym")
        var selected = c20.startingSelection(owned: profile.equipment)
        selected.remove("Ankle cuff")
        selected.remove("Cable machine with two weight stacks")
        let additions = c20.additions(selected: selected, owned: profile.equipment)
        XCTAssertFalse(additions.contains(.ankleCuff))
        XCTAssertFalse(additions.contains(.cableMachine))

        profile.addEquipment(additions, at: EquipmentLocation.homeID)
        XCTAssertTrue(profile.equipment.isSuperset(of: [.dumbbells, .cableMachine, .rogueEchoBike, .smithMachine, .landmine]))
        XCTAssertFalse(profile.equipment.contains(.ankleCuff))
        XCTAssertEqual(profile.equipmentLocation("gym")?.equipment, [.kettlebell])
        XCTAssertTrue(c20.additions(selected: selected, owned: profile.equipment).isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(TrainingProfile.self, from: JSONEncoder().encode(profile)), profile)
    }

    func testAddingEquipmentReplacesRetiredGymAccess() throws {
        let data = Data(#"{"equipmentLocations":[{"id":"gym","name":"","equipment":["gym","treadmill"]}]}"#.utf8)
        var profile = try JSONDecoder().decode(TrainingProfile.self, from: data)
        profile.addEquipment([.smithMachine], at: "gym")
        XCTAssertEqual(profile.equipmentLocation("gym")?.equipment, [.treadmill, .smithMachine])
    }

    func testEveryPieceOfEquipmentHasAnExercise() {
        for equipment in Equipment.inventoryOptions {
            XCTAssertTrue(library.exercises.contains { $0.equipment.contains(equipment) }, equipment.displayName)
        }
    }

    func testAttachmentsOnlyGateTheirOwnExercises() {
        // A saved list with just a cable machine or a barbell rack keeps what it had before attachments were listed.
        let cable = Set(library.available(with: [.cableMachine]).map(\.id))
        XCTAssertTrue(cable.isSuperset(of: ["lat-pulldown", "seated-cable-row", "cable-triceps-pushdown", "cable-curl", "cable-fly",
                                            "cable-face-pull", "cable-woodchop"]))
        XCTAssertFalse(cable.contains("rope-pushdown"))
        XCTAssertTrue(library.available(with: [.cableMachine, .tricepsRope]).contains { $0.id == "rope-pushdown" })
        XCTAssertTrue(library.available(with: [.barbell, .barbellRack]).contains { $0.id == "barbell-back-squat" })
    }

    func testCategoriesCoverEveryPieceOfEquipmentOnce() {
        let groups = EquipmentCategory.grouped(Equipment.inventoryOptions)
        XCTAssertEqual(groups.map(\.category), EquipmentCategory.allCases)
        XCTAssertEqual(groups.flatMap(\.items).count, Equipment.inventoryOptions.count)
        XCTAssertEqual(Set(groups.flatMap(\.items)), Set(Equipment.inventoryOptions))
        XCTAssertTrue(EquipmentCategory.grouped([Equipment]()).isEmpty)
    }

    func testRackExercisesRespectSoreSpotsAndSpinalLoad() throws {
        let rack = Set(c20.items.flatMap(\.equipment)).union([.jammerArms, .vBar])
        for exercise in ExpandedCatalog.rack.map(\.exercise) {
            XCTAssertTrue(exercise.isAvailable(with: rack), exercise.id)
        }
        var profile = TrainingProfile(equipment: rack)
        profile.lowSpinalLoad = true
        let plan = WorkoutPlan(title: "Workout", blocks: [.straightSets("smith-rdl", count: 2, target: .reps(8), recovery: .none)])
        let adapted = EquipmentPrescription(plan: plan, targets: nil, profile: profile, equipment: rack)
        XCTAssertEqual(adapted.plan.blocks.map(\.exerciseID), ["cable-kickback"])
        XCTAssertTrue(adapted.canStart)
    }

    func testRackTextHasSpanish() throws {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "es", ofType: "lproj"))
        let spanish = try XCTUnwrap(Bundle(path: path))
        var keys = Set(Equipment.inventoryOptions.map(\.displayName))
        keys.formUnion(EquipmentCategory.allCases.map(\.title))
        keys.formUnion(RackSystem.Source.allCases.map(\.title))
        for rack in RackSystem.all { keys.formUnion(rack.items.map(\.name) + rack.hardware) }
        for key in keys.sorted() {
            XCTAssertNotEqual(spanish.localizedString(forKey: key, value: "missing", table: nil), "missing", key)
        }
    }
}
