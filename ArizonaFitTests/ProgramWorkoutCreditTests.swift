import XCTest
@testable import ArizonaFit

final class ProgramWorkoutCreditTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func block(_ id: String, count: Int = 2) -> PlannedBlock {
        .straightSets(id, count: count, target: .reps(5), recovery: .none)
    }

    private func attempt(_ session: ProgramSession, prescription: ProgramPrescription,
                         completed: Int, start date: Date? = nil) throws -> CompletedWorkout {
        let date = date ?? start
        var engine = WorkoutEngine(plan: prescription.plan)
        engine.start(at: date)
        for set in 0..<completed {
            engine.completeSet(SetResult(reps: 5, weight: 10), at: date + TimeInterval((set + 1) * 20))
        }
        if !engine.isFinished { engine.end(at: date + TimeInterval(completed * 20)) }
        return CompletedWorkout(programSessionID: session.id, kind: session.kind, title: session.plan.title,
                                summary: try XCTUnwrap(engine.summary), log: engine.log,
                                programCredit: prescription.targets.credit(for: engine))
    }

    func testPartialKeepsActivityAndWatchOffersOnlyRemainingSets() throws {
        let session = ProgramSession(kind: .strengthA, plan: WorkoutPlan(title: "Strength", blocks: [block("push-up", count: 3)]))
        let next = ProgramSession(kind: .strengthB, plan: session.plan)
        let program = Program(title: "Block", weeks: [ProgramWeek(number: 1, isDeload: false, sessions: [session, next])])
        let first = try attempt(session, prescription: ProgramPrescription(plan: session.plan), completed: 1)
        var data = TrainingData()
        data.program = program
        data.workouts = [first]
        let partial = TrainingLog(workouts: data.workouts)

        XCTAssertEqual(partial.programStatus(for: session.id), .partial)
        XCTAssertEqual(partial.nextSession(in: program)?.session.id, session.id)
        XCTAssertEqual(partial.minutes(on: start), 20.0 / 60)
        XCTAssertEqual(partial.streak(now: start), 1)
        let option = try XCTUnwrap(WatchContext.make(from: data, now: start).next)
        XCTAssertEqual(option.programSessionID, session.id)
        XCTAssertEqual(option.plan.totalSets, 2)
        XCTAssertEqual(option.programTargets?.positionsByBlock.first?.map(\.set), [1, 2])

        let continuation = partial.prescription(for: session)
        let offline = try attempt(session, prescription: continuation, completed: 1, start: start + 60)
        let offlineOption = try XCTUnwrap(option.applyingLocalWorkouts([offline]))
        XCTAssertEqual(offlineOption.plan.totalSets, 1)
        XCTAssertEqual(offlineOption.programTargets?.positionsByBlock.first?.map(\.set), [2])
        let second = try attempt(session, prescription: continuation, completed: 2, start: start + 120)
        XCTAssertNil(option.applyingLocalWorkouts([offline, second]))
        data.workouts.append(second)
        let complete = TrainingLog(workouts: data.workouts)
        XCTAssertEqual(complete.completedSessionIDs, [session.id])
        XCTAssertEqual(complete.nextSession(in: program)?.session.id, next.id)
        let report = try XCTUnwrap(WeeklyReport.make(weekOf: start, data: data))
        XCTAssertEqual(report.programSessionsCompleted, 1)
        XCTAssertEqual(report.partialProgramWorkouts, 1)
        XCTAssertEqual(report.sets, 3)
        XCTAssertEqual(report.minutes, 1)
        XCTAssertEqual(report.volume, 150)
        XCTAssertEqual(TrainingLog(workouts: [first]).completedSessionIDs.count, 0)
    }

    func testSupersetContinuationKeepsOriginalOrderAndUnionIgnoresDuplicatePositions() throws {
        var a = block("push-up"), b = block("air-squat")
        a.supersetGroup = 1
        b.supersetGroup = 1
        let session = ProgramSession(kind: .strengthA, plan: WorkoutPlan(title: "Pair", blocks: [a, b]))
        let initial = ProgramPrescription(plan: session.plan)
        let one = try attempt(session, prescription: initial, completed: 1)
        let overlapping = try attempt(session, prescription: initial, completed: 1, start: start + 120)
        let log = TrainingLog(workouts: [one, overlapping])
        let remaining = log.prescription(for: session)
        XCTAssertEqual(remaining.plan.setOrder.map { remaining.plan.blocks[$0.block].exerciseID },
                       ["air-squat", "push-up", "air-squat"])
        XCTAssertEqual(remaining.plan.totalSets, 3)
        let next = try attempt(session, prescription: remaining, completed: 2, start: start + 240)
        let last = TrainingLog(workouts: [one, overlapping, next]).prescription(for: session)
        XCTAssertEqual(last.plan.totalSets, 1)
        let finish = try attempt(session, prescription: last, completed: 1, start: start + 360)
        XCTAssertEqual(TrainingLog(workouts: [one, overlapping, next, finish]).programStatus(for: session.id), .completed)
    }

    func testSkippedSetStaysPendingEvenAfterWorkoutEngineFinishes() throws {
        let session = ProgramSession(kind: .strengthA, plan: WorkoutPlan(title: "Strength", blocks: [block("push-up")]))
        let prescription = ProgramPrescription(plan: session.plan)
        var engine = WorkoutEngine(plan: session.plan)
        engine.start(at: start)
        engine.skipSet(at: start + 5)
        engine.completeSet(SetResult(reps: 5), at: start + 25)
        XCTAssertTrue(engine.isFinished)
        let workout = CompletedWorkout(programSessionID: session.id, kind: session.kind,
                                       title: session.plan.title, summary: try XCTUnwrap(engine.summary), log: engine.log,
                                       programCredit: prescription.targets.credit(for: engine))
        let log = TrainingLog(workouts: [workout])
        XCTAssertEqual(log.programStatus(for: session.id), .partial)
        XCTAssertEqual(log.prescription(for: session).targets.positionsByBlock, [[WorkoutPosition(block: 0, set: 0)]])
    }

    func testCompletedShorterPrescriptionGetsAdaptedCredit() throws {
        let session = ProgramSession(kind: .strengthA,
                                     plan: WorkoutPlan(title: "Strength", blocks: [block("push-up"), block("air-squat")]))
        var reduced = ProgramPrescription(plan: session.plan)
        reduced.targets.omitBlocks([1])
        reduced.plan.blocks.remove(at: 1)
        let incomplete = try attempt(session, prescription: reduced, completed: 1)
        XCTAssertEqual(TrainingLog(workouts: [incomplete]).programStatus(for: session.id), .partial)
        let complete = try attempt(session, prescription: reduced, completed: 2)
        XCTAssertEqual(TrainingLog(workouts: [complete]).programStatus(for: session.id), .completedAdapted)
        XCTAssertEqual(complete.summary.completedSets, 2)
    }

    func testManualCompletionMergesWithoutDuplicatingWorkoutAndDeletionWins() throws {
        let session = ProgramSession(kind: .strengthA, plan: WorkoutPlan(title: "Strength", blocks: [block("push-up")]))
        let workout = try attempt(session, prescription: ProgramPrescription(plan: session.plan), completed: 1)
        var local = TrainingData()
        local.workouts = [workout]
        var remote = local
        remote.workouts[0].programCredit?.markedCompleteAt = start + 60
        for merged in [TrainingMerge.merge(local: local, remote: remote), TrainingMerge.merge(local: remote, remote: local)] {
            XCTAssertEqual(merged.workouts.count, 1)
            let log = TrainingLog(workouts: merged.workouts)
            XCTAssertEqual(log.programStatus(for: session.id), .markedComplete)
            XCTAssertTrue(log.completedSessionIDs(before: start + 59).isEmpty)
            XCTAssertEqual(log.completedSessionIDs(before: start + 61), [session.id])
            XCTAssertEqual(merged.workouts[0].summary, workout.summary)
        }
        local.deletedWorkoutIDs.insert(workout.id)
        XCTAssertTrue(TrainingMerge.merge(local: local, remote: remote).workouts.isEmpty)
    }

    func testOlderEndedEarlyWorkoutKeepsItsHistoricalCredit() throws {
        let session = ProgramSession(kind: .strengthA, plan: WorkoutPlan(title: "Strength", blocks: [block("push-up")]))
        var legacy = try attempt(session, prescription: ProgramPrescription(plan: session.plan), completed: 1)
        legacy.programCredit = nil
        let bytes = try JSONFileStore<CompletedWorkout>.encode(legacy)
        let decoded = try JSONFileStore<CompletedWorkout>.decode(bytes)
        XCTAssertTrue(decoded.summary.endedEarly)
        XCTAssertEqual(TrainingLog(workouts: [decoded]).programStatus(for: session.id), .completed)
    }
}
