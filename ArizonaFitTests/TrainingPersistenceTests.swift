import XCTest
@testable import ArizonaFit

@MainActor
final class TrainingPersistenceTests: XCTestCase {
    private func withFolder(_ test: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try test(folder)
    }

    func testStartingEstimatesSeedPlanWithoutBenchmarkHistoryOrCredit() throws {
        try withFolder { folder in
            let file = JSONFileStore<TrainingData>(url: folder.appendingPathComponent("training.json"))
            let store = TrainingStore(file: file)
            let date = Date(timeIntervalSinceReferenceDate: 10_000)
            let profile = TrainingProfile(daysPerWeek: 4)

            XCTAssertFalse(store.setBenchmarkEstimate(pushUps: -1, plankSeconds: 0, squatsIn60: 15,
                                                      runWalkMeters: 0, profile: profile, goalMinutes: 25))
            XCTAssertFalse(store.setBenchmarkEstimate(pushUps: 0, plankSeconds: 0, squatsIn60: 15,
                                                      runWalkMeters: .infinity, profile: profile, goalMinutes: 25))
            XCTAssertFalse(store.data.hasCompletedOnboarding)
            XCTAssertTrue(store.setBenchmarkEstimate(pushUps: 0, plankSeconds: 0, squatsIn60: 15,
                                                     runWalkMeters: 0, profile: profile, goalMinutes: 25, now: date))

            let reloaded = TrainingStore(file: file)
            XCTAssertTrue(reloaded.data.hasCompletedOnboarding)
            XCTAssertEqual(reloaded.profile, profile)
            let estimate = try XCTUnwrap(reloaded.data.benchmarkEstimate)
            XCTAssertEqual(estimate.date, date)
            XCTAssertFalse(estimate.isMeasured)
            XCTAssertEqual(estimate.pushUps, 0)
            XCTAssertEqual(estimate.runWalkMeters, 0)
            XCTAssertEqual(reloaded.data.programBenchmark, estimate)
            XCTAssertFalse(reloaded.canSetBenchmarkEstimate)
            XCTAssertTrue(reloaded.data.benchmarks.isEmpty)
            XCTAssertTrue(reloaded.data.workouts.isEmpty)
            XCTAssertTrue(reloaded.log.completedSessionIDs.isEmpty)
            guard case .session(let session, let week, _, _, _) = TodayPlan(data: reloaded.data, now: date).action else {
                return XCTFail("Expected a training session after saving estimates")
            }
            XCTAssertEqual(week, 1)
            XCTAssertNotEqual(session.kind, .benchmark)
            let beforeRebuild = reloaded.data.program?.id
            reloaded.rebuildProgram(goalMinutes: 20, now: date)
            XCTAssertNotEqual(reloaded.data.program?.id, beforeRebuild)

            let measured = BenchmarkResult(date: date.addingTimeInterval(1), pushUps: 15, plankSeconds: 60,
                                           squatsIn60: 30, runWalkMeters: 2_000)
            XCTAssertTrue(measured.isMeasured)
            XCTAssertEqual(BenchmarkComparison(baseline: estimate, retest: measured).compared, 0)
            XCTAssertFalse(reloaded.recordBenchmark(estimate, goalMinutes: 20))
            XCTAssertTrue(reloaded.recordBenchmark(measured, goalMinutes: 20))
            XCTAssertEqual(reloaded.data.baselineBenchmark, measured)
            XCTAssertEqual(reloaded.data.programBenchmark, measured)
            XCTAssertEqual(reloaded.data.benchmarks, [measured])
            XCTAssertEqual(reloaded.data.benchmarkEstimate, estimate)
        }
    }

    func testLegacyFileLoadsAndNewerSchemaIsProtected() throws {
        try withFolder { folder in
            let file = JSONFileStore<TrainingData>(url: folder.appendingPathComponent("training.json"))
            XCTAssertFalse(TrainingStore(file: file).loadFailed)
            try Data(#"{"hasCompletedOnboarding":true,"profile":{"daysPerWeek":5}}"#.utf8).write(to: file.url)
            let store = TrainingStore(file: file)
            XCTAssertTrue(store.data.hasCompletedOnboarding)
            XCTAssertEqual(store.profile.daysPerWeek, 5)
            XCTAssertTrue(store.updateProfile { $0.daysPerWeek = 4 })
            XCTAssertNotNil((try JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [String: Any])?["schemaVersion"])

            let future = Data(#"{"schemaVersion":999}"#.utf8)
            try future.write(to: file.url, options: .atomic)
            store.retryLoad()
            XCTAssertTrue(store.loadFailed)
            XCTAssertNil(store.backupDate)
            store.restoreBackup()
            XCTAssertFalse(store.completeOnboarding(profile: TrainingProfile()))
            XCTAssertEqual(try Data(contentsOf: file.url), future)
        }
    }

    func testDamagedFileRestoresNewestValidBackupAndKeepsOriginal() throws {
        for damageNewestBackup in [false, true] {
            try withFolder { folder in
                let file = JSONFileStore<TrainingData>(url: folder.appendingPathComponent("training.json"))
                let store = TrainingStore(file: file)
                XCTAssertTrue(store.completeOnboarding(profile: TrainingProfile(daysPerWeek: 3)))
                XCTAssertTrue(store.updateProfile { $0.daysPerWeek = 4 })
                XCTAssertTrue(store.updateProfile { $0.daysPerWeek = 5 })
                let corrupt = Data("damaged history".utf8)
                try corrupt.write(to: file.url, options: .atomic)
                if damageNewestBackup {
                    try corrupt.write(to: file.url.appendingPathExtension("previous"), options: .atomic)
                }
                store.retryLoad()
                XCTAssertTrue(store.loadFailed)
                XCTAssertFalse(store.completeOnboarding(profile: TrainingProfile()))
                XCTAssertEqual(try Data(contentsOf: file.url), corrupt)
                XCTAssertNotNil(store.backupDate)
                store.restoreBackup()
                XCTAssertFalse(store.loadFailed)
                XCTAssertEqual(store.profile.daysPerWeek, damageNewestBackup ? 3 : 4)
                XCTAssertEqual(try Data(contentsOf: file.url.appendingPathExtension("damaged")), corrupt)
            }
        }
    }

    func testMissingPrimaryWithBackupDoesNotStartOver() throws {
        try withFolder { folder in
            let file = JSONFileStore<TrainingData>(url: folder.appendingPathComponent("training.json"))
            let store = TrainingStore(file: file)
            XCTAssertTrue(store.completeOnboarding(profile: TrainingProfile(daysPerWeek: 3)))
            XCTAssertTrue(store.updateProfile { $0.daysPerWeek = 4 })
            try file.delete()
            store.retryLoad()
            XCTAssertTrue(store.loadFailed)
            store.restoreBackup()
            XCTAssertFalse(store.loadFailed)
            XCTAssertEqual(store.profile.daysPerWeek, 3)
        }
    }

    func testFailedWritePreservesPublishedAndSavedDataWithoutNotification() throws {
        try withFolder { folder in
            let file = JSONFileStore<TrainingData>(url: folder.appendingPathComponent("training.json"))
            let store = TrainingStore(file: file)
            XCTAssertTrue(store.completeOnboarding(profile: TrainingProfile(daysPerWeek: 3)))
            let before = try Data(contentsOf: file.url)
            let obstacle = file.url.appendingPathExtension("previous")
            try FileManager.default.createDirectory(at: obstacle, withIntermediateDirectories: false)
            var notifications = 0
            store.onChange = { notifications += 1 }
            XCTAssertFalse(store.updateProfile { $0.daysPerWeek = 6 })
            XCTAssertEqual(store.profile.daysPerWeek, 3)
            XCTAssertEqual(try Data(contentsOf: file.url), before)
            XCTAssertEqual(notifications, 0)
            XCTAssertNotNil(store.saveError)
            try FileManager.default.removeItem(at: obstacle)
            XCTAssertTrue(store.updateProfile { $0.daysPerWeek = 6 })
            XCTAssertEqual(notifications, 1)
            XCTAssertNil(store.saveError)
        }
    }

    func testWatchWritesOnlyToOwnerAndRetriesAfterOwnerRecovery() throws {
        try withFolder { folder in
            let file = JSONFileStore<TrainingData>(url: folder.appendingPathComponent("owner.json"))
            let guest = JSONFileStore<TrainingData>(url: folder.appendingPathComponent("guest.json"))
            let store = TrainingStore(file: guest, isPrimaryUser: false, ownerFile: file)
            let workout = QuickLog.workout(exercise: try XCTUnwrap(ExerciseLibrary.bundled.exercise(id: "push-up")),
                                           sets: 1, reps: 10, seconds: nil, weight: nil, endingAt: Date())
            let damaged = Data("broken".utf8)
            try damaged.write(to: file.url)
            XCTAssertNil(store.primaryData())
            XCTAssertFalse(store.recordForPrimary(workout))
            XCTAssertEqual(try Data(contentsOf: file.url), damaged)
            XCTAssertTrue(store.data.workouts.isEmpty)
            XCTAssertFalse(store.allowsOwnerServices)
            try file.save(TrainingData())
            store.retryWatchWorkouts()
            XCTAssertTrue(store.recordForPrimary(workout))
            XCTAssertEqual(try file.load()?.workouts.map(\.id), [workout.id])
            XCTAssertTrue(store.data.workouts.isEmpty)
        }
    }

    func testRemovingGuestCleansOnlyTheirFiles() throws {
        try withFolder { folder in
            let people = HouseholdStore(file: JSONFileStore(url: folder.appendingPathComponent("household.json")))
            let guest = try XCTUnwrap(people.add(name: "Guest"))
            let guestFile = people.trainingFile(for: guest)
            let ownerFile = people.trainingFile(for: people.active)
            for file in [guestFile, ownerFile] {
                try file.save(TrainingData())
                try file.saveTraining(TrainingData())
                for ext in ["older", "active", "damaged"] { try Data().write(to: file.url.appendingPathExtension(ext)) }
            }
            XCTAssertTrue(people.remove(guest))
            XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)),
                           Set(["household.json", "training.json", "training.json.previous",
                                "training.json.older", "training.json.active", "training.json.damaged"]))
            XCTAssertFalse(people.remove(people.active))
        }
    }
}
