import XCTest
@testable import FitnessMaster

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
        for id in [ExerciseLibrary.ID.pushUp, ExerciseLibrary.ID.plank, ExerciseLibrary.ID.airSquat, ExerciseLibrary.ID.runWalkTest] {
            XCTAssertNotNil(library.exercise(id: id), id)
        }
    }

    func testCoversStrengthCardioAndMobility() {
        for kind in ExerciseKind.allCases {
            XCTAssertFalse(library.exercises(kind: kind).isEmpty, kind.rawValue)
        }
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
        let ids = Set(ExerciseLibrary.bundled.exercises.map(\.id))
        XCTAssertTrue(Set(FormGuides.all.keys).isSubset(of: ids), "Form notes for unknown exercises")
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
        XCTAssertEqual(groups.map(\.group), [.bodyweight, .dumbbells, .gym])
        XCTAssertEqual(groups.flatMap(\.exercises).count, library.exercises.count)
        XCTAssertTrue(groups[0].exercises.contains { $0.id == "push-up" })
        XCTAssertTrue(groups[1].exercises.contains { $0.id == "goblet-squat" })
        XCTAssertTrue(groups[2].exercises.contains { $0.id == "barbell-deadlift" })
        XCTAssertTrue(groups[0].exercises.allSatisfy(\.isBodyweight))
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
