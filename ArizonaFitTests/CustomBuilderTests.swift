import XCTest
@testable import ArizonaFit

final class CustomBuilderTests: XCTestCase {
    let library = ExerciseLibrary.bundled

    private func item(_ id: String, sets: Int = 3, section: WorkoutSection? = nil, superset: Bool = false) -> CustomItem {
        var item = CustomItem(exercise: library.exercise(id: id)!)
        item.sets = sets
        item.section = section
        item.supersetWithNext = superset ? true : nil
        return item
    }

    func testSectionsOrderThePlan() {
        let workout = CustomWorkout(name: "W", items: [
            item("hip-flexor-stretch", sets: 1, section: .coolDown),
            item("db-bicep-curl"),
            item("jumping-jacks", sets: 1, section: .warmUp),
        ])
        let plan = workout.plan
        XCTAssertEqual(plan.blocks.map(\.exerciseID), ["jumping-jacks", "db-bicep-curl", "hip-flexor-stretch"])
        XCTAssertEqual(plan.blocks.map(\.section), [.warmUp, .main, .coolDown])
    }

    func testSupersetDoesNotCrossSections() {
        var workout = CustomWorkout(name: "W", items: [
            item("db-bicep-curl", superset: true),
            item("hip-flexor-stretch", sets: 1, section: .coolDown),
        ])
        workout.normalize()
        XCTAssertEqual(workout.supersetGroups, [nil, nil])
    }

    func testSupersetRounds() {
        var workout = CustomWorkout(name: "W", items: [
            item("push-up"),
            item("db-bicep-curl", sets: 3, superset: true),
            item("db-overhead-triceps", sets: 2),
        ])
        XCTAssertEqual(workout.supersetRange(containing: 2), 1...2)
        XCTAssertEqual(workout.rounds(ofSupersetContaining: 1), 3)
        workout.setRounds(5, ofSupersetContaining: 2)
        XCTAssertEqual(workout.items.map(\.sets), [3, 5, 5])
        XCTAssertEqual(workout.supersetRange(containing: 0), 0...0)
    }

    func testAddRoundToSupersetDuringWorkout() {
        let workout = CustomWorkout(name: "W", items: [
            item("db-bicep-curl", sets: 2, superset: true),
            item("db-overhead-triceps", sets: 2),
        ])
        var engine = WorkoutEngine(plan: workout.plan)
        let start = Date(timeIntervalSince1970: 0)
        engine.start(at: start)
        XCTAssertTrue(engine.isInSuperset)
        engine.addRound()
        XCTAssertEqual(engine.plan.blocks.map(\.sets.count), [3, 3])
        // The old final set gets the round's rest back; the new final set still ends the workout.
        XCTAssertEqual(engine.plan.blocks[1].sets[1].recovery, engine.plan.blocks[1].sets[0].recovery)
        XCTAssertEqual(engine.plan.blocks[1].sets[2].recovery, .none)
        XCTAssertEqual(engine.plan.setOrder.count, 6)
    }

    func testAddSetToSingleExercise() {
        let workout = CustomWorkout(name: "W", items: [item("push-up", sets: 2)])
        var engine = WorkoutEngine(plan: workout.plan)
        engine.start(at: Date(timeIntervalSince1970: 0))
        XCTAssertFalse(engine.isInSuperset)
        engine.addRound()
        XCTAssertEqual(engine.plan.blocks[0].sets.count, 3)
    }

    func testTemplatesUseOwnedEquipment() {
        let upper = CustomTemplates.all.first { $0.id == "upper" }!
        let bodyweight = upper.workout(equipment: [])
        XCTAssertTrue(bodyweight.items.allSatisfy { library.exercise(id: $0.exerciseID)!.isAvailable(with: []) })
        XCTAssertTrue(bodyweight.items.contains { $0.exerciseID == "push-up" })
        let equipped = upper.workout(equipment: [.dumbbells, .bench], workingWeights: ["db-bench-press": 40])
        XCTAssertEqual(equipped.items.first { $0.exerciseID == "db-bench-press" }?.weight, 40)
        for template in CustomTemplates.all {
            for slot in template.slots {
                for id in slot.choices { XCTAssertNotNil(library.exercise(id: id), "\(template.id): \(id)") }
            }
            XCTAssertFalse(template.workout(equipment: []).items.isEmpty, template.id)
        }
    }

    func testMuscleSummaryAndDuplicate() {
        let workout = CustomWorkout(name: "Arms", items: [item("db-bicep-curl", sets: 3), item("db-hammer-curl", sets: 2)])
        let muscles = workout.muscleSets()
        XCTAssertEqual(muscles.first?.muscle, .biceps)
        XCTAssertEqual(muscles.first?.sets, 5)
        let copy = workout.duplicated(name: "Arms copy")
        XCTAssertNotEqual(copy.id, workout.id)
        XCTAssertNotEqual(copy.items[0].id, workout.items[0].id)
        XCTAssertEqual(copy.items.map(\.exerciseID), workout.items.map(\.exerciseID))
    }
}
