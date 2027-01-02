import XCTest
@testable import ArizonaFit

final class ExerciseFilterTests: XCTestCase {
    let library = ExerciseLibrary.bundled

    private func ids(_ filter: ExerciseFilter, equipment: Set<Equipment> = [.dumbbells]) -> Set<String> {
        Set(library.exercises.filter { filter.matches($0, equipment: equipment) }.map(\.id))
    }

    func testPickerSearchRanksAliasesAndRespectsEquipment() {
        let pushUps = ExerciseFilter(search: "pushups", myEquipmentOnly: true)
        XCTAssertEqual(pushUps.results(equipment: []).first?.id, "push-up")

        let rower = ExerciseFilter(search: "rower", myEquipmentOnly: true)
        XCTAssertEqual(rower.results(equipment: [.rower]).first?.id, "rowing-machine")
        XCTAssertFalse(rower.results(equipment: [.dumbbells]).contains { $0.id == "rowing-machine" })

        let results = ExerciseFilter(search: "chest").results(equipment: [])
        XCTAssertTrue(results.contains { $0.id == "push-up" })
        XCTAssertEqual(Set(results.map(\.id)).count, results.count)
    }

    func testSearchMatchesNameAndMuscles() {
        var filter = ExerciseFilter()
        filter.search = "curl"
        XCTAssertTrue(ids(filter).isSuperset(of: ["db-bicep-curl", "barbell-curl", "cable-curl"]))
        filter.search = "biceps"
        XCTAssertTrue(ids(filter).contains("db-hammer-curl"))
        filter.search = "incline curl"
        XCTAssertEqual(ids(filter), ["db-incline-curl"])
    }

    func testMuscleAndTypeFilters() {
        var filter = ExerciseFilter()
        filter.muscle = .triceps
        let triceps = ids(filter)
        XCTAssertTrue(triceps.contains("db-skull-crusher"))
        XCTAssertFalse(triceps.contains("db-bicep-curl"))
        filter = ExerciseFilter()
        filter.kind = .cardio
        XCTAssertTrue(ids(filter).contains("bike-ride"))
        XCTAssertFalse(ids(filter).contains("push-up"))
    }

    func testEveryMuscleFindsExercises() {
        for muscle in Muscle.allCases {
            XCTAssertFalse(ids(ExerciseFilter(muscle: muscle)).isEmpty, muscle.title)
        }
    }

    func testNeckTrapsAndInnerThighs() {
        XCTAssertTrue(ids(ExerciseFilter(muscle: .neck)).isSuperset(of: ["chin-tuck", "neck-side-stretch"]))
        XCTAssertTrue(ids(ExerciseFilter(muscle: .traps)).isSuperset(of: ["db-shrug", "barbell-deadlift"]))
        XCTAssertTrue(ids(ExerciseFilter(muscle: .innerThighs)).isSuperset(of: ["db-sumo-squat", "lateral-lunge", "butterfly-stretch"]))
    }

    func testMuscleFilterPutsMainAndSupportingWorkApart() {
        let results = ExerciseFilter(muscle: .triceps).results(equipment: [])
        let roles = ExerciseFilter.byRole(results, for: .triceps)
        XCTAssertTrue(roles.main.contains { $0.id == "db-skull-crusher" })
        XCTAssertTrue(roles.supporting.contains { $0.id == "push-up" })
        XCTAssertEqual(roles.main.count + roles.supporting.count, results.count)
    }

    private func alternates(_ id: String, _ equipment: Set<Equipment>, _ profile: TrainingProfile = TrainingProfile()) -> [Exercise] {
        ExerciseAlternates.exercises(for: library.exercise(id: id)!, equipment: equipment, profile: profile)
    }

    func testAlternatesWorkTheSameMuscleWithTheLocationsEquipment() {
        let home = alternates("barbell-bench-press", [.dumbbells])
        XCTAssertTrue(home.contains { $0.id == "push-up" })
        XCTAssertTrue(home.contains { $0.id == "db-floor-press" })
        XCTAssertFalse(home.contains { $0.id == "barbell-bench-press" || $0.id == "db-bench-press" })
        let targets = ExerciseAlternates.targetMuscles(of: library.exercise(id: "barbell-bench-press")!)
        XCTAssertTrue(home.allSatisfy { !ExerciseAlternates.targetMuscles(of: $0).isDisjoint(with: targets) })
        let travel = alternates("barbell-bench-press", [])
        XCTAssertTrue(travel.contains { $0.id == "push-up" })
        XCTAssertFalse(travel.contains { $0.id == "db-floor-press" })
    }

    func testAlternatesFollowLowImpactAndSoreSpots() {
        XCTAssertTrue(alternates("air-squat", []).contains { $0.id == "jump-squat" })
        var profile = TrainingProfile()
        profile.lowImpact = true
        XCTAssertFalse(alternates("air-squat", [], profile).contains { $0.id == "jump-squat" })
        profile.soreSpots = [.knee]
        XCTAssertTrue(alternates("air-squat", [], profile).allSatisfy { !JointLoad.spots(for: $0).contains(.knee) })
    }

    func testMyEquipmentOnly() {
        var filter = ExerciseFilter()
        filter.myEquipmentOnly = true
        let mine = ids(filter, equipment: [.dumbbells])
        XCTAssertTrue(mine.contains("db-bicep-curl"))
        XCTAssertFalse(mine.contains("barbell-curl"))
        XCTAssertFalse(mine.contains("db-bench-press"))   // needs a bench
        XCTAssertTrue(filter.isActive)
    }

    func testRecentIDsNewestFirstAndUnique() {
        func workout(_ day: Double, _ exerciseIDs: [String]) -> CompletedWorkout {
            let t = Date(timeIntervalSince1970: day * 86_400)
            let log = exerciseIDs.enumerated().map { index, id in
                LoggedSet(position: WorkoutPosition(block: index, set: 0), exerciseID: id, target: .reps(10),
                          result: SetResult(reps: 10), skipped: false, startedAt: t, endedAt: t)
            }
            return CompletedWorkout(title: "W", summary: WorkoutSummary(startedAt: t, endedAt: t.addingTimeInterval(600),
                                                                        activeSeconds: 600, completedSets: log.count,
                                                                        skippedSets: 0, volume: 0, endedEarly: false),
                                    log: log)
        }
        let ids = ExerciseFilter.recentIDs(in: [workout(1, ["a", "b"]), workout(2, ["c", "a"])])
        XCTAssertEqual(ids, ["c", "a", "b"])
    }

    func testStartingItemUsesWorkingWeightFirst() {
        let curl = library.exercise(id: "db-bicep-curl")!
        XCTAssertEqual(ExerciseFilter.startingItem(for: curl, workingWeight: 20, lastWeight: 15).weight, 20)
        XCTAssertEqual(ExerciseFilter.startingItem(for: curl, workingWeight: nil, lastWeight: 15).weight, 15)
        let pushUp = library.exercise(id: "push-up")!
        XCTAssertNil(ExerciseFilter.startingItem(for: pushUp, workingWeight: 20, lastWeight: nil).weight)
    }
}
