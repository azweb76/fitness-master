import Foundation

/// How a typed number moves when the + or − beside its field is tapped.
enum NumberStep {
    /// The first tap on an empty field sets the starting value as it is. A value between steps goes to the nearest
    /// step in that direction.
    static func stepped(_ value: Double?, up: Bool, by step: Double, in range: ClosedRange<Double>,
                        startingAt start: Double) -> Double {
        guard let value, value.isFinite else { return start.clamped(to: range) }
        // A hair of slack, so 0.3 counts as three steps of 0.1.
        let steps = value / step
        let next = up ? (steps + 1e-6).rounded(.down) + 1 : (steps - 1e-6).rounded(.up) - 1
        // Rounded so 0.1 + 0.2 shows as 0.3.
        return ((next * step * 1e6).rounded() / 1e6).clamped(to: range)
    }

    /// Nil when the text isn't a number.
    static func value(_ text: String, locale: Locale = .current) -> Double? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        guard let value = try? Double(text, format: .number.locale(locale)), value.isFinite else { return nil }
        return value
    }

    static func text(_ value: Double, fractionDigits: Int, locale: Locale = .current) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...fractionDigits)).locale(locale))
    }
}
