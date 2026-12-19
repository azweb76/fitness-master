import Foundation
import Combine

/// Apple Health data used by Insights (recovery, body, VO2 max), loaded on demand and kept for the session.
@MainActor
final class InsightsLoader: ObservableObject {
    @Published private(set) var recovery: [RecoveryDay] = []
    @Published private(set) var body: [BodyMeasurement] = []
    @Published private(set) var vo2Max: [(date: Date, value: Double)] = []
    /// Average steps a day over the last 30 days, for health age.
    @Published private(set) var averageSteps: Double?
    /// When you woke up today, for the body battery.
    @Published private(set) var wakeTime: Date?
    /// Today's heart-rate readings, for the body battery.
    @Published private(set) var heartRateToday: [HeartRateSample] = []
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
        async let steps = health.averageDailySteps(days: 30)
        async let wake = health.lastWakeTime()
        async let heart = health.heartRateSamples(from: Calendar.current.startOfDay(for: Date()), to: Date())
        let (r, b, v) = await (recovery, body, vo2)
        let (s, w, h) = await (steps, wake, heart)
        self.recovery = r
        self.body = b
        self.vo2Max = v
        self.averageSteps = s
        self.wakeTime = w
        self.heartRateToday = h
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

    /// Today's body battery. `activities`: today's workouts from the app and from Health.
    func bodyBattery(activities: [BodyBattery.Activity], now: Date = Date()) -> BodyBattery? {
        guard health.hasRequestedAccess, !recovery.isEmpty || !heartRateToday.isEmpty else { return nil }
        let calendar = Calendar.current
        let wake = wakeTime.flatMap { calendar.isDate($0, inSameDayAs: now) ? $0 : nil }
        return BodyBattery.compute(readiness: readinessToday, wake: wake, now: now, activities: activities,
                                   heartRate: heartRateToday,
                                   restingHeartRate: health.restingHeartRate.map(Double.init),
                                   maxHeartRate: health.maxHeartRate)
    }

    /// Health age from the last 30 days. `weeklyExerciseMinutes` comes from the workout log.
    func healthAge(weeklyExerciseMinutes: Double?, units: UnitSystem, now: Date = Date()) -> HealthAge? {
        guard let age = health.age else { return nil }
        let monthAgo = now.addingTimeInterval(-30 * 86_400)
        let recent = recovery.filter { $0.day >= monthAgo }
        let sleep = recent.compactMap(\.sleepHours)
        let latest: (BodyMeasurement.Kind) -> Double? = { kind in
            self.body.last { $0.kind == kind && $0.date >= now.addingTimeInterval(-180 * 86_400) }?.value
        }
        let inputs = HealthAge.Inputs(
            age: age, sex: health.sex,
            vo2Max: vo2Max.last { $0.date >= now.addingTimeInterval(-180 * 86_400) }?.value,
            restingHeartRate: Readiness.median(recent.compactMap(\.restingHeartRate)),
            hrv: Readiness.median(recent.compactMap(\.hrv)),
            sleepHours: sleep.isEmpty ? nil : sleep.reduce(0, +) / Double(sleep.count),
            dailySteps: averageSteps,
            weeklyExerciseMinutes: weeklyExerciseMinutes,
            waistCm: latest(.waist), bodyFat: latest(.bodyFat),
            imperial: units == .imperial)
        return HealthAge.estimate(inputs)
    }

    func add(_ measurement: BodyMeasurement) async -> Bool {
        let saved = await health.save(measurement)
        if saved { await load(force: true) }
        return saved
    }
}
