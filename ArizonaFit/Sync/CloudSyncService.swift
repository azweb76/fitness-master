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

    /// The production client uses CloudKit. Tests can hold a fetch or upload at an await.
    struct Client {
        var accountAvailable: @MainActor () async throws -> Bool
        var fetch: @MainActor () async throws -> CKRecord?
        var upload: @MainActor (CKRecord, TrainingData) async throws -> Void
    }

    @Published private(set) var status: Status = .off
    @Published var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            defaults.set(isEnabled, forKey: Self.enabledKey)
            scopeChanged()
        }
    }

    private let store: TrainingStore
    private let defaults: UserDefaults
    private let debounce: Duration
    private var pending: Task<Void, Never>?
    private var running: Task<Void, Never>?
    private var syncRequested = false
    private var scope = UUID()
    private lazy var database = CKContainer(identifier: Self.containerID).privateCloudDatabase
    private var client: Client?

    init(store: TrainingStore, defaults: UserDefaults = .standard, client: Client? = nil,
         debounce: Duration = .seconds(3)) {
        self.store = store
        self.defaults = defaults
        self.client = client
        self.debounce = debounce
        self.isEnabled = (Self.isAvailable || client != nil) && defaults.bool(forKey: Self.enabledKey)
        store.onProfileLoad = { [weak self] in self?.scopeChanged() }
    }

    private var canRun: Bool {
        (Self.isAvailable || client != nil) && isEnabled && store.allowsOwnerServices
    }

    private func scopeChanged() {
        scope = UUID()
        pending?.cancel()
        pending = nil
        running?.cancel()
        syncRequested = canRun
        status = isEnabled ? .unavailable(String(localized: "Sync paused")) : .off
        startIfRequested()
    }

    /// Coalesces local changes. Changes made during an upload still request a follow-up.
    func scheduleSync() {
        guard canRun else { return }
        pending?.cancel()
        let scope = self.scope
        pending = Task { [weak self, debounce] in
            do { try await Task.sleep(for: debounce) } catch { return }
            guard let self, self.scope == scope, !Task.isCancelled else { return }
            self.pending = nil
            await self.sync()
        }
    }

    func sync() async {
        guard canRun else { return }
        syncRequested = true
        startIfRequested()
        await running?.value
    }

    private func startIfRequested() {
        guard canRun, running == nil, syncRequested else { return }
        syncRequested = false
        let token = store.generation
        let scope = self.scope
        running = Task { [weak self] in
            guard let self else { return }
            await self.run(token: token, scope: scope)
            self.running = nil
            self.startIfRequested()
        }
    }

    private func run(token: UUID, scope: UUID) async {
        do {
            try validate(token, scope)
            status = .syncing
            let available: Bool
            if let client {
                available = try await client.accountAvailable()
            } else {
                available = try await CKContainer(identifier: Self.containerID).accountStatus() == .available
            }
            try validate(token, scope)
            guard available else {
                status = .unavailable("Sign in to iCloud in Settings to sync.")
                return
            }
            for attempt in 1...3 {
                do {
                    try await syncOnce(token, scope)
                    try validate(token, scope)
                    status = .synced(Date())
                    return
                } catch let error as CKError where error.code == .serverRecordChanged && attempt < 3 {
                    try validate(token, scope)
                }
            }
        } catch {
            guard (try? validate(token, scope)) != nil else { return }
            status = .failed(error.localizedDescription)
            DiagnosticLog.shared.record("iCloud sync failed: \(error.localizedDescription)")
        }
    }

    private func validate(_ token: UUID, _ scope: UUID) throws {
        try Task.checkCancellation()
        guard canRun, self.scope == scope, store.canSync(token) else { throw CancellationError() }
    }

    private func syncOnce(_ token: UUID, _ scope: UUID) async throws {
        try validate(token, scope)
        let existing: CKRecord?
        if let client { existing = try await client.fetch() }
        else { existing = try await fetchRecord() }
        try validate(token, scope)
        var merged = store.data
        if let existing {
            guard let asset = existing["data"] as? CKAsset, let url = asset.fileURL else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let remote = try await Task.detached(priority: .utility) {
                try JSONFileStore<TrainingData>.decode(Data(contentsOf: url))
            }.value
            try validate(token, scope)
            guard await store.mergeFromCloud(remote) else { throw CocoaError(.fileWriteUnknown) }
            try validate(token, scope)
            merged = store.data
            if merged == remote { return }
        }
        let record = existing ?? CKRecord(recordType: "Training", recordID: Self.recordID)
        try validate(token, scope)
        if let client { try await client.upload(record, merged) }
        else { try await upload(record, data: merged) }
    }

    private func upload(_ record: CKRecord, data: TrainingData) async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("training-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try await Task.detached(priority: .utility) {
            try JSONFileStore<TrainingData>.encode(data).write(to: url)
        }.value
        try Task.checkCancellation()
        record["data"] = CKAsset(fileURL: url)
        record["updatedAt"] = Date() as NSDate
        let result = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
        guard let saved = result.saveResults[record.recordID] else { throw CocoaError(.fileWriteUnknown) }
        _ = try saved.get()
    }

    private func fetchRecord() async throws -> CKRecord? {
        do {
            return try await database.record(for: Self.recordID)
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }
}
