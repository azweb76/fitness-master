import XCTest
@testable import ArizonaFit

final class LowImpactTests: XCTestCase {
    private let library = ExerciseLibrary.bundled

    func testStandInsExistAndAreLowImpact() {
        for (from, to) in LowImpact.alternatives {
            XCTAssertNotNil(library.exercise(id: from), from)
            let stand = library.exercise(id: to)
            XCTAssertNotNil(stand, to)
            XCTAssertFalse(LowImpact.isHighImpact(to), to)
            XCTAssertTrue(stand?.isBodyweight == true, to)
            XCTAssertNotNil(FormGuides.guide(for: to), to)
        }
    }

    func testHIITClassHasNoJumpsOrRuns() {
        for equipment: Set<Equipment> in [[], [.dumbbells], [.dumbbells, .kettlebell, .bands], [.gym]] {
            for focus in HIITClass.Focus.allCases {
                for minutes in HIITClass.lengths {
                    for seed in [0, 1, 2, 7] {
                        let plan = HIITClass.make(focus: focus, minutes: minutes, equipment: equipment, seed: seed, lowImpact: true)
                        let estimate = WorkoutEstimate.seconds(for: plan) / 60
                        XCTAssertEqual(estimate, Double(minutes), accuracy: 4, "\(focus) \(minutes) min")
                        XCTAssertTrue(plan.title.hasSuffix("low impact"))
                        for block in plan.blocks {
                            XCTAssertFalse(LowImpact.isHighImpact(block.exerciseID), "\(block.exerciseID) in \(focus)")
                            XCTAssertNotEqual(block.exerciseID, OutdoorCardio.treadmill)
                            XCTAssertTrue(library.exercise(id: block.exerciseID)?.isAvailable(with: equipment) == true,
                                          "\(block.exerciseID) with \(equipment)")
                        }
                        // The two burst moves in a cardio station are still different.
                        let station = Set(plan.blocks.filter { $0.label == "Cardio 2" }.map(\.exerciseID))
                        XCTAssertEqual(station.count, 2, "\(focus) \(equipment) seed \(seed)")
                    }
                }
            }
        }
        // Off by default: the regular class keeps its jumps.
        let regular = HIITClass.make(focus: .power, minutes: 45, equipment: [], seed: 0)
        XCTAssertTrue(regular.blocks.contains { LowImpact.isHighImpact($0.exerciseID) })
    }

    func testAdjustSwapsAndKeepsSets() {
        let plan = WorkoutPlan(title: "Mix", blocks: [
            PlannedBlock("jumping-jacks", sets: [PlannedSet(.duration(seconds: 45), recovery: .rest(15))]),
            PlannedBlock("burpee", sets: [PlannedSet(.reps(10), recovery: .rest(30)), PlannedSet(.reps(10), recovery: .rest(30))]),
            PlannedBlock(ExerciseLibrary.ID.pushUp, sets: [PlannedSet(.reps(12), recovery: .rest(60))]),
            PlannedBlock(ExerciseLibrary.ID.easyRun, sets: [PlannedSet(.duration(seconds: 120), recovery: .walk(60))]),
            PlannedBlock("jumping-jacks", sets: [PlannedSet(.duration(seconds: 30), recovery: .none)]),
        ])
        let adjusted = LowImpact.adjust(plan)
        XCTAssertEqual(adjusted.plan.blocks.map(\.exerciseID),
                       [LowImpact.stepJacks, LowImpact.stepBackBurpee, ExerciseLibrary.ID.pushUp,
                        ExerciseLibrary.ID.briskWalk, LowImpact.stepJacks])
        XCTAssertEqual(adjusted.plan.blocks.map(\.sets), plan.blocks.map(\.sets))
        XCTAssertEqual(adjusted.changes.map(\.from), ["jumping-jacks", "burpee", ExerciseLibrary.ID.easyRun])
        XCTAssertNotEqual(adjusted.plan.id, plan.id)

        let calm = WorkoutPlan(title: "Calm", blocks: [PlannedBlock(ExerciseLibrary.ID.pushUp, sets: [PlannedSet(.reps(12))])])
        XCTAssertTrue(LowImpact.adjust(calm).changes.isEmpty)
        XCTAssertEqual(LowImpact.adjust(calm).plan, calm)
    }

    func testSettingIsSavedAndOldSavesDefaultOff() throws {
        var profile = TrainingProfile()
        XCTAssertFalse(profile.lowImpact)
        profile.lowImpact = true
        let decoded = try JSONDecoder().decode(TrainingProfile.self, from: JSONEncoder().encode(profile))
        XCTAssertTrue(decoded.lowImpact)
        let old = try JSONDecoder().decode(TrainingProfile.self, from: Data(#"{"daysPerWeek":3}"#.utf8))
        XCTAssertFalse(old.lowImpact)
    }

    func testWatchGetsLowImpactWorkouts() {
        var data = TrainingData()
        data.profile.equipment = []
        data.profile.lowImpact = true
        let context = WatchContext.make(from: data)
        XCTAssertFalse(context.quick.isEmpty)
        for option in context.quick {
            XCTAssertFalse(option.plan.blocks.contains { LowImpact.isHighImpact($0.exerciseID) }, option.title)
        }
    }
}
