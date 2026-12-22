import XCTest
@testable import ArizonaFit

final class PlannedMuscleWorkloadTests: XCTestCase {
    func testWorkoutUsesMainSetsAndConfiguredSupersetRounds() {
        let pushup = CustomItem(exerciseID: "push-up", sets: 2, goal: .reps(10), restSeconds: 0)
        let squat = CustomItem(exerciseID: "air-squat", sets: 3, goal: .reps(10), restSeconds: 0)
        let warmup = CustomItem(exerciseID: "push-up", sets: 1, goal: .reps(5), restSeconds: 0, section: .warmUp)
        var workout = CustomWorkout(name: "Strength", items: [warmup, pushup, squat])
        workout.supersets = [CustomSuperset(exerciseIDs: [pushup.id, squat.id], rounds: 5, restSeconds: 60)]

        let workload = PlannedMuscleWorkload(workout: workout.plan)

        XCTAssertEqual(workload.sets[.chest], 5)
        XCTAssertEqual(workload.contributions(to: .chest).map(\.exerciseID), ["push-up"])
        XCTAssertEqual(workload.contributions(to: .chest).map(\.sets), [5])
        XCTAssertEqual(workload.sets[.quads], 5)
        XCTAssertEqual(workload.sets[.glutes], 2.5)
        XCTAssertEqual(workload.muscles(over: 5), [])
        XCTAssertEqual(workload.muscles(over: 4), [.chest, .quads])
    }

    func testPlanAveragesEachWeekdayAndUsesCurrentWorkout() {
        var upper = workout("push-up", sets: 6)
        let legs = workout("air-squat", sets: 4)
        let missing = CustomTrainingPlan.Assignment(kind: .strengthA, source: .customWorkout(UUID()))
        let plan = CustomTrainingPlan(name: "Rotation", weekdays: [
            2: [assignment(upper), assignment(legs), missing],
            4: [assignment(upper)]
        ])

        let first = PlannedMuscleWorkload(plan: plan, workouts: [upper, legs])
        XCTAssertEqual(first.sets[.chest], 9)
        XCTAssertEqual(first.sets[.quads], 2)
        XCTAssertEqual(first.sets[.glutes], 1)
        XCTAssertEqual(first.contributions(to: .chest).map(\.sets), [9])
        XCTAssertEqual(first.contributions(to: .quads).map(\.sets), [2])

        upper.items[0].sets = 4
        let edited = PlannedMuscleWorkload(plan: plan, workouts: [upper, legs])
        XCTAssertEqual(edited.sets[.chest], 6)
        XCTAssertEqual(edited.sets[.quads], 2)
    }

    func testShoulderEmphasisDoesNotSplitOrDuplicateWeightedSets() {
        let lifts = ["db-front-raise", "db-lateral-raise", "db-rear-delt-fly", "db-shoulder-press"]
        let routine = CustomWorkout(name: "Shoulders", items: lifts.flatMap { workout($0, sets: 3).items })
        let workload = PlannedMuscleWorkload(workout: routine.plan)
        let exercises = workload.contributions(to: .shoulders)

        XCTAssertEqual(Set(exercises.map(\.exerciseID)), Set(lifts))
        XCTAssertEqual(exercises.reduce(0) { $0 + $1.sets }, workload.sets[.shoulders])
        XCTAssertEqual(DeltoidRegion.emphasis(for: "db-front-raise"), [.front])
        XCTAssertEqual(DeltoidRegion.emphasis(for: "db-lateral-raise"), [.side])
        XCTAssertEqual(DeltoidRegion.emphasis(for: "db-rear-delt-fly"), [.rear])
        XCTAssertEqual(DeltoidRegion.emphasis(for: "db-shoulder-press"), [.front, .side])
    }

    private func workout(_ exerciseID: String, sets: Int) -> CustomWorkout {
        CustomWorkout(name: exerciseID, items: [
            CustomItem(exerciseID: exerciseID, sets: sets, goal: .reps(10), restSeconds: 0)
        ])
    }

    private func assignment(_ workout: CustomWorkout) -> CustomTrainingPlan.Assignment {
        .init(kind: .strengthA, source: .customWorkout(workout.id))
    }
}
