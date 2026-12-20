import Foundation

/// Saves one Codable value as a JSON file (atomic writes). Used for all local data, like PianoMaster.
struct JSONFileStore<Value: Codable>: Sendable {
    let url: URL

    init(url: URL) {
        self.url = url
    }

    /// `Application Support/ArizonaFit/<name>`.
    static func applicationSupport(named name: String) -> JSONFileStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return JSONFileStore(url: base.appendingPathComponent("ArizonaFit", isDirectory: true).appendingPathComponent(name))
    }

    func load() throws -> Value? {
        do {
            return try Self.decoder.decode(Value.self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    func save(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try Self.encoder.encode(value)
        try data.write(to: url, options: .atomic)
    }

    func delete() throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
            // Already deleted.
        } catch CocoaError.fileReadNoSuchFile {}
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
