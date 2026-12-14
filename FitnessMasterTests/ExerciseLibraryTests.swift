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
