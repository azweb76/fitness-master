import XCTest
@testable import ArizonaFit

final class ExerciseLibraryTests: XCTestCase {
    let library = ExerciseLibrary.bundled

    func testIDsAreUniqueAndLookupWorks() {
        let ids = library.exercises.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        for exercise in library.exercises {
            XCTAssertEqual(library.exercise(id: exercise.id), exercise)
        }
    }

    func testEveryExerciseHasCuesAndName() {
        for exercise in library.exercises {
            XCTAssertFalse(exercise.name.isEmpty, exercise.id)
            XCTAssertFalse(exercise.cues.isEmpty, exercise.id)
            XCTAssertFalse(exercise.symbol.isEmpty, exercise.id)
        }
    }

    func testSiriExerciseQueryPreservesIdentityAndExposesSetMetric() async throws {
        let query = ExerciseEntity.defaultQuery
        let matches = try await query.entities(matching: "pushups")
        let pushUp = try XCTUnwrap(matches.first)
        let exercise = try XCTUnwrap(library.exercise(id: ExerciseLibrary.ID.pushUp))
        XCTAssertEqual(pushUp.id, exercise.id)
        XCTAssertEqual(pushUp.name, exercise.name)
        XCTAssertEqual(pushUp.symbol, exercise.symbol)
        XCTAssertEqual(pushUp.setMeasurement, "repetitions")

        let restored = try await query.entities(for: [pushUp.id, "plank"])
        XCTAssertEqual(restored.map(\.id), [pushUp.id, "plank"])
        XCTAssertEqual(restored.map(\.setMeasurement), ["repetitions", "seconds"])
    }

    func testWeightedExercisesNeedEquipment() {
        for exercise in library.exercises where exercise.isWeighted {
            XCTAssertFalse(exercise.isBodyweight, exercise.id)
        }
    }

    func testBodyweightOnlyFilterExcludesDumbbells() {
        let available = library.available(with: [])
        XCTAssertTrue(available.allSatisfy(\.isBodyweight))
        XCTAssertNotNil(available.first { $0.id == ExerciseLibrary.ID.pushUp })
        XCTAssertNil(available.first { $0.id == "goblet-squat" })

        let withDumbbells = library.available(with: [.dumbbells])
        XCTAssertNotNil(withDumbbells.first { $0.id == "goblet-squat" })
        XCTAssertGreaterThan(withDumbbells.count, available.count)
    }

    func testBenchmarkExercisesExist() {
        for id in BenchmarkTest.allCases.map(\.exerciseID) {
            XCTAssertNotNil(library.exercise(id: id), id)
        }
    }

    func testGenericCardioIsSelectableAndLegacyEntriesStillResolve() {
        let cardio = library.exercises(kind: .cardio)
        for id in [ExerciseLibrary.ID.briskWalk, ExerciseLibrary.ID.easyRun, OutdoorCardio.treadmillWalk, OutdoorCardio.treadmillRun] {
            XCTAssertEqual(cardio.filter { $0.id == id }.map(\.metric), [.duration])
        }
        for id in [ExerciseLibrary.ID.runWalkTest, OutdoorCardio.treadmill] {
            XCTAssertFalse(cardio.contains { $0.id == id })
            XCTAssertNotNil(library.exercise(id: id))
        }
    }

    func testCoversStrengthCardioAndMobility() {
        for kind in ExerciseKind.allCases {
            XCTAssertFalse(library.exercises(kind: kind).isEmpty, kind.rawValue)
        }
    }
}

final class ExpandedCatalogTests: XCTestCase {
    let library = ExerciseLibrary.bundled

    func testIDsAreUnique() {
        let ids = library.exercises.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "Duplicate exercise IDs")
    }

    func testHasCommonLifts() {
        for id in ["db-bicep-curl", "barbell-curl", "db-bench-press", "barbell-bench-press", "pull-up", "kb-swing",
                   "band-pull-apart", "cable-triceps-pushdown", "bike-ride"] {
            XCTAssertNotNil(library.exercise(id: id), id)
        }
        XCTAssertGreaterThan(library.exercises.count, 140)
    }

    func testIndividualEquipmentCoversEveryExercise() {
        XCTAssertTrue(library.exercises.allSatisfy { $0.isAvailable(with: Set(Equipment.inventoryOptions)) })
        XCTAssertTrue(library.available(with: [.gym]).allSatisfy(\.isBodyweight))
        let curl = library.exercise(id: "db-incline-curl")!
        XCTAssertFalse(curl.isAvailable(with: [.dumbbells]))
        XCTAssertTrue(curl.isAvailable(with: [.dumbbells, .bench]))
    }

    func testCurlsHitBiceps() {
        let curl = library.exercise(id: "db-bicep-curl")!
        XCTAssertEqual(MuscleMap.muscles(for: curl)[.biceps], 1)
        XCTAssertEqual(FormGuides.guide(for: curl.id)?.works, "Biceps, Forearms")
    }
}

final class FormGuideTests: XCTestCase {
    func testEveryBundledExerciseHasFormNotes() {
        for exercise in ExerciseLibrary.bundled.exercises {
            let guide = FormGuides.guide(for: exercise.id)
            XCTAssertNotNil(guide, "No form notes for \(exercise.id)")
            XCTAssertFalse(guide?.mistakes.isEmpty ?? true, exercise.id)
            XCTAssertFalse(guide?.helps.isEmpty ?? true, "No 'how it helps' for \(exercise.id)")
        }
        let unknown = FormGuides.all.keys.filter { ExerciseLibrary.bundled.exercise(id: $0) == nil }
        XCTAssertTrue(unknown.isEmpty, "Form notes for unknown exercises: \(unknown.sorted())")
    }

    func testDemoSearchURLIsEncoded() throws {
        let exercise = try XCTUnwrap(ExerciseLibrary.bundled.exercise(id: "worlds-greatest-stretch"))
        let url = try XCTUnwrap(FormGuides.demoSearchURL(for: exercise))
        XCTAssertTrue(url.absoluteString.hasPrefix("https://www.youtube.com/results?search_query="))
        XCTAssertFalse(url.absoluteString.contains(" "))
    }
}

final class RecoveryRoutineTests: XCTestCase {
    func testRoutinesUseKnownBodyweightExercises() {
        let library = ExerciseLibrary.bundled
        for plan in QuickWorkouts.recovery() {
            XCTAssertFalse(plan.blocks.isEmpty, plan.title)
            for block in plan.blocks {
                let exercise = library.exercise(id: block.exerciseID)
                XCTAssertNotNil(exercise, "\(plan.title): \(block.exerciseID)")
                XCTAssertTrue(exercise?.isBodyweight ?? false, block.exerciseID)
                for set in block.sets {
                    switch (exercise?.metric, set.target) {
                    case (.reps, .reps), (.duration, .duration): break
                    default: XCTFail("\(block.exerciseID): target doesn't match its metric")
                    }
                }
            }
        }
    }

    func testDeskResetIsShort() {
        let minutes = WorkoutEstimate.seconds(for: QuickWorkouts.deskReset) / 60
        XCTAssertLessThanOrEqual(minutes, 7)
        XCTAssertEqual(QuickWorkouts.deskReset.title, QuickWorkouts.deskResetTitle)
    }
}

final class ExerciseGroupingTests: XCTestCase {
    func testGroupsCoverEveryExerciseOnce() {
        let library = ExerciseLibrary.bundled
        let groups = library.groupedByEquipment()
        XCTAssertEqual(groups.map(\.group), [.bodyweight, .dumbbells, .barbell, .kettlebell, .bands,
                                             .cableMachine, .cardioMachines, .strengthMachines, .pullUpBar,
                                             .dipStation, .suspensionStraps, .weightPlates])
        XCTAssertEqual(groups.flatMap(\.exercises).count, library.exercises.count)
        XCTAssertTrue(groups[0].exercises.contains { $0.id == "push-up" })
        XCTAssertTrue(groups[1].exercises.contains { $0.id == "goblet-squat" })
        XCTAssertTrue(groups[2].exercises.contains { $0.id == "barbell-curl" })
        XCTAssertEqual(Set(groups.first { $0.group == .cardioMachines }?.exercises.map(\.id) ?? []),
                       ["stationary-bike", "air-bike", "rowing-machine", "ski-trainer",
                        RogueEchoMachine.bike.exerciseID, RogueEchoMachine.ski.exerciseID, RogueEchoMachine.rower.exerciseID,
                        OutdoorCardio.treadmillWalk, OutdoorCardio.treadmillRun, "elliptical", "stair-climber"])
        XCTAssertTrue(groups.first { $0.group == .barbell }?.exercises.contains { $0.id == "barbell-deadlift" } == true)
        XCTAssertTrue(groups.first { $0.group == .strengthMachines }?.exercises.contains { $0.id == "leg-press" } == true)
        XCTAssertTrue(groups[0].exercises.allSatisfy(\.isBodyweight))
    }

    func testCableMachineUnlocksCableExercisesWithoutOtherGymMachines() {
        let library = ExerciseLibrary.bundled
        let cableIDs = Set(library.groupedByEquipment().first { $0.group == .cableMachine }?.exercises
            .filter { $0.equipment == [.cableMachine] }.map(\.id) ?? [])
        XCTAssertEqual(cableIDs, ["lat-pulldown", "seated-cable-row", "cable-triceps-pushdown", "cable-curl",
                                  "cable-fly", "cable-face-pull", "cable-woodchop"])
        let home = Set(library.available(with: [.cableMachine]).map(\.id))
        XCTAssertTrue(cableIDs.isSubset(of: home))
        XCTAssertFalse(home.contains("leg-press"))
        XCTAssertFalse(home.contains("leg-curl"))
        XCTAssertTrue(library.available(with: [.legPress]).contains { $0.id == "leg-press" })
    }
}

final class RoutinePurposeTests: XCTestCase {
    func testEveryReadyMadeRoutineHasAPurpose() {
        let plans = QuickWorkouts.all(equipment: []) + QuickWorkouts.all(equipment: [.dumbbells]) + QuickWorkouts.recovery()
        for plan in plans {
            XCTAssertNotNil(QuickWorkouts.purpose(of: plan.title), plan.title)
        }
    }
}

final class PluralTests: XCTestCase {
    func testCounts() {
        XCTAssertEqual(Plural.count(1, "set"), "1 set")
        XCTAssertEqual(Plural.count(0, "set"), "0 sets")
        XCTAssertEqual(Plural.count(3, "rep"), "3 reps")
        XCTAssertEqual(Plural.count(2, "person", "people"), "2 people")
    }
}
