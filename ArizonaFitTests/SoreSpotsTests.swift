import XCTest
@testable import ArizonaFit

final class SoreSpotsTests: XCTestCase {
    private let library = ExerciseLibrary.bundled

    private func spots(_ id: String) -> Set<SoreSpot> {
        JointLoad.spots(for: library.exercise(id: id)!)
    }

    func testJointLoads() {
        XCTAssertTrue(spots(ExerciseLibrary.ID.pushUp).contains(.wrist))
        XCTAssertTrue(spots(ExerciseLibrary.ID.easyRun).contains(.knee))
        XCTAssertFalse(spots("glute-bridge").contains(.knee))
        XCTAssertTrue(spots("db-bicep-curl").contains(.elbow))
        XCTAssertEqual(spots("db-calf-raise"), [.ankle])
        XCTAssertTrue(spots("band-face-pull").isEmpty)
    }

    func testSoreKneeSwapsTheLowerBody() {
        let plan = QuickWorkouts.all(equipment: []).first { $0.title.hasPrefix("Quick bodyweight") }!
        let eased = SoreSpotSwap.adjust(plan, avoiding: [.knee], equipment: [])
        XCTAssertEqual(eased.plan.blocks.count, plan.blocks.count)
        for block in eased.plan.blocks {
            let exercise = library.exercise(id: block.exerciseID)!
            XCTAssertFalse(JointLoad.spots(for: exercise).contains(.knee), block.exerciseID)
            XCTAssertTrue(exercise.isAvailable(with: []), block.exerciseID)
        }
        // The upper body is left alone; the squat, lunge and jumping jacks change.
        XCTAssertTrue(eased.plan.blocks.contains { $0.exerciseID == ExerciseLibrary.ID.pushUp })
        XCTAssertEqual(Set(eased.changes.map(\.from)), [ExerciseLibrary.ID.airSquat, "reverse-lunge", "jumping-jacks"])
        XCTAssertTrue(eased.changes.allSatisfy { $0.to != nil && $0.spots == [.knee] })
        XCTAssertNotEqual(eased.plan.id, plan.id)
        // Sets, reps and rests carry over.
        XCTAssertEqual(eased.plan.totalSets, plan.totalSets)
    }

    func testRunsBecomeWalksOrGentlerCardio() {
        let plan = QuickWorkouts.all(equipment: []).first { $0.title.hasPrefix("Run / walk") }!
        let knee = SoreSpotSwap.adjust(plan, avoiding: [.knee], equipment: [])
        XCTAssertEqual(knee.plan.blocks.map(\.exerciseID),
                       [ExerciseLibrary.ID.briskWalk, ExerciseLibrary.ID.briskWalk, ExerciseLibrary.ID.briskWalk])
        XCTAssertEqual(knee.changes.map(\.from), [ExerciseLibrary.ID.easyRun])

        let ankle = SoreSpotSwap.adjust(plan, avoiding: [.ankle], equipment: [])
        XCTAssertEqual(ankle.plan.blocks.map(\.exerciseID), ["bike-ride", "bike-ride", "bike-ride"])

        let elliptical = SoreSpotSwap.adjust(plan, avoiding: [.ankle], equipment: [.elliptical])
        XCTAssertEqual(elliptical.plan.blocks.map(\.exerciseID), ["elliptical", "elliptical", "elliptical"])
    }

    func testLeavesOutWhatHasNoStandInButNeverEmptiesAWorkout() {
        let upper: Set<SoreSpot> = [.wrist, .shoulder, .elbow]
        let plan = WorkoutPlan(title: "Upper", blocks: [
            .straightSets(ExerciseLibrary.ID.pushUp, count: 3, target: .reps(10), recovery: .rest(45)),
            .straightSets(ExerciseLibrary.ID.plank, count: 2, target: .duration(seconds: 40), recovery: .rest(30)),
        ])
        let eased = SoreSpotSwap.adjust(plan, avoiding: upper, equipment: [])
        XCTAssertEqual(eased.changes.first?.from, ExerciseLibrary.ID.pushUp)
        XCTAssertNil(eased.changes.first?.to)
        XCTAssertEqual(eased.plan.blocks.count, 1)
        let core = library.exercise(id: eased.plan.blocks[0].exerciseID)!
        XCTAssertEqual(core.pattern, .core)
        XCTAssertTrue(JointLoad.spots(for: core).isDisjoint(with: upper))

        let onlyPushUps = WorkoutPlan(title: "Push-ups", blocks: [plan.blocks[0]])
        let unchanged = SoreSpotSwap.adjust(onlyPushUps, avoiding: upper, equipment: [])
        XCTAssertEqual(unchanged.plan, onlyPushUps)
        XCTAssertTrue(unchanged.changes.isEmpty)
    }

    func testNoSoreSpotsChangesNothing() {
        let plan = QuickWorkouts.all(equipment: [.dumbbells])[0]
        let eased = SoreSpotSwap.adjust(plan, avoiding: [], equipment: [.dumbbells])
        XCTAssertEqual(eased.plan, plan)
        XCTAssertTrue(eased.changes.isEmpty)
    }

    func testProfileKeepsSoreSpotsAndOldProfilesDecode() throws {
        var profile = TrainingProfile()
        profile.soreSpots = [.knee, .wrist]
        let decoded = try JSONDecoder().decode(TrainingProfile.self, from: JSONEncoder().encode(profile))
        XCTAssertEqual(decoded.soreSpots, [.knee, .wrist])
        let old = try JSONDecoder().decode(TrainingProfile.self, from: Data(#"{"daysPerWeek": 3}"#.utf8))
        XCTAssertTrue(old.soreSpots.isEmpty)
    }
}
