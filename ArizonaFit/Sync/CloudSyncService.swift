import Foundation
import CloudKit

/// Keeps training data in step across the person's devices through their private iCloud database.
/// One record ("training") holds the whole JSON as an asset; each sync fetches it, merges it with
/// this device's copy (`TrainingMerge`), and saves the result. Opt-in from Settings.
@MainActor
final class CloudSyncService: ObservableObject {
    enum Status: Equatable {
        case off
        case syncing
        case synced(Date)
        case unavailable(String)
        case failed(String)

        var text: String {
            switch self {
            case .off: return "Off"
            case .syncing: return "Syncing…"
            case .synced(let date): return "Synced \(date.formatted(.relative(presentation: .named)))"
            case .unavailable(let why): return why
            case .failed(let why): return "Couldn't sync: \(why)"
            }
        }
    }

    static let containerID = "iCloud.com.danclayton.ArizonaFit"

    /// iCloud is built in only when the app is signed with the iCloud entitlement
    /// (a paid developer team; see Config/Shared.xcconfig). Without it, CloudKit calls would crash.
    #if ICLOUD_SYNC
    static let isAvailable = true
    #else
    static let isAvailable = false
    #endif
    private static let enabledKey = "iCloudSyncEnabled"
    private static let recordID = CKRecord.ID(recordName: "training")

    @Published private(set) var status: Status = .off
    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled { Task { await sync() } } else { status = .off }
        }
    }

    private let store: TrainingStore
    private var pending: Task<Void, Never>?
    private var isSyncing = false
    private lazy var database = CKContainer(identifier: Self.containerID).privateCloudDatabase

    init(store: TrainingStore) {
        self.store = store
        self.isEnabled = Self.isAvailable && UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    /// Syncs a few seconds after a local change, so a burst of changes is one upload.
    func scheduleSync() {
        guard Self.isAvailable, isEnabled else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    func sync() async {
        // Syncs the device owner's training only (it's their iCloud).
        guard Self.isAvailable, isEnabled, !isSyncing, store.isPrimaryUser else { return }
        isSyncing = true
        defer { isSyncing = false }
        status = .syncing

        do {
            let account = try await CKContainer(identifier: Self.containerID).accountStatus()
            guard account == .available else {
                status = .unavailable("Sign in to iCloud in Settings to sync.")
                return
            }
            for attempt in 1...3 {
                do {
                    try await syncOnce()
                    status = .synced(Date())
                    return
                } catch let error as CKError where error.code == .serverRecordChanged && attempt < 3 {
                    continue   // another device saved in between: fetch and merge again
                }
            }
        } catch {
            status = .failed(error.localizedDescription)
            DiagnosticLog.shared.record("iCloud sync failed: \(error.localizedDescription)")
        }
    }

    private func syncOnce() async throws {
        let existing = try await fetchRecord()
        var merged = store.data
        if let existing, let remote = try Self.data(in: existing) {
            merged = TrainingMerge.merge(local: store.data, remote: remote)
            store.replaceAll(with: merged)
            if merged == remote { return }   // iCloud already has everything
        }
        let record = existing ?? CKRecord(recordType: "Training", recordID: Self.recordID)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("training-\(UUID().uuidString).json")
        try JSONFileStore<TrainingData>.encode(merged).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        record["data"] = CKAsset(fileURL: url)
        record["updatedAt"] = Date() as NSDate
        _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
            .saveResults[Self.recordID]?.get()
    }

    private func fetchRecord() async throws -> CKRecord? {
        do {
            return try await database.record(for: Self.recordID)
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    private static func data(in record: CKRecord) throws -> TrainingData? {
        guard let asset = record["data"] as? CKAsset, let url = asset.fileURL else { return nil }
        return try JSONFileStore<TrainingData>.decode(Data(contentsOf: url))
    }
}
