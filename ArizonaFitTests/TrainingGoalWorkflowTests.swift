import XCTest
@testable import ArizonaFit

final class TrainingGoalWorkflowTests: XCTestCase {
    @MainActor
    private func withStore(_ run: (TrainingStore, JSONFileStore<TrainingData>) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = JSONFileStore<TrainingData>(url: folder.appendingPathComponent("owner.json"))
        let guest = JSONFileStore<TrainingData>(url: folder.appendingPathComponent("guest.json"))
        try run(TrainingStore(file: file), guest)
    }

    func testLegacyProfileDefaultsToGeneralFitness() throws {
        let profile = try JSONDecoder().decode(TrainingProfile.self, from: Data(#"{"daysPerWeek":3}"#.utf8))
        XCTAssertEqual(profile.goal, .generalFitness)
        XCTAssertEqual(profile.daysPerWeek, 3)
        XCTAssertNil(profile.planDuration)
    }

    @MainActor
    func testOngoingPlanSchedulesTodayAndRollsForwardWithTheSameCommitment() throws {
        try withStore { store, _ in
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let setup = try XCTUnwrap(store.previewPlan(goal: .endurance, duration: .ongoing,
                                                        daysPerWeek: 5, goalMinutes: 20))
            XCTAssertTrue(store.applyGoalChange(setup, goalMinutes: 20, now: now))
            XCTAssertTrue(store.setBenchmarkEstimate(pushUps: 8, plankSeconds: 30, squatsIn60: 15,
                                                     runWalkMeters: 1500, profile: store.profile,
                                                     goalMinutes: 60, now: now))
            let first = try XCTUnwrap(store.data.program)
            let calendar = Calendar.current
            let schedule = try XCTUnwrap(store.data.activeSchedule)
            XCTAssertEqual(schedule.weekdays, TrainingSchedule.defaultWeekdays(frequency: 5))
            XCTAssertEqual(first.weeks.first?.sessions.count, 5)
            XCTAssertTrue(first.weeks.flatMap(\.sessions).contains { $0.kind == .hiit })
            let firstEntry = try XCTUnwrap(schedule.entries.first)
            guard case .session(let session, _, _, _, _) = TodayPlan(
                data: store.data, now: firstEntry.day.date(in: calendar)).action else {
                return XCTFail("Today should show the calendar's session")
            }
            XCTAssertEqual(session.id, firstEntry.id)

            let lastDay = try XCTUnwrap(schedule.entries.map(\.day).max())
            store.advanceCalendarPlanIfNeeded(goalMinutes: 60, now: lastDay.date(in: calendar))
            XCTAssertEqual(store.data.program, first)
            let rollover = lastDay.adding(1, calendar: calendar).date(in: calendar)
            let preview = try XCTUnwrap(store.calendarBlockPreview(goalMinutes: 60, startingOn: rollover, calendar: calendar))
            let previewEntries = try XCTUnwrap(preview.activeSchedule?.entries.filter { $0.day > lastDay })
            XCTAssertEqual(store.data.program, first)
            XCTAssertEqual(store.data.activeSchedule, schedule)
            store.advanceCalendarPlanIfNeeded(goalMinutes: 60, now: rollover)
            let next = try XCTUnwrap(store.data.program)
            XCTAssertNotEqual(next.id, first.id)
            XCTAssertEqual(next.resolvedGoal, .endurance)
            XCTAssertEqual(next.weeks.first?.sessions.first?.plan.blocks, first.weeks.first?.sessions.first?.plan.blocks)
            XCTAssertTrue(store.data.activeSchedule?.entries.contains(firstEntry) == true)
            let scheduledEntries = try XCTUnwrap(store.data.activeSchedule?.entries.filter { $0.day > lastDay })
            XCTAssertEqual(previewEntries.map(\.day), scheduledEntries.map(\.day))
            XCTAssertEqual(previewEntries.map(\.kind), scheduledEntries.map(\.kind))
            store.advanceCalendarPlanIfNeeded(goalMinutes: 60, now: rollover)
            XCTAssertEqual(store.data.program, next)
            store.retryLoad()
            XCTAssertEqual(store.profile.planDuration, .ongoing)
            XCTAssertEqual(store.profile.planMinutes, 20)
        }
    }

    @MainActor
    func testFixedPlanScheduleStopsAtTheEndDate() throws {
        try withStore { store, _ in
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let calendar = Calendar.current
            let end = TrainingDay(now, calendar: calendar).adding(9, calendar: calendar)
            let setup = try XCTUnwrap(store.previewPlan(goal: .muscleGrowth, duration: .endsOn(end),
                                                        daysPerWeek: 4, goalMinutes: 30))
            XCTAssertTrue(store.applyGoalChange(setup, goalMinutes: 30, now: now))
            XCTAssertTrue(store.setBenchmarkEstimate(pushUps: 8, plankSeconds: 30, squatsIn60: 15,
                                                     runWalkMeters: 1500, profile: store.profile,
                                                     goalMinutes: 30, now: now))
            let program = try XCTUnwrap(store.data.program)
            let schedule = try XCTUnwrap(store.data.activeSchedule)
            let first = try XCTUnwrap(schedule.entries.first)
            XCTAssertEqual(schedule.endDay, end)
            XCTAssertTrue(schedule.entries.allSatisfy { $0.day <= end })
            let after = end.adding(1, calendar: calendar)
            XCTAssertNil(schedule.move(id: first.id, to: after, today: TrainingDay(now, calendar: calendar),
                                       completed: [], allowSwap: false, activeIDs: [first.id]))
            let later = after.date(in: calendar)
            XCTAssertEqual(schedule.status(onEmptyDay: after), .planEnded)
            XCTAssertNil(store.calendarBlockPreview(goalMinutes: 30, startingOn: later, calendar: calendar))
            store.advanceCalendarPlanIfNeeded(goalMinutes: 30, now: later)
            XCTAssertEqual(store.data.program, program)
            XCTAssertNil(store.data.scheduledSession(on: later))
            XCTAssertEqual(TodayPlan(data: store.data, now: later).action, .calendar(.planEnded))

            let replacement = try XCTUnwrap(store.previewPlan(goal: store.profile.goal, duration: .ongoing,
                daysPerWeek: store.profile.daysPerWeek, goalMinutes: 30, now: later))
            XCTAssertTrue(replacement.replacesProgram)
            XCTAssertEqual(store.data.program, program)
            XCTAssertEqual(store.data.activeSchedule, schedule)
            XCTAssertTrue(store.applyGoalChange(replacement, goalMinutes: 30, now: later))
            XCTAssertEqual(store.profile.planDuration, .ongoing)
            XCTAssertFalse(store.data.planHasEnded(on: later, calendar: calendar))
            XCTAssertNotNil(store.data.scheduledSession(on: later, calendar: calendar))
        }
    }

    @MainActor
    func testGoalBeforeBenchmarkPersistsAcrossProfilesAndProgramRebuilds() throws {
        try withStore { store, guest in
            let original = try XCTUnwrap(store.previewGoalChange(to: .strength, goalMinutes: 20))
            XCTAssertNil(original.program)
            store.load(file: guest, isPrimaryUser: false)
            XCTAssertFalse(store.applyGoalChange(original, goalMinutes: 20))
            XCTAssertEqual(store.profile.goal, .generalFitness)

            let guestPreview = try XCTUnwrap(store.previewGoalChange(to: .fiveK, goalMinutes: 20))
            XCTAssertTrue(store.applyGoalChange(guestPreview, goalMinutes: 20))
            store.retryLoad()
            XCTAssertEqual(store.profile.goal, .fiveK)

            let first = Date(timeIntervalSince1970: 1_800_000_000)
            XCTAssertTrue(store.setBenchmarkEstimate(pushUps: 8, plankSeconds: 30, squatsIn60: 15,
                                                     runWalkMeters: 1500, profile: store.profile,
                                                     goalMinutes: 20, now: first))
            XCTAssertEqual(store.data.program?.resolvedGoal, .fiveK)
            store.rebuildProgram(goalMinutes: 30, advance: true, now: first + 1)
            XCTAssertEqual(store.data.program?.resolvedGoal, .fiveK)
            XCTAssertEqual(store.currentLevel, .build)

            let retest = BenchmarkResult(date: first + 2, pushUps: 10, plankSeconds: 40,
                                         squatsIn60: 20, runWalkMeters: 1700)
            XCTAssertTrue(store.recordBenchmark(retest, goalMinutes: 30))
            XCTAssertEqual(store.data.program?.resolvedGoal, .fiveK)
        }
    }

    @MainActor
    func testPreviewMakesNoChangesAndApplyPreservesWorkoutAndCalendarHistory() throws {
        try withStore { store, _ in
            let first = Date(timeIntervalSince1970: 1_800_000_000)
            let result = BenchmarkResult(date: first, pushUps: 8, plankSeconds: 30,
                                         squatsIn60: 15, runWalkMeters: 1500)
            XCTAssertTrue(store.recordBenchmark(result, goalMinutes: 20))
            let program = try XCTUnwrap(store.data.program)
            var schedule = TrainingSchedule(programID: program.id, weekdays: [2, 3, 4, 6], updatedAt: first)
            schedule.arrange(program: program, from: TrainingDay(first, calendar: .current),
                             completed: [], calendar: .current)
            XCTAssertTrue(store.saveSchedule(schedule, replacing: nil, completed: [], now: first))
            let oldEntry = try XCTUnwrap(schedule.entries.first)
            let original = store.data
            let proposal = try XCTUnwrap(store.previewGoalChange(to: .mobility, goalMinutes: 20))
            XCTAssertTrue(proposal.replacesProgram)
            XCTAssertEqual(store.data, original)
            XCTAssertFalse(store.applyGoalChange(proposal, goalMinutes: 30, now: first))
            XCTAssertEqual(store.data, original)

            let workout = CompletedWorkout(programSessionID: oldEntry.id, kind: oldEntry.kind, title: "Training",
                summary: WorkoutSummary(startedAt: first, endedAt: first + 900, activeSeconds: 900,
                                        completedSets: 1, skippedSets: 0, volume: 0, endedEarly: false), log: [])
            XCTAssertTrue(store.record(workout))
            XCTAssertTrue(store.applyGoalChange(proposal, goalMinutes: 20, now: first + 14 * 86_400))
            XCTAssertEqual(store.data.program, proposal.program)
            XCTAssertEqual(store.profile.goal, .mobility)
            XCTAssertTrue(store.log.completedSessionIDs.contains(oldEntry.id))
            XCTAssertTrue(store.data.activeSchedule?.entries.contains(oldEntry) == true)
            XCTAssertEqual(store.data.workouts, [workout])
            store.retryLoad()
            XCTAssertEqual(store.data.program, proposal.program)
            XCTAssertEqual(store.profile.goal, .mobility)
        }
    }

    @MainActor
    func testPreviewCannotReplaceNewlyGeneratedProgram() throws {
        try withStore { store, _ in
            let result = BenchmarkResult(date: Date(), pushUps: 8, plankSeconds: 30,
                                         squatsIn60: 15, runWalkMeters: 1500)
            XCTAssertTrue(store.recordBenchmark(result, goalMinutes: 20))
            let preview = try XCTUnwrap(store.previewGoalChange(to: .endurance, goalMinutes: 20))
            store.rebuildProgram(goalMinutes: 20)
            let current = store.data
            XCTAssertFalse(store.applyGoalChange(preview, goalMinutes: 20))
            XCTAssertEqual(store.data, current)
        }
    }
}
