import SwiftUI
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

    func testSupersetCardioUsesOneEffortAndZoneAcrossRounds() throws {
        var bike = item("air-bike")
        bike.targetRPEBySet = [0: 4, 1: 6, 2: 8]
        bike.targetHeartRateZone = 2
        let partner = item("push-up")
        let group = CustomSuperset(exerciseIDs: [bike.id, partner.id], rounds: 3, restSeconds: 15)
        var workout = CustomWorkout(name: "Circuit", items: [bike, partner], supersets: [group])
        XCTAssertEqual(workout.plan.blocks[0].sets.map(\.targetRPE), [4, 6, 8])

        workout.items[0].supersetEffort = .rpe(5)
        workout.updateSuperset(group.id, rounds: 15, unlimitedRounds: true)
        let saved = try JSONDecoder().decode(CustomWorkout.self, from: JSONEncoder().encode(workout))
        XCTAssertEqual(saved.plan.blocks[0].sets.map(\.targetRPE), Array(repeating: 5, count: 15))
        XCTAssertEqual(saved.plan.heartRateZone(at: 0), 2)

        workout.items[0].supersetEffort = CustomItem.SupersetEffort.any
        XCTAssertTrue(workout.plan.blocks[0].sets.allSatisfy { $0.targetRPE == nil })
        XCTAssertEqual(workout.plan.heartRateZone(at: 0), 2)
        XCTAssertEqual(workout.items[0].targetRPEBySet, [0: 4, 1: 6, 2: 8])
    }

    func testSteppingExerciseDefaultsStartsAtTheStartingValueAndStaysInRange() throws {
        var defaults = ExerciseTargetDefaults()
        defaults.stepReps(by: 1, startingAt: 10)
        XCTAssertEqual(defaults.reps, 10)
        defaults.stepReps(by: 1, startingAt: 10)
        XCTAssertEqual(defaults.reps, 11)
        defaults.reps = CustomItem.repRange.lowerBound
        defaults.stepReps(by: -1, startingAt: 10)
        XCTAssertEqual(defaults.reps, CustomItem.repRange.lowerBound)

        defaults.stepWeight(by: -5, startingAt: 45, in: .imperial)
        XCTAssertEqual(try XCTUnwrap(defaults.weight(in: .imperial)), 45, accuracy: 0.001)
        defaults.stepWeight(by: -5, startingAt: 45, in: .imperial)
        XCTAssertEqual(try XCTUnwrap(defaults.weight(in: .imperial)), 40, accuracy: 0.001)
        defaults.setWeight(0, in: .imperial)
        defaults.stepWeight(by: -5, startingAt: 45, in: .imperial)
        XCTAssertEqual(defaults.weight(in: .imperial), 0)
    }

    func testSetSpecificTargetsOverrideExerciseDefaultsAndSurviveCoding() throws {
        var exercise = item("goblet-squat", sets: 3)
        exercise.weightBySet = [1: 30, 2: 0]
        exercise.repsBySet = [1: 8, 2: 6]
        exercise.targetRPEBySet = [1: 9]
        let workout = CustomWorkout(name: "Squats", items: [exercise])
        let saved = try JSONDecoder().decode(CustomWorkout.self, from: JSONEncoder().encode(workout))
        var profile = TrainingProfile()
        var defaults = ExerciseTargetDefaults(reps: 12)
        defaults.setWeight(20, in: .imperial)
        profile.exerciseTargetDefaults[exercise.exerciseID] = defaults
        let plan = saved.plan.applyingExerciseDefaults(profile)
        XCTAssertEqual(plan.blocks[0].sets.map(\.target), [.reps(12), .reps(8), .reps(6)])
        XCTAssertEqual(plan.blocks[0].sets.map(\.weight), [20, 30, 0])
        XCTAssertTrue(plan.blocks[0].sets.allSatisfy { $0.targetRPE == nil })

        let start = Date(timeIntervalSinceReferenceDate: 100)
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: start)
        engine.completeSet(SetResult(reps: 11, weight: 25), at: start + 20)
        engine.skipRest(at: start + 60)
        engine.skipSet(at: start + 70)
        engine.end(at: start + 80)
        let changes = WorkoutTargetChange.changes(in: engine)
        XCTAssertEqual(changes.count, 1)
        XCTAssertEqual(changes.first?.itemIndex(in: saved), 0)
        XCTAssertEqual(changes.first?.setIndex, 0)
        XCTAssertEqual(changes.first?.weight, 25)
        XCTAssertEqual(changes.first?.reps, 11)
    }

    @MainActor
    func testExerciseSheetBindingFollowsTheItemAndToleratesDeletion() {
        let first = item("push-up")
        let edited = item("air-squat")
        var workout = CustomWorkout(name: "Testing", items: [first, edited])
        let binding = Binding(get: { workout }, set: { workout = $0 }).itemBinding(for: edited)

        workout.items.swapAt(0, 1)
        binding.sets.wrappedValue = 5
        XCTAssertEqual(workout.items.map(\.sets), [5, first.sets])

        workout.items.removeAll { $0.id == edited.id }
        XCTAssertEqual(binding.wrappedValue.id, edited.id)
        binding.sets.wrappedValue = 8
        XCTAssertEqual(workout.items, [first])

        workout.items.removeAll()
        XCTAssertEqual(binding.wrappedValue.id, edited.id)
        binding.sets.wrappedValue = 9
        XCTAssertTrue(workout.items.isEmpty)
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

    func testSingleExerciseSupersetPersistsAndAcceptsDraggedExercises() throws {
        let push = item("push-up")
        let squat = item("air-squat")
        let plank = item("plank", section: .coolDown)
        var workout = CustomWorkout(name: "Workout", items: [push, squat, plank])

        XCTAssertTrue(workout.makeSuperset(blockIDs: [push.id]))
        let group = try XCTUnwrap(workout.exerciseBlocks.first?.superset)
        workout.updateSuperset(group.id, rounds: 4, restSeconds: 75)
        workout = try JSONDecoder().decode(CustomWorkout.self, from: JSONEncoder().encode(workout))
        XCTAssertEqual(workout.supersets?.first?.exerciseIDs, [push.id])
        XCTAssertEqual(workout.plan.blocks[0].sets.count, 4)
        XCTAssertEqual(workout.plan.blocks[0].sets[0].recovery, .rest(75))

        XCTAssertTrue(workout.addExercise(plank.id, toSuperset: group.id))
        XCTAssertEqual(workout.supersets?.first?.exerciseIDs, [push.id, plank.id])
        XCTAssertEqual(workout.exerciseBlocks.map(\.id), [group.id, squat.id])
        XCTAssertEqual(workout.items.first(where: { $0.id == plank.id })?.resolvedSection, .main)

        workout.reorderBlocks(in: .main, orderedIDs: [squat.id, group.id])
        workout.reorderSuperset(group.id, orderedIDs: [plank.id, push.id])
        let plan = workout.plan
        XCTAssertEqual(plan.blocks.map(\.exerciseID), ["air-squat", "plank", "push-up"])
        XCTAssertEqual(plan.blocks.map { $0.sets.count }, [3, 4, 4])
        XCTAssertEqual(plan.blocks[1].sets[0].recovery, Recovery.none)
        XCTAssertEqual(plan.blocks[2].sets[0].recovery, .rest(75))
        XCTAssertEqual(Array(plan.setOrder.dropFirst(3).prefix(4)), [
            .init(block: 1, set: 0), .init(block: 2, set: 0),
            .init(block: 1, set: 1), .init(block: 2, set: 1)
        ])

        let duplicate = workout.duplicated(name: "Copy")
        XCTAssertEqual(duplicate.items.count, workout.items.count)
        XCTAssertTrue(Set(duplicate.items.map(\.id)).isDisjoint(with: workout.items.map(\.id)))
        let expectedBlocks = zip(plan.blocks, duplicate.items).map { block, item in
            var expected = block
            expected.customItemID = item.id
            return expected
        }
        XCTAssertEqual(duplicate.plan.blocks, expectedBlocks)
        XCTAssertNotEqual(duplicate.supersets?.first?.exerciseIDs, workout.supersets?.first?.exerciseIDs)
        workout.ungroupSuperset(group.id)
        XCTAssertTrue(workout.supersetGroups.allSatisfy { $0 == nil })
    }

    func testMultiSelectGroupsNonadjacentExercisesAndReplacementKeepsTheirPlace() throws {
        var weighted = item("db-bicep-curl", sets: 3)
        weighted.weight = 20
        weighted.targetRPEBySet = [0: 7, 1: 8]
        let middle = item("push-up")
        let squat = item("air-squat")
        var workout = CustomWorkout(name: "Workout", items: [weighted, middle, squat])

        XCTAssertTrue(workout.makeSuperset(blockIDs: [weighted.id, squat.id]))
        let group = try XCTUnwrap(workout.supersets?.first)
        XCTAssertEqual(workout.items.map(\.id), [weighted.id, squat.id, middle.id])
        XCTAssertEqual(group.exerciseIDs, [weighted.id, squat.id])

        let starter = item("plank", section: .warmUp)
        let replacement = workout.items[0].replacingExercise(with: starter)
        XCTAssertTrue(workout.replaceExercise(weighted.id, with: replacement))
        XCTAssertEqual(workout.items.map(\.exerciseID), ["plank", "air-squat", "push-up"])
        XCTAssertFalse(workout.replaceExercise(weighted.id, with: replacement))
        XCTAssertFalse(workout.replaceExercise(UUID(), with: replacement))
        XCTAssertEqual(replacement.id, weighted.id)
        XCTAssertEqual(replacement.resolvedSection, .main)
        XCTAssertEqual(replacement.sets, weighted.sets)
        XCTAssertEqual(replacement.goal, starter.goal)
        XCTAssertEqual(replacement.targetRPEBySet, weighted.targetRPEBySet)
        XCTAssertNil(replacement.weight)
        XCTAssertEqual(workout.plan.blocks[0].supersetGroup, workout.plan.blocks[1].supersetGroup)

        workout.removeExercises([weighted.id])
        XCTAssertEqual(workout.supersets?.first?.id, group.id)
        XCTAssertEqual(workout.supersets?.first?.exerciseIDs, [squat.id])
        XCTAssertNil(workout.plan.blocks.first?.supersetGroup)
    }

    func testSuccessiveSupersetDropsUseTheirInsertionPositions() throws {
        let push = item("push-up")
        let squat = item("air-squat")
        let plank = item("plank")
        let curl = item("db-bicep-curl")
        var workout = CustomWorkout(name: "Workout", items: [push, squat, plank, curl])
        XCTAssertTrue(workout.makeSuperset(blockIDs: [push.id, squat.id]))
        let group = try XCTUnwrap(workout.supersets?.first)

        XCTAssertTrue(workout.addExercise(plank.id, toSuperset: group.id, before: squat.id))
        XCTAssertTrue(workout.addExercise(curl.id, toSuperset: group.id, before: push.id))
        XCTAssertEqual(workout.supersets?.first?.exerciseIDs, [curl.id, push.id, plank.id, squat.id])

        XCTAssertTrue(workout.addExercise(squat.id, toSuperset: group.id, before: plank.id))
        XCTAssertFalse(workout.addExercise(push.id, toSuperset: group.id, before: push.id))
        XCTAssertFalse(workout.addExercise(push.id, toSuperset: group.id, before: squat.id))
        XCTAssertFalse(workout.addExercise(push.id, toSuperset: group.id, before: UUID()))
        XCTAssertEqual(workout.supersets?.first?.exerciseIDs, [curl.id, push.id, squat.id, plank.id])
        XCTAssertEqual(workout.plan.blocks.map(\.exerciseID), ["db-bicep-curl", "push-up", "air-squat", "plank"])
    }

    func testExtractingSupersetMembersKeepsTheirSettingsAndDropOrder() throws {
        let warmup = item("plank", section: .warmUp)
        let push = item("push-up")
        let squat = item("air-squat")
        let curl = item("db-bicep-curl")
        var workout = CustomWorkout(name: "Workout", items: [warmup, push, squat, curl])
        XCTAssertTrue(workout.makeSuperset(blockIDs: [push.id, squat.id]))
        let group = try XCTUnwrap(workout.supersets?.first)
        workout.updateSuperset(group.id, rounds: 4)

        XCTAssertTrue(workout.extractExercise(push.id, to: .warmUp, before: warmup.id))
        XCTAssertEqual(workout.exerciseBlocks.map(\.id), [push.id, warmup.id, group.id, curl.id])
        XCTAssertEqual(workout.items.first?.sets, 4)
        XCTAssertEqual(workout.items.first?.resolvedSection, .warmUp)
        XCTAssertEqual(workout.supersets?.first?.exerciseIDs, [squat.id])
        XCTAssertFalse(workout.extractExercise(push.id))

        XCTAssertTrue(workout.extractExercise(squat.id))
        XCTAssertEqual(workout.exerciseBlocks.map(\.id), [push.id, warmup.id, squat.id, curl.id])
        XCTAssertTrue(workout.supersets?.isEmpty == true)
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

    func testLegacyWorkoutKeepsTheLocationItInherits() throws {
        var data = TrainingData()
        data.profile.setDefaultEquipmentLocation("gym")
        data.customWorkouts = [CustomWorkout(name: "Old workout", items: [item("push-up")])]
        XCTAssertTrue(data.assignDefaultLocationsToLegacyWorkouts())

        data.profile.setDefaultEquipmentLocation("home")
        XCTAssertFalse(data.assignDefaultLocationsToLegacyWorkouts())
        let decoded = try JSONDecoder().decode(TrainingData.self, from: JSONEncoder().encode(data))
        XCTAssertEqual(decoded.customWorkouts.first?.equipmentLocationID, "gym")
    }

    func testTemplatesChooseFromTheSelectedLocationAndSaveItsIdentity() throws {
        let gym = EquipmentLocation(id: "gym", name: "", equipment: [.barbell, .barbellRack, .bench, .airBike])
        let travel = EquipmentLocation(id: "travel", name: "", equipment: [.rower])
        let push = try XCTUnwrap(CustomTemplates.all.first { $0.id == "push" })
        let hiit = try XCTUnwrap(CustomTemplates.all.first { $0.id == "hiit" })

        let gymPush = push.workout(at: gym)
        let travelPush = push.workout(at: travel)
        XCTAssertEqual(gymPush.equipmentLocationID, gym.id)
        XCTAssertEqual(travelPush.equipmentLocationID, travel.id)
        XCTAssertTrue(gymPush.items.contains { $0.exerciseID == "barbell-bench-press" })
        XCTAssertTrue(travelPush.items.contains { $0.exerciseID == "push-up" })

        let gymHIIT = hiit.workout(at: gym)
        let travelHIIT = hiit.workout(at: travel)
        XCTAssertEqual(gymHIIT.kind, .hiit)
        XCTAssertEqual(gymHIIT.items(in: .main).map(\.exerciseID), ["air-bike"])
        XCTAssertEqual(travelHIIT.items(in: .main).map(\.exerciseID), ["rowing-machine"])
        XCTAssertTrue(travelHIIT.items.allSatisfy { library.exercise(id: $0.exerciseID)?.isAvailable(with: travel.equipment) == true })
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

    func testPullTemplateVariesCurlPositionsWithoutRepeatingBandExercises() throws {
        let pull = try XCTUnwrap(CustomTemplates.all.first { $0.id == "pull" })
        let gym = pull.workout(equipment: [.cableMachine, .dumbbells, .bench, .preacherCurlStation])
        let gymItems = gym.items(in: .main)
        XCTAssertEqual(gymItems.suffix(2).map(\.exerciseID), ["db-incline-curl", "preacher-curl"])
        XCTAssertEqual(gymItems.suffix(2).map(\.sets), [2, 1])
        XCTAssertNil(gym.plan.blocks.last(where: { $0.section == .main })?.sets.first?.targetRPE)

        let bands = pull.workout(equipment: [.bands]).items(in: .main)
        XCTAssertEqual(bands.map(\.exerciseID), ["band-row", "band-face-pull", "band-curl"])
        XCTAssertEqual(bands.map(\.sets), [2, 2, 2])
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
