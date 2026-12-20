import XCTest
@testable import ArizonaFit

final class WorkoutFeedbackTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func workout(_ exerciseID: String = "push-up", endingAt end: Date) throws -> CompletedWorkout {
        let plan = WorkoutPlan(title: "Workout", blocks: [
            .straightSets(exerciseID, count: 1, target: .reps(10), recovery: .none)
        ])
        var engine = WorkoutEngine(plan: plan)
        engine.start(at: end - 30)
        engine.completeSet(SetResult(reps: 10), at: end)
        return CompletedWorkout(title: plan.title, summary: try XCTUnwrap(engine.summary), log: engine.log)
    }

    func testMergeUsesNewestEditRegardlessOfDirectionAndKeepsOneWorkout() throws {
        let summary = try workout(endingAt: now - 60)
        let first = WorkoutFeedbackEdit(feedback: .init(difficulty: .tooEasy), now: now)
        let newer = WorkoutFeedbackEdit(feedback: .init(difficulty: .tooHard, notes: "Keep the load"), now: now, after: first)
        var local = TrainingData()
        local.workouts = [summary]
        local.workoutFeedback = [summary.id: first]
        var remote = local
        remote.workoutFeedback[summary.id] = newer
        let file = try JSONFileStore<TrainingData>.encode(remote)
        remote = try JSONFileStore<TrainingData>.decode(file)

        let forward = TrainingMerge.merge(local: local, remote: remote)
        let reverse = TrainingMerge.merge(local: remote, remote: local)
        XCTAssertEqual(forward.workoutFeedback, reverse.workoutFeedback)
        XCTAssertEqual(forward.workoutFeedback[summary.id], newer)
        XCTAssertEqual(forward.workouts, [summary])
        XCTAssertEqual(TrainingMerge.merge(local: forward, remote: remote), forward)
    }

    func testRemovalWinsATieAndADeletedWorkoutDiscardsTheFeedback() throws {
        let summary = try workout(endingAt: now - 60)
        var older = TrainingData()
        older.workouts = [summary]
        older.workoutFeedback[summary.id] = WorkoutFeedbackEdit(feedback: .init(difficulty: .justRight), now: now)
        var cleared = older
        cleared.workoutFeedback[summary.id] = WorkoutFeedbackEdit(feedback: nil, now: now)
        let merged = TrainingMerge.merge(local: older, remote: cleared)
        XCTAssertNotNil(merged.workoutFeedback[summary.id])
        XCTAssertNil(merged.workoutFeedback[summary.id]?.feedback)
        XCTAssertEqual(merged.workouts.count, 1)
        older.deletedWorkoutIDs.insert(summary.id)
        let deleted = TrainingMerge.merge(local: older, remote: merged)
        XCTAssertEqual(deleted.workouts.count, 0)
        XCTAssertTrue(deleted.workoutFeedback.isEmpty)
    }

    func testWeightedProgressionHoldsAnIncreaseAfterAHighEffortOrDiscomfortRating() throws {
        let exercise = try XCTUnwrap(ExerciseLibrary.bundled.exercise(id: "goblet-squat"))
        let sets = [entry(for: exercise.id, reps: 10, weight: 20)]
        func suggestion(_ feedback: WorkoutFeedback?, readiness: Readiness.Level? = nil) -> ProgressionSuggestion {
            ProgressionSuggestion.make(exercise: exercise, lastSession: sets, plannedReps: 10,
                                       readiness: readiness, units: .imperial, feedback: feedback)
        }
        XCTAssertEqual(suggestion(nil).weight, 25)
        XCTAssertEqual(suggestion(.init(difficulty: .justRight)).weight, 25)
        XCTAssertEqual(suggestion(.init(difficulty: .tooHard)).weight, 20)
        XCTAssertEqual(suggestion(.init(exertion: 9)).weight, 20)
        XCTAssertEqual(suggestion(.init(discomfort: [.knee])).weight, 20)
        XCTAssertEqual(suggestion(.init(discomfort: [.wrist])).weight, 25)
        XCTAssertEqual(suggestion(.init(difficulty: .tooEasy), readiness: .low).weight, 15)
    }

    func testEasyFeedbackOnlyIncreasesBodyweightTargetsWhenSetsSupportIt() throws {
        let exercise = try XCTUnwrap(ExerciseLibrary.bundled.exercise(id: "push-up"))
        func reps(_ log: [LoggedSet], feedback: WorkoutFeedback?, readiness: Readiness.Level? = nil) -> Int? {
            ProgressionSuggestion.make(exercise: exercise, lastSession: log, plannedReps: 10, readiness: readiness,
                                       units: .imperial, feedback: feedback).reps
        }
        let onTarget = [entry(for: exercise.id, reps: 10)]
        let easy = WorkoutFeedback(difficulty: .tooEasy)
        XCTAssertNil(reps(onTarget, feedback: nil))
        XCTAssertEqual(reps(onTarget, feedback: easy), 11)
        XCTAssertNil(reps([entry(for: exercise.id, reps: 9)], feedback: easy))
        XCTAssertNil(reps([entry(for: exercise.id, reps: 10, rpe: 9)], feedback: easy))
        XCTAssertNil(reps(onTarget, feedback: easy, readiness: .low))
        XCTAssertNil(reps([entry(for: exercise.id, reps: 12)], feedback: .init(discomfort: [.wrist])))
    }

    func testCoachUsesRelevantRecentFeedbackAndKeepsPlannedOverride() throws {
        let recent = try workout(endingAt: now - 3600)
        let plan = WorkoutPlan(title: "Next strength", blocks: [
            .straightSets("push-up", count: 2, target: .reps(10), recovery: .none)
        ])
        var data = TrainingData()
        data.benchmarks = [BenchmarkResult(date: now - 86_400, pushUps: 10)]
        data.program = Program(title: "Test", weeks: [
            ProgramWeek(number: 1, isDeload: false, sessions: [ProgramSession(kind: .strengthA, plan: plan)])
        ])
        data.workouts = [recent]
        func suggestion() -> DailyCoach.Recommendation { DailyCoach.recommend(.init(data: data, now: now)) }

        let normal = suggestion()
        guard case .session = normal.primary else { return XCTFail("Expected planned workout with no feedback") }
        data.workoutFeedback[recent.id] = WorkoutFeedbackEdit(feedback: .init(notes: "Private note"), now: now)
        XCTAssertEqual(suggestion(), normal)
        data.workoutFeedback[recent.id] = WorkoutFeedbackEdit(feedback: .init(difficulty: .tooHard), now: now)
        XCTAssertEqual(suggestion().primary, .routine(.mobility))
        XCTAssertEqual(suggestion().reasons, [.previousHighEffort])
        XCTAssertTrue(suggestion().alternatives.contains(normal.primary))

        data.workoutFeedback[recent.id] = WorkoutFeedbackEdit(feedback: .init(discomfort: [.wrist]), now: now)
        XCTAssertTrue(suggestion().reasons.contains(.previousDiscomfort))
        if case .routine(let routine) = suggestion().primary {
            XCTAssertTrue(routine.plan.blocks.allSatisfy { block in
                guard let exercise = ExerciseLibrary.bundled.exercise(id: block.exerciseID) else { return false }
                return !JointLoad.spots(for: exercise).contains(.wrist)
            })
        }
        data.workouts.append(try workout(endingAt: now - 1800))
        XCTAssertEqual(suggestion(), normal)
    }

    private func entry(for id: String, reps: Int, weight: Double? = nil, rpe: Int? = nil) -> LoggedSet {
        LoggedSet(position: WorkoutPosition(block: 0, set: 0), exerciseID: id, target: .reps(10),
                  result: SetResult(reps: reps, weight: weight, rpe: rpe), skipped: false,
                  startedAt: now - 60, endedAt: now)
    }
}
