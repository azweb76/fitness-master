import XCTest
@testable import ArizonaFit

final class ExerciseDemonstrationTests: XCTestCase {
    private let exerciseIDs = [
        "air-squat", "goblet-squat", "barbell-back-squat", "push-up", "incline-push-up",
        "plank", "side-plank", "glute-bridge", "reverse-lunge", "db-split-squat",
        "db-rdl", "barbell-deadlift", "db-row", "db-floor-press", "barbell-bench-press",
        "db-shoulder-press", "lat-pulldown", "seated-cable-row", "leg-press", "dead-bug",
        "jumping-jacks", "worlds-greatest-stretch", "hip-flexor-stretch", "cat-cow",
        "brisk-walk", "easy-run", "run-walk-12min"
    ]

    func testDemonstrationsMatchExerciseLibraryAndWorkoutPlans() {
        let library = ExerciseLibrary.bundled
        let plans = QuickWorkouts.all(equipment: []) + QuickWorkouts.all(equipment: [.dumbbells])
            + [FitnessBenchmark.plan()]
        let plannedIDs = Set(plans.flatMap(\.blocks).map(\.exerciseID))
        for id in Set(exerciseIDs).union(plannedIDs) {
            let exercise = library.exercise(id: id)
            let demo = ExerciseDemonstration.demo(for: id)
            let guide = FormGuides.guide(for: id)
            XCTAssertFalse(exercise?.cues.isEmpty ?? true, id)
            XCTAssertNotNil(demo, id)
            XCTAssertNotNil(guide?.breathing ?? demo?.breathing, id)
            XCTAssertFalse(guide?.works.isEmpty ?? true, id)
            XCTAssertFalse(guide?.mistakes.isEmpty ?? true, id)
        }
        XCTAssertNil(ExerciseDemonstration.demo(for: "unknown-exercise"))
        XCTAssertNotNil(library.exercise(id: "db-bicep-curl"))
        XCTAssertNil(ExerciseDemonstration.demo(for: "db-bicep-curl"))
    }

    func testAnimationSamplesHaveStableTopologyAndStayInCanvas() throws {
        for id in exerciseIDs {
            let demo = try XCTUnwrap(ExerciseDemonstration.demo(for: id), id)
            XCTAssertFalse(demo.angles.isEmpty, id)
            XCTAssertEqual(Set(demo.angles.map(\.id)).count, demo.angles.count, id)

            for angle in demo.angles {
                let context = "\(id) / \(angle.id)"
                let first = try XCTUnwrap(angle.frames.first, context)
                XCTAssertGreaterThanOrEqual(first.segments.count, 12, context)
                XCTAssertEqual(first.segments.filter(\.isRear).count, 5, context)
                XCTAssertFalse(first.supports.isEmpty, context)
                XCTAssertEqual(first.joints.count, 5, context)
                XCTAssertNotNil(angle.cue(at: 0), context)
                XCTAssertTrue(angle.cues.keys.allSatisfy { angle.frames.indices.contains($0) }, context)
                let elapsedSamples = (0...16).map { angle.duration * Double($0) / 16 }
                for pose in angle.frames + elapsedSamples.map({ angle.pose(at: $0) }) {
                    XCTAssertEqual(pose.segments.map(\.isRear), first.segments.map(\.isRear), context)
                    XCTAssertEqual(pose.supports.count, first.supports.count, context)
                    XCTAssertEqual(pose.supports.map(\.isCable), first.supports.map(\.isCable), context)
                    XCTAssertEqual(pose.supports.first, first.supports.first, context)
                    for point in points(in: pose) {
                        XCTAssertTrue((0...1).contains(point.x), context)
                        XCTAssertTrue((0...1).contains(point.y), context)
                    }
                }
            }
        }
    }

    func testMotionInterpolatesAndLoopsAndHoldsStayStatic() throws {
        let holds: Set = ["plank", "side-plank", "hip-flexor-stretch"]
        for id in exerciseIDs {
            let demo = try XCTUnwrap(ExerciseDemonstration.demo(for: id), id)
            for angle in demo.angles {
                let context = "\(id) / \(angle.id)"
                let first = try XCTUnwrap(angle.frames.first, context)
                XCTAssertEqual(angle.pose(at: 0), first, context)
                XCTAssertEqual(angle.pose(at: -.infinity), first, context)
                XCTAssertEqual(angle.pose(at: .infinity), first, context)
                XCTAssertEqual(angle.pose(at: .nan), first, context)
                if holds.contains(id) {
                    XCTAssertEqual(angle.frames.count, 1, context)
                    XCTAssertEqual(angle.duration, 0, context)
                    XCTAssertEqual(angle.pose(at: 60), first, context)
                    continue
                }

                let second = try XCTUnwrap(angle.frames.dropFirst().first, context)
                XCTAssertGreaterThan(angle.duration, 0, context)
                XCTAssertNotEqual(first, second, context)
                let step = angle.secondsPerFrame
                let hold = angle.holdDuration(at: 0)
                XCTAssertEqual(angle.pose(at: hold / 2), first, context)
                if angle.continuous { XCTAssertEqual(hold, 0, context) }
                else { XCTAssertGreaterThan(hold, 0, context) }
                let midpoint = angle.pose(at: (step + hold) / 2)
                for ((start, end), actual) in zip(zip(points(in: first), points(in: second)), points(in: midpoint)) {
                    XCTAssertEqual(actual.x, (start.x + end.x) / 2, accuracy: 0.000001, context)
                    XCTAssertEqual(actual.y, (start.y + end.y) / 2, accuracy: 0.000001, context)
                }
                XCTAssertEqual(angle.pose(at: angle.duration), first, context)
                let beforeWrap = angle.pose(at: angle.duration * (1 - 0.000001))
                for (actual, expected) in zip(points(in: beforeWrap), points(in: first)) {
                    XCTAssertEqual(actual.x, expected.x, accuracy: 0.00001, context)
                    XCTAssertEqual(actual.y, expected.y, accuracy: 0.00001, context)
                }
            }
        }
    }

    func testAlternateDemonstrationsHaveDistinctPoses() throws {
        let squat = try XCTUnwrap(ExerciseDemonstration.demo(for: "air-squat"))
        XCTAssertEqual(squat.angles.map(\.id), ["side", "front"])
        let benchmark = try XCTUnwrap(ExerciseDemonstration.demo(for: "run-walk-12min"))
        XCTAssertEqual(benchmark.angles.map(\.id), ["run", "walk"])
        let lunge = try XCTUnwrap(ExerciseDemonstration.demo(for: "reverse-lunge"))
        XCTAssertEqual(lunge.angles.map(\.id), ["side", "front"])
        let pulldown = try XCTUnwrap(ExerciseDemonstration.demo(for: "lat-pulldown"))
        XCTAssertEqual(pulldown.angles.map(\.id), ["front", "side"])

        for demo in [squat, benchmark, lunge, pulldown] {
            let first = try XCTUnwrap(demo.angles.first)
            let last = try XCTUnwrap(demo.angles.last)
            XCTAssertNotEqual(first.pose(at: 0), last.pose(at: 0))
        }
    }

    func testCuesFollowKeyPosesAndCableRemainsAttached() throws {
        let pulldown = try firstAngle(for: "lat-pulldown")
        let secondPosition = pulldown.secondsPerFrame + pulldown.holdDuration(at: 1) / 2
        XCTAssertEqual(pulldown.frameIndex(at: secondPosition), 1)
        XCTAssertEqual(pulldown.pose(at: secondPosition), pulldown.frames[1])
        XCTAssertNotEqual(pulldown.cue(at: 0), pulldown.cue(at: 1))

        let firstCable = try XCTUnwrap(pulldown.frames[0].supports.first(where: \.isCable))
        let secondCable = try XCTUnwrap(pulldown.frames[1].supports.first(where: \.isCable))
        XCTAssertEqual(firstCable.start, secondCable.start)
        XCTAssertGreaterThan(secondCable.end.y, firstCable.end.y)
    }

    func testRepresentativeMotionLandmarks() throws {
        let squat = try firstAngle(for: "air-squat")
        let upright = squat.pose(at: 0)
        let lowered = squat.pose(at: squat.duration / 2)
        XCTAssertGreaterThan(lowered.head.y, upright.head.y)
        XCTAssertEqual(lowered.segments.last?.end, upright.segments.last?.end)

        let incline = try firstAngle(for: "incline-push-up")
        let top = incline.pose(at: 0)
        let bottom = incline.pose(at: incline.duration / 2)
        let bench = try XCTUnwrap(top.supports.dropFirst().first)
        let wrist = try XCTUnwrap(top.segments.dropLast(3).last?.end)
        XCTAssertGreaterThan(bottom.head.y, top.head.y)
        XCTAssertEqual(wrist, bottom.segments.dropLast(3).last?.end)
        XCTAssertEqual(wrist.y, bench.start.y, accuracy: 0.015)
        XCTAssertGreaterThan(wrist.x, bench.start.x)
        XCTAssertLessThan(wrist.x, bench.end.x)

        let walk = try firstAngle(for: "brisk-walk")
        let run = try firstAngle(for: "easy-run")
        XCTAssertLessThan(run.duration, walk.duration)
        let trailingRunToe = run.pose(at: 0).segments.filter(\.isRear).last?.end
        let trailingWalkToe = walk.pose(at: 0).segments.filter(\.isRear).last?.end
        XCTAssertLessThan(try XCTUnwrap(trailingRunToe).y, try XCTUnwrap(trailingWalkToe).y)
    }

    private func firstAngle(for id: String) throws -> ExerciseDemonstration.Angle {
        try XCTUnwrap(ExerciseDemonstration.demo(for: id)?.angles.first, id)
    }

    private func points(in pose: ExerciseDemonstration.Pose) -> [ExerciseDemonstration.Point] {
        [pose.head] + pose.joints + (pose.segments + pose.supports).flatMap { [$0.start, $0.end] }
    }
}
