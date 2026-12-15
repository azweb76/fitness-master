import Foundation
import Combine

/// Apple Health data used by Insights (recovery, body, VO2 max), loaded on demand and kept for the session.
@MainActor
final class InsightsLoader: ObservableObject {
    @Published private(set) var recovery: [RecoveryDay] = []
    @Published private(set) var body: [BodyMeasurement] = []
    @Published private(set) var vo2Max: [(date: Date, value: Double)] = []
    @Published private(set) var isLoading = false
    private var loadedAt: Date?
    private let health: HealthService

    init(health: HealthService) {
        self.health = health
    }

    /// Reloads when older than 10 minutes (or when forced, e.g. pull to refresh).
    func load(force: Bool = false) async {
        if !force, let loadedAt, Date().timeIntervalSince(loadedAt) < 600 { return }
        guard health.isAvailable, health.hasRequestedAccess else { return }
        isLoading = true
        async let recovery = health.recoveryDays(days: 60)
        async let body = health.bodyMeasurements(days: 365)
        async let vo2 = health.vo2Max(days: 365)
        let (r, b, v) = await (recovery, body, vo2)
        self.recovery = r
        self.body = b
        self.vo2Max = v
        loadedAt = Date()
        isLoading = false
    }

    /// Today's readiness against the previous 30 days.
    var readinessToday: Readiness? {
        let calendar = Calendar.current
        guard let today = recovery.last(where: { calendar.isDateInToday($0.day) }) else { return nil }
        let history = recovery.filter { $0.day < today.day }.suffix(30)
        return Readiness.score(today: today, history: Array(history))
    }

    /// Readiness for each of the last `days` days that has data, oldest first.
    func readinessHistory(days: Int) -> [(day: Date, readiness: Readiness)] {
        recovery.enumerated().suffix(days).compactMap { index, day in
            let history = Array(recovery.prefix(index).suffix(30))
            return Readiness.score(today: day, history: history).map { (day.day, $0) }
        }
    }

    var recoveryByDay: [Date: RecoveryDay] {
        Dictionary(recovery.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Latest bodyweight in kg, if Health has one.
    var latestWeightKg: Double? {
        body.last { $0.kind == .weight }?.value
    }

    func add(_ measurement: BodyMeasurement) async -> Bool {
        let saved = await health.save(measurement)
        if saved { await load(force: true) }
        return saved
    }
}
