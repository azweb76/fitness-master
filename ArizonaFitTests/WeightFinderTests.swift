import XCTest
@testable import ArizonaFit

final class WeightFinderTests: XCTestCase {
    typealias Set = WeightFinder.CalibrationSet

    func testEstimatesMaxWithRepsInReserve() {
        // 10 reps at 100 with 0 left: Epley 133.3. With 2 left it counts as 12.
        XCTAssertEqual(WeightFinder.estimateMax(weight: 100, set: Set(reps: 10, repsInReserve: 0))!, 133.33, accuracy: 0.01)
        XCTAssertEqual(WeightFinder.estimateMax(weight: 100, set: Set(reps: 10, repsInReserve: 2))!, 140, accuracy: 0.01)
        XCTAssertNil(WeightFinder.estimateMax(weight: 100, set: Set(reps: 0)))
        XCTAssertNil(WeightFinder.estimateMax(weight: 10, set: Set(reps: 25)))
    }

    func testWorkingWeightsAreAbout75And85Percent() {
        XCTAssertEqual(WeightFinder.percent(forReps: 10), 0.73, accuracy: 0.01)
        XCTAssertEqual(WeightFinder.percent(forReps: 5), 0.83, accuracy: 0.01)
        let result = WeightFinder.analyze(weight: 30, sets: [Set(reps: 10, repsInReserve: 0)], increment: 5, unit: "lb")!
        XCTAssertEqual(result.hypertrophy, 25)   // 40 × 0.73 = 29.2 → 25
        XCTAssertEqual(result.strength, 30)      // 40 × 0.83 = 33.3 → 30
        XCTAssertNil(result.repDrop)
        XCTAssertEqual(result.verdict, .right)
    }

    func testBigRepDropIsTooHeavy() {
        let sets = [Set(reps: 10, repsInReserve: 0), Set(reps: 8, repsInReserve: 0), Set(reps: 6, repsInReserve: 0)]
        let result = WeightFinder.analyze(weight: 50, sets: sets, increment: 5, unit: "lb")!
        XCTAssertEqual(result.repDrop!, 0.4, accuracy: 0.001)
        XCTAssertEqual(result.verdict, .tooHeavy)
        XCTAssertLessThanOrEqual(result.hypertrophy, 45)
    }

    func testEasySetsAreTooLight() {
        let sets = [Set(reps: 10, repsInReserve: 3), Set(reps: 10, repsInReserve: 3), Set(reps: 10, repsInReserve: 3)]
        let result = WeightFinder.analyze(weight: 20, sets: sets, increment: 5, unit: "lb")!
        XCTAssertEqual(result.verdict, .tooLight)
        XCTAssertGreaterThanOrEqual(result.hypertrophy, 25)
    }

    func testRoundingNeverGoesBelowOneIncrement() {
        XCTAssertEqual(WeightFinder.round(3, increment: 5), 5)
        XCTAssertEqual(WeightFinder.round(17.4, increment: 2.5), 15)
    }

    func testRPEMapping() {
        XCTAssertEqual(WeightFinder.rpe(repsInReserve: 0), 10)
        XCTAssertEqual(WeightFinder.rpe(repsInReserve: 5), 7)
        XCTAssertEqual(WeightFinder.repsInReserve(rpe: 8), 2)
    }
}

final class EffortProgressionTests: XCTestCase {
    private func set(_ index: Int, reps: Int, weight: Double = 25, rpe: Int? = nil, speeds: [Double]? = nil) -> LoggedSet {
        let t = Date(timeIntervalSince1970: 0)
        var result = SetResult(reps: reps, weight: weight, rpe: rpe)
        result.repSpeeds = speeds
        return LoggedSet(position: WorkoutPosition(block: 0, set: index), exerciseID: "goblet-squat",
                         target: .reps(10), result: result, skipped: false, startedAt: t, endedAt: t)
    }

    func testEasySetsJumpTwoIncrements() {
        let log = [set(0, reps: 10, rpe: 7), set(1, reps: 10, rpe: 7)]
        XCTAssertEqual(Progression.nextWeight(for: "goblet-squat", lastSession: log), 35)
    }

    func testFlatBarSpeedJumpsTwoIncrements() {
        let fast = [0.8, 0.8, 0.79, 0.78]
        let log = [set(0, reps: 10, speeds: fast), set(1, reps: 10, speeds: fast)]
        XCTAssertEqual(Progression.nextWeight(for: "goblet-squat", lastSession: log), 35)
    }

    func testBigSlowdownHolds() {
        let grind = [0.8, 0.7, 0.5, 0.4]
        let log = [set(0, reps: 10), set(1, reps: 10, speeds: grind)]
        XCTAssertEqual(Progression.nextWeight(for: "goblet-squat", lastSession: log), 25)
    }

    func testCalibratedWeightUsedWithoutHistory() {
        let squat = ExerciseLibrary.bundled.exercise(id: "goblet-squat")!
        let suggestion = ProgressionSuggestion.make(exercise: squat, lastSession: [], plannedReps: 10, readiness: nil,
                                                    units: .imperial, calibrated: 30)
        XCTAssertEqual(suggestion.weight, 30)
        XCTAssertNotNil(suggestion.reason)
    }

    func testProfileDecodesWithoutWorkingWeights() throws {
        let profile = try JSONFileStore<TrainingProfile>.decode(#"{"daysPerWeek":3}"#.data(using: .utf8)!)
        XCTAssertTrue(profile.workingWeights.isEmpty)
    }
}

final class WeightFinderWatchTests: XCTestCase {
    typealias Set = WeightFinder.CalibrationSet

    func testRepTiming() {
        // Reps at 2, 4, 6, 8.5, 11.5 s: durations 2, 2, 2, 2.5, 3.
        let set = Set(reps: 5, repTimes: [2, 4, 6, 8.5, 11.5])
        XCTAssertEqual(set.repDurations, [2, 2, 2, 2.5, 3])
        XCTAssertEqual(set.secondsPerRep!, 2.3, accuracy: 0.001)
        XCTAssertEqual(set.tempoLoss!, 1 - 2.0 / 3.0, accuracy: 0.001)
        XCTAssertNil(Set(reps: 2, repTimes: [2, 4]).tempoLoss)
    }

    func testVelocityLossWinsOverTempo() {
        let set = Set(reps: 5, velocityLoss: 0.5, repTimes: [2, 4, 6, 8, 10])
        XCTAssertEqual(set.slowdown, 0.5)
    }

    func testWatchTempersRepsLeft() {
        // Said 3 left, but the bar slowed a lot: count one fewer.
        XCTAssertEqual(WeightFinder.repsToFailure(Set(reps: 10, repsInReserve: 3, velocityLoss: 0.5)), 12)
        // Said 0 left, but barely slowed: count one more.
        XCTAssertEqual(WeightFinder.repsToFailure(Set(reps: 10, repsInReserve: 0, velocityLoss: 0.05)), 11)
        // Watch only.
        XCTAssertEqual(WeightFinder.repsToFailure(Set(reps: 10, velocityLoss: 0.35)), 11)
        XCTAssertEqual(WeightFinder.repsToFailure(Set(reps: 10)), 10)
    }
}
