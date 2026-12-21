import XCTest
@testable import ArizonaFit

final class CoachCuesTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 2_000_000)

    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    private func plan() -> WorkoutPlan {
        WorkoutPlan(title: "Test", blocks: [
            .straightSets("goblet-squat", count: 2, target: .reps(10), weight: 25, recovery: .rest(30)),
            PlannedBlock(ExerciseLibrary.ID.plank, sets: [PlannedSet(.duration(seconds: 60))]),
        ])
    }

    func testCuesFollowTheWorkout() {
        var engine = WorkoutEngine(plan: plan())
        var coach = CoachTracker()
        XCTAssertEqual(coach.cues(engine: engine, now: t0), [])

        engine.start(at: t0)
        XCTAssertEqual(coach.cues(engine: engine, now: t0),
                       [.startSet(exerciseID: "goblet-squat", set: 1, of: 2, target: .reps(10), weight: 25)])
        XCTAssertEqual(coach.cues(engine: engine, now: at(1)), [])

        // The watch counts: 3 more, 2 more, last one, each once.
        XCTAssertEqual(coach.cues(engine: engine, now: at(10), countedReps: 7), [.repsLeft(3)])
        XCTAssertEqual(coach.cues(engine: engine, now: at(11), countedReps: 8), [.repsLeft(2)])
        XCTAssertEqual(coach.cues(engine: engine, now: at(12), countedReps: 9), [.repsLeft(1)])
        XCTAssertEqual(coach.cues(engine: engine, now: at(13), countedReps: 9), [])

        // Rest: announced once, then 10 seconds and 3, 2, 1.
        engine.completeSet(SetResult(reps: 10, weight: 25), at: at(20))
        XCTAssertEqual(coach.cues(engine: engine, now: at(20)),
                       [.rest(seconds: 30, kind: .rest, nextExerciseID: "goblet-squat")])
        XCTAssertEqual(coach.cues(engine: engine, now: at(30)), [])
        XCTAssertEqual(coach.cues(engine: engine, now: at(41)), [.countdown(10)])
        XCTAssertEqual(coach.cues(engine: engine, now: at(47.5)), [.countdown(3)])
        XCTAssertEqual(coach.cues(engine: engine, now: at(48.5)), [.countdown(2)])
        XCTAssertEqual(coach.cues(engine: engine, now: at(49.2)), [.countdown(1)])
        XCTAssertEqual(coach.cues(engine: engine, now: at(49.6)), [])

        engine.tick(now: at(50))
        XCTAssertEqual(coach.cues(engine: engine, now: at(50)),
                       [.startSet(exerciseID: "goblet-squat", set: 2, of: 2, target: .reps(10), weight: 25)])

        // Pausing and resuming doesn't repeat the set.
        engine.pause(at: at(55))
        XCTAssertEqual(coach.cues(engine: engine, now: at(56)), [])
        engine.resume(at: at(60))
        XCTAssertEqual(coach.cues(engine: engine, now: at(61)), [])

        // Straight into the plank: halfway, then the countdown, then the finish.
        engine.completeSet(SetResult(reps: 10, weight: 25), at: at(70))
        _ = coach.cues(engine: engine, now: at(70))
        engine.skipRest(at: at(71))
        XCTAssertEqual(coach.cues(engine: engine, now: at(71)),
                       [.startSet(exerciseID: ExerciseLibrary.ID.plank, set: 1, of: 1, target: .duration(seconds: 60), weight: nil)])
        XCTAssertEqual(coach.cues(engine: engine, now: at(100)), [])
        XCTAssertEqual(coach.cues(engine: engine, now: at(102)), [.halfway])
        XCTAssertEqual(coach.cues(engine: engine, now: at(122)), [.countdown(10)])
        engine.tick(now: at(131))
        let finish = coach.cues(engine: engine, now: at(131))
        XCTAssertEqual(finish.count, 1)
        guard case .finished(_, let sets)? = finish.first else { return XCTFail("expected the finish") }
        XCTAssertEqual(sets, 3)
        XCTAssertEqual(coach.cues(engine: engine, now: at(132)), [])
    }

    func testShortRestsSkipTheTenSecondWarning() {
        var engine = WorkoutEngine(plan: WorkoutPlan(title: "Tabata", blocks: [
            .straightSets("high-knees", count: 2, target: .duration(seconds: 20), recovery: .rest(10)),
        ]))
        var coach = CoachTracker()
        engine.start(at: t0)
        _ = coach.cues(engine: engine, now: t0)
        XCTAssertEqual(coach.cues(engine: engine, now: at(10.5)), [.countdown(10)])   // 20 s of work is long enough
        engine.tick(now: at(20))
        XCTAssertEqual(coach.cues(engine: engine, now: at(20)),
                       [.rest(seconds: 10, kind: .rest, nextExerciseID: "high-knees")])
        XCTAssertEqual(coach.cues(engine: engine, now: at(21)), [])                    // no "10 seconds" in a 10 s rest
        XCTAssertEqual(coach.cues(engine: engine, now: at(27.5)), [.countdown(3)])
    }

    func testSpeechPreferencesKeepEssentialCuesAndControlCountdowns() {
        XCTAssertTrue(CoachDetail.minimal.includes(.water))
        XCTAssertTrue(CoachDetail.minimal.includes(.zone(.easeOff)))
        XCTAssertFalse(CoachDetail.minimal.includes(.halfway))
        XCTAssertFalse(CoachDetail.minimal.includes(.repsLeft(2)))
        XCTAssertTrue(CoachDetail.standard.includes(.halfway))
        XCTAssertTrue(CoachDetail.detailed.includes(.repsLeft(2)))
        XCTAssertEqual([10, 3, 2, 1].filter(CoachCountdown.off.includes), [])
        XCTAssertEqual([10, 3, 2, 1].filter(CoachCountdown.finalSeconds.includes), [3, 2, 1])
        XCTAssertEqual([10, 3, 2, 1].filter(CoachCountdown.tenAndFinal.includes), [10, 3, 2, 1])
    }
}
