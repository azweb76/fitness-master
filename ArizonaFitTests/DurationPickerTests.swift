import XCTest
@testable import ArizonaFit

@MainActor
final class DurationPickerTests: XCTestCase {
    func testExerciseTimeStepsGetCoarserAsTimeGrows() {
        let steps = DurationSteps.exerciseTime
        XCTAssertEqual(steps.increased(from: 30), 35)
        XCTAssertEqual(steps.increased(from: 55), 60)
        XCTAssertEqual(steps.increased(from: 60), 75)
        XCTAssertEqual(steps.decreased(from: 75), 60)
        XCTAssertEqual(steps.decreased(from: 60), 55)
        XCTAssertEqual(steps.increased(from: 300), 330)
        XCTAssertEqual(steps.increased(from: 900), 960)
        XCTAssertEqual(steps.decreased(from: 960), 900)
    }

    func testAnOddSavedValueIsKeptUntilChangedThenSnapsToTheGrid() {
        let steps = DurationSteps.exerciseTime
        // A saved 0:07 or 1:07 shows as it is; a tap moves to the next step in that direction.
        XCTAssertEqual(steps.increased(from: 7), 10)
        XCTAssertEqual(steps.decreased(from: 7), 5)
        XCTAssertEqual(steps.increased(from: 67), 75)
        XCTAssertEqual(steps.decreased(from: 67), 60)
        // A time typed in above the stepping range can still come down.
        XCTAssertNil(steps.increased(from: 7200))
        XCTAssertEqual(steps.decreased(from: 7200), 3600)
    }

    func testLimitsStopTheButtons() {
        XCTAssertNil(DurationSteps.exerciseTime.decreased(from: 1))
        XCTAssertNil(DurationSteps.exerciseTime.increased(from: 3600))
        XCTAssertNil(DurationSteps.rest.decreased(from: 0))
        XCTAssertNil(DurationSteps.rest.increased(from: 600))
        XCTAssertEqual(DurationSteps.rest.increased(from: 0), 15)
        XCTAssertEqual(DurationSteps.rest.decreased(from: 100), 90)
    }

    func testWorkoutLengthMovesThroughItsChoicesAndFullWorkout() {
        let steps = DurationSteps.workoutLength
        XCTAssertEqual(DurationPicker.increased(5, steps: steps, hasNone: true), .changed(10))
        XCTAssertEqual(DurationPicker.increased(30, steps: steps, hasNone: true), .changed(nil))
        XCTAssertEqual(DurationPicker.increased(nil, steps: steps, hasNone: true), .unchanged)
        XCTAssertEqual(DurationPicker.decreased(nil, steps: steps, hasNone: true), .changed(30))
        XCTAssertEqual(DurationPicker.decreased(5, steps: steps, hasNone: true), .unchanged)
        // A length the list doesn't offer stays until changed.
        XCTAssertEqual(DurationPicker.increased(12, steps: steps, hasNone: true), .changed(15))
        XCTAssertEqual(DurationPicker.decreased(12, steps: steps, hasNone: true), .changed(10))
    }

    func testValuesShowAndReadClearly() {
        XCTAssertEqual(DurationPicker.text(for: 90, unit: .clock), "1:30")
        XCTAssertEqual(DurationPicker.text(for: 5, unit: .clock), "0:05")
        XCTAssertFalse(DurationPicker.spoken(90, unit: .clock).isEmpty)
        XCTAssertNotEqual(DurationPicker.spoken(90, unit: .clock), DurationPicker.spoken(90, unit: .minutes))
    }
}
