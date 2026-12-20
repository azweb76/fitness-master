import CloudKit
import XCTest
@testable import ArizonaFit

@MainActor
final class CloudSyncIsolationTests: XCTestCase {
    private enum Interruption: CaseIterable {
        case switchToGuest, switchAwayAndBack, disableSync
    }

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func testInFlightFetchCannotMergeOrUploadAcrossProfileOrOptInChanges() async throws {
        for interruption in Interruption.allCases {
            let folder = try makeFolder()
            defer { try? FileManager.default.removeItem(at: folder) }
            let suite = "CloudSyncIsolationTests.\(UUID())"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            defaults.set(true, forKey: "iCloudSyncEnabled")
            let owner = JSONFileStore<TrainingData>(url: folder.appendingPathComponent("owner.json"))
            let guest = JSONFileStore<TrainingData>(url: folder.appendingPathComponent("guest.json"))
            let store = TrainingStore(file: owner)
            XCTAssertTrue(store.completeOnboarding(profile: TrainingProfile(daysPerWeek: 3)))
            var guestData = TrainingData()
            guestData.profile.daysPerWeek = 6
            try guest.save(guestData)
            var remote = TrainingData()
            remote.profile.daysPerWeek = 5
            remote.profileUpdatedAt = Date().addingTimeInterval(60)
            let asset = folder.appendingPathComponent("remote.json")
            try JSONFileStore<TrainingData>.encode(remote).write(to: asset)
            let remoteRecord = CKRecord(recordType: "Training")
            remoteRecord["data"] = CKAsset(fileURL: asset)
            let fetching = expectation(description: "First request waiting for remote data")
            var fetchCount = 0
            var response: CheckedContinuation<CKRecord?, Never>?
            var uploads: [TrainingData] = []
            let cloud = CloudSyncService(store: store, defaults: defaults, client: .init(
                accountAvailable: { true },
                fetch: {
                    fetchCount += 1
                    if fetchCount > 1 { return nil }
                    return await withCheckedContinuation {
                        response = $0
                        fetching.fulfill()
                    }
                },
                upload: { _, value in uploads.append(value) }))
            let sync = Task { await cloud.sync() }
            await fulfillment(of: [fetching], timeout: 3)
            guard let response else { return XCTFail("The fetch did not suspend") }
            switch interruption {
            case .switchToGuest:
                store.load(file: guest, isPrimaryUser: false)
            case .switchAwayAndBack:
                store.load(file: guest, isPrimaryUser: false)
                store.load(file: owner, isPrimaryUser: true)
            case .disableSync:
                cloud.isEnabled = false
            }
            response.resume(returning: remoteRecord)
            await sync.value
            if interruption == .switchAwayAndBack {
                await cloud.sync()
                XCTAssertTrue(uploads.allSatisfy { $0.profile.daysPerWeek == 3 })
                XCTAssertFalse(uploads.isEmpty)
            } else {
                XCTAssertTrue(uploads.isEmpty)
            }
            XCTAssertEqual(try owner.load()?.profile.daysPerWeek, 3)
            XCTAssertEqual(try guest.load()?.profile.daysPerWeek, 6)
            if interruption == .disableSync { XCTAssertEqual(cloud.status, .off) }
        }
    }

    func testEditDuringUploadGetsFollowUpAndConflictRefetches() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let suite = "CloudSyncIsolationTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "iCloudSyncEnabled")
        let store = TrainingStore(file: JSONFileStore(url: folder.appendingPathComponent("training.json")))
        let firstUpload = expectation(description: "First upload waiting")
        let retried = expectation(description: "Conflict retried")
        let followedUp = expectation(description: "Local edit synced in follow-up")
        var fetches = 0
        var uploads: [Int] = []
        var resumeUpload: CheckedContinuation<Void, Never>?
        let cloud = CloudSyncService(store: store, defaults: defaults, client: .init(
            accountAvailable: { true },
            fetch: { fetches += 1; return nil },
            upload: { _, data in
                uploads.append(data.profile.daysPerWeek)
                switch uploads.count {
                case 1:
                    await withCheckedContinuation {
                        resumeUpload = $0
                        firstUpload.fulfill()
                    }
                    throw CKError(.serverRecordChanged)
                case 2: retried.fulfill()
                case 3: followedUp.fulfill()
                default: XCTFail("Unexpected upload")
                }
            }), debounce: .zero)
        store.onChange = { cloud.scheduleSync() }
        let sync = Task { await cloud.sync() }
        await fulfillment(of: [firstUpload], timeout: 3)
        guard let resumeUpload else { return XCTFail("The upload did not suspend") }
        XCTAssertTrue(store.updateProfile { $0.daysPerWeek = 6 })
        resumeUpload.resume()
        await fulfillment(of: [retried, followedUp], timeout: 3)
        await sync.value
        XCTAssertEqual(fetches, 3)
        XCTAssertEqual(uploads, [4, 6, 6])
    }
}
