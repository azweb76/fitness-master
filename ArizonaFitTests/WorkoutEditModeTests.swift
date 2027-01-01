import XCTest
import SwiftUI
@testable import ArizonaFit

@MainActor
final class WorkoutEditModeTests: XCTestCase {
    private let saved: CustomWorkout = {
        var workout = CustomWorkout(name: "Push day", items: [
            CustomItem(exerciseID: "push-up", sets: 3, goal: .reps(10), restSeconds: 60),
        ])
        workout.normalize()
        return workout
    }()

    private func at(_ location: String?) -> CustomWorkout {
        var workout = saved
        workout.equipmentLocationID = location
        return workout
    }

    func testOpeningAWorkoutWithoutALocationIsNotAnEdit() {
        XCTAssertFalse(CustomWorkoutEditor.hasUnsavedChanges(saved, comparedWith: saved, defaultLocationID: "home"))
        // The picker shows the default location; choosing it explicitly changes nothing that Save would store.
        XCTAssertFalse(CustomWorkoutEditor.hasUnsavedChanges(at("home"), comparedWith: saved,
                                                             defaultLocationID: "home"))
    }

    func testRealEditsCountAsUnsavedChanges() {
        var renamed = saved
        renamed.name = "Push day 2"
        XCTAssertTrue(CustomWorkoutEditor.hasUnsavedChanges(renamed, comparedWith: saved, defaultLocationID: "home"))

        var moreReps = saved
        moreReps.items[0].goal = .reps(12)
        XCTAssertTrue(CustomWorkoutEditor.hasUnsavedChanges(moreReps, comparedWith: saved, defaultLocationID: "home"))

        XCTAssertTrue(CustomWorkoutEditor.hasUnsavedChanges(at("gym"), comparedWith: saved,
                                                            defaultLocationID: "home"))
    }

    func testTargetsSavedAfterTheWorkoutShowUnlessThereAreEdits() {
        var latest = saved
        latest.items[0].repsBySet = [0: 14]
        XCTAssertEqual(CustomWorkoutEditor.refreshed(saved, comparedWith: saved, latest: latest,
                                                     defaultLocationID: "home")?.items[0].repsBySet, [0: 14])

        var renamed = saved
        renamed.name = "Push day 2"
        XCTAssertNil(CustomWorkoutEditor.refreshed(renamed, comparedWith: saved, latest: latest,
                                                   defaultLocationID: "home"))
        XCTAssertNil(CustomWorkoutEditor.refreshed(saved, comparedWith: saved, latest: nil, defaultLocationID: "home"))
    }

    func testStartSavesFirstWhenThereAreEdits() {
        XCTAssertEqual(CustomWorkoutEditor.startTitle(hasChanges: false), LocalizedStringKey("Start"))
        XCTAssertEqual(CustomWorkoutEditor.startTitle(hasChanges: true), LocalizedStringKey("Save and Start"))
    }
}
