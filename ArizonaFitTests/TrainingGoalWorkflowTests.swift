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
