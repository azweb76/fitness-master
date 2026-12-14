import Foundation

/// Saves one Codable value as a JSON file (atomic writes). Used for all local data, like PianoMaster.
struct JSONFileStore<Value: Codable>: Sendable {
    let url: URL

    init(url: URL) {
        self.url = url
    }

    /// `Application Support/FitnessMaster/<name>`.
    static func applicationSupport(named name: String) -> JSONFileStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return JSONFileStore(url: base.appendingPathComponent("FitnessMaster", isDirectory: true).appendingPathComponent(name))
    }

    func load() throws -> Value? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        return try Self.decoder.decode(Value.self, from: data)
    }

    func save(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try Self.encoder.encode(value)
        try data.write(to: url, options: .atomic)
    }

    func delete() throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    static func encode(_ value: Value) throws -> Data { try encoder.encode(value) }
    static func decode(_ data: Data) throws -> Value { try decoder.decode(Value.self, from: data) }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
