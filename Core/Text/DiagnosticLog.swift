import Foundation

/// A small rolling log of app events (rep counts, heart-rate connection, sync), attached to feedback reports.
/// Kept in UserDefaults, newest last, at most `limit` lines. Never contains health values beyond rep counts.
struct DiagnosticLog: @unchecked Sendable {   // UserDefaults is thread-safe
    static let key = "diagnosticLog"
    var limit = 300
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static let shared = DiagnosticLog()

    var lines: [String] { defaults.stringArray(forKey: Self.key) ?? [] }

    func record(_ event: String, at date: Date = Date()) {
        var all = lines
        all.append("\(ISO8601DateFormatter().string(from: date)) \(event)")
        if all.count > limit { all.removeFirst(all.count - limit) }
        defaults.set(all, forKey: Self.key)
    }

    func clear() { defaults.removeObject(forKey: Self.key) }

    /// The text attached to a feedback report.
    func report(appVersion: String, build: String, device: String, system: String, note: String) -> String {
        ([
            "Arizona Fit feedback",
            "Version: \(appVersion) (\(build))",
            "Device: \(device), \(system)",
            "",
            note.isEmpty ? "(no message)" : note,
            "",
            "--- Recent events ---",
        ] + lines).joined(separator: "\n") + "\n"
    }
}
