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

    // MARK: Deleting a workout that a plan uses

    private let monday = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12))!

    private func withStore(_ run: (TrainingStore) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try run(TrainingStore(file: .init(url: folder.appendingPathComponent("training.json")), savedPlansOnly: true))
    }

    private func saved(_ name: String) -> CustomWorkout {
        CustomWorkout(name: name, items: [.init(exerciseID: "push-up", sets: 1, goal: .reps(8), restSeconds: 0)])
    }

    func testAWorkoutInAPlanCantBeDeletedUntilThePlanIsGone() throws {
        try withStore { store in
            let legs = saved("Legs"), spare = saved("Spare")
            for workout in [legs, spare] { XCTAssertTrue(store.saveCustom(workout, now: monday)) }
            let plan = CustomTrainingPlan(name: "Winter", weekdays: [2: [uses(legs)]])
            XCTAssertTrue(store.saveCustomTrainingPlan(plan, replacing: nil, activate: true, now: monday))

            XCTAssertFalse(store.deleteCustom(id: legs.id))
            XCTAssertTrue(store.data.customWorkouts.contains { $0.id == legs.id })
            XCTAssertFalse(store.data.deletedCustomWorkoutIDs.contains(legs.id))

            // A workout in no plan still deletes.
            XCTAssertTrue(store.deleteCustom(id: spare.id))
            XCTAssertFalse(store.data.customWorkouts.contains { $0.id == spare.id })

            // Deleting the whole plan still works, and then the workout can go.
            let current = try XCTUnwrap(store.data.customTrainingPlans.first { $0.id == plan.id })
            XCTAssertTrue(store.deleteCustomTrainingPlan(current, now: monday))
            XCTAssertTrue(store.deleteCustom(id: legs.id))
            XCTAssertFalse(store.data.customWorkouts.contains { $0.id == legs.id })
        }
    }

    func testSyncKeepsAWorkoutThatAPlanStillUses() {
        let legs = workout("Legs"), gone = workout("Gone")
        var phone = TrainingData(), iPad = TrainingData()
        let plan = CustomTrainingPlan(name: "Winter", weekdays: [2: [uses(legs)]])
        phone.customWorkouts = [legs, gone]
        phone.customTrainingPlans = [plan]
        // The iPad, on an older version or before it saw the plan, deleted both.
        iPad.deletedCustomWorkoutIDs = [legs.id, gone.id]
        for merged in [TrainingMerge.merge(local: phone, remote: iPad), TrainingMerge.merge(local: iPad, remote: phone)] {
            XCTAssertEqual(merged.customWorkouts.map(\.id), [legs.id])
            XCTAssertFalse(merged.deletedCustomWorkoutIDs.contains(legs.id))
            XCTAssertTrue(merged.deletedCustomWorkoutIDs.contains(gone.id))
            // Merging again changes nothing.
            XCTAssertEqual(TrainingMerge.merge(local: merged, remote: iPad).customWorkouts.map(\.id), [legs.id])
        }
    }

    func testTheMessageNamesThePlans() {
        let one = BlockedWorkoutDeletion(name: "Legs", plans: ["Winter"])
        XCTAssertTrue(one.title.contains("Legs"))
        XCTAssertTrue(one.message.contains("Winter"))
        let two = BlockedWorkoutDeletion(name: "Legs", plans: ["Athlete", "Winter"])
        XCTAssertTrue(two.message.contains("Athlete") && two.message.contains("Winter"))
        XCTAssertNotEqual(one.message.replacingOccurrences(of: "Winter", with: ""),
                          two.message.replacingOccurrences(of: "Athlete", with: "").replacingOccurrences(of: "Winter", with: ""))
    }
}
