import XCTest
@testable import ArizonaFit

@MainActor
final class WorkoutPlansListTests: XCTestCase {
    private func workout(_ name: String) -> CustomWorkout {
        CustomWorkout(name: name, items: [])
    }

    private func uses(_ workout: CustomWorkout, kind: SessionKind = .strengthA) -> CustomTrainingPlan.Assignment {
        .init(kind: kind, source: .customWorkout(workout.id))
    }

    func testEachWorkoutListsThePlansThatUseIt() {
        let legs = workout("Legs"), push = workout("Push"), spare = workout("Spare")
        var data = TrainingData()
        data.customWorkouts = [legs, push, spare]
        data.customTrainingPlans = [
            CustomTrainingPlan(name: "winter strength", weekdays: [2: [uses(legs), uses(push)], 5: [uses(legs)]]),
            CustomTrainingPlan(name: "Athlete", weekdays: [3: [uses(legs)]]),
            CustomTrainingPlan(name: "Mobility", weekdays: [4: [.init(kind: .easy, source: .template(QuickWorkouts.mobility))]]),
        ]
        // Sorted by name, each plan once even when the workout is on several days of it.
        XCTAssertEqual(data.plans(containing: legs.id).map(\.name), ["Athlete", "winter strength"])
        XCTAssertEqual(data.plans(containing: push.id).map(\.name), ["winter strength"])
        // In no plan.
        XCTAssertTrue(data.plans(containing: spare.id).isEmpty)
    }

    func testRowTextNamesThePlansOrSaysThereAreNone() {
        XCTAssertEqual(WorkoutPlansLine.text(for: []), String(localized: "Not part of a plan"))
        XCTAssertTrue(WorkoutPlansLine.text(for: ["Winter"]).contains("Winter"))
        let two = WorkoutPlansLine.text(for: ["Athlete", "Winter"])
        XCTAssertTrue(two.contains("Athlete") && two.contains("Winter"))
    }
}
