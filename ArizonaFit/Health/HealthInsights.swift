import Foundation
import HealthKit

/// Apple Health reads for Insights: recovery (HRV, resting heart rate, sleep), body measurements and VO2 max.
extension HealthService {
    /// One entry per day for the last `days` days, oldest first. Days with no data are left out.
    func recoveryDays(days: Int, now: Date = Date()) async -> [RecoveryDay] {
        guard isAvailable, hasRequestedAccess else { return [] }
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)) ?? now
        async let hrv = dailyAverages(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), from: start, to: now)
        async let resting = dailyAverages(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), from: start, to: now)
        async let sleep = sleepHours(from: start.addingTimeInterval(-86_400), to: now)
        let (hrvByDay, restingByDay, sleepByDay) = await (hrv, resting, sleep)
        let allDays = Set(hrvByDay.keys).union(restingByDay.keys).union(sleepByDay.keys)
        return allDays.sorted().map { day in
            RecoveryDay(day: day, hrv: hrvByDay[day], restingHeartRate: restingByDay[day], sleepHours: sleepByDay[day])
        }
    }

    /// Average of a quantity per calendar day.
    private func dailyAverages(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit,
                               from start: Date, to end: Date) async -> [Date: Double] {
        let samples = await quantitySamples(identifier, from: start, to: end, limit: 5000)
        let calendar = Calendar.current
        var sums: [Date: (total: Double, count: Int)] = [:]
        for sample in samples {
            let day = calendar.startOfDay(for: sample.startDate)
            var entry = sums[day] ?? (0, 0)
            entry.total += sample.quantity.doubleValue(for: unit)
            entry.count += 1
            sums[day] = entry
        }
        return sums.mapValues { $0.total / Double($0.count) }
    }

    func quantitySamples(_ identifier: HKQuantityTypeIdentifier, from start: Date, to end: Date,
                         limit: Int, order: SortOrder = .forward) async -> [HKQuantitySample] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(identifier),
                                         predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [SortDescriptor(\.startDate, order: order)],
            limit: limit)
        return (try? await descriptor.result(for: store)) ?? []
    }

    /// Hours asleep per night, keyed by the day you woke up.
    private func sleepHours(from start: Date, to end: Date) async -> [Date: Double] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis),
                                         predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [SortDescriptor(\.startDate)],
            limit: 10_000)
        guard let samples = try? await descriptor.result(for: store) else { return [:] }
        let asleep = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        let calendar = Calendar.current
        var hours: [Date: Double] = [:]
        // Several sources (watch, phone, apps) can overlap: keep the source with the most sleep per night.
        var bySource: [String: [Date: Double]] = [:]
        for sample in samples where asleep.contains(sample.value) {
            let day = calendar.startOfDay(for: sample.endDate)
            let source = sample.sourceRevision.source.bundleIdentifier
            bySource[source, default: [:]][day, default: 0] += sample.endDate.timeIntervalSince(sample.startDate) / 3600
        }
        for nights in bySource.values {
            for (day, value) in nights { hours[day] = max(hours[day] ?? 0, value) }
        }
        return hours
    }

    /// When you last woke up: the end of the latest sleep in the past 18 hours.
    func lastWakeTime(now: Date = Date()) async -> Date? {
        guard isAvailable, hasRequestedAccess else { return nil }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis),
                                         predicate: HKQuery.predicateForSamples(withStart: now.addingTimeInterval(-18 * 3600), end: now))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 200)
        guard let samples = try? await descriptor.result(for: store) else { return nil }
        let asleep = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        return samples.first { asleep.contains($0.value) }?.endDate
    }

    /// Average steps per day over the last `days` full days (today left out). Nil without step data.
    func averageDailySteps(days: Int, now: Date = Date()) async -> Double? {
        guard isAvailable, hasRequestedAccess else { return nil }
        let calendar = Calendar.current
        let end = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -days, to: end) else { return nil }
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.stepCount),
                                       predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
        guard let collection = try? await descriptor.result(for: store) else { return nil }
        var totals: [Double] = []
        collection.enumerateStatistics(from: start, to: end) { statistics, _ in
            if let sum = statistics.sumQuantity()?.doubleValue(for: .count()), sum > 0 { totals.append(sum) }
        }
        guard !totals.isEmpty else { return nil }
        return totals.reduce(0, +) / Double(totals.count)
    }

    /// Latest usable weight in the same one-year window as Body Composition.
    func latestBodyWeight(now: Date = Date()) async -> BodyMeasurement? {
        guard isAvailable, hasRequestedAccess else { return nil }
        let start = now.addingTimeInterval(-365 * 86_400)
        let samples = await quantitySamples(.bodyMass, from: start, to: now, limit: 1000, order: .reverse)
        let unit = HKUnit.gramUnit(with: .kilo)
        for sample in samples where (start...now).contains(sample.startDate) {
            let weight = sample.quantity.doubleValue(for: unit)
            if weight.isFinite, weight > 0 {
                return BodyMeasurement(kind: .weight, date: sample.startDate, value: weight)
            }
        }
        return nil
    }

    /// Weight, body fat, lean mass and waist in the last `days` days, oldest first.
    func bodyMeasurements(days: Int, now: Date = Date()) async -> [BodyMeasurement] {
        guard isAvailable, hasRequestedAccess else { return [] }
        let start = now.addingTimeInterval(-Double(days) * 86_400)
        let kinds: [(BodyMeasurement.Kind, HKQuantityTypeIdentifier, HKUnit)] = [
            (.weight, .bodyMass, .gramUnit(with: .kilo)),
            (.bodyFat, .bodyFatPercentage, .percent()),
            (.leanMass, .leanBodyMass, .gramUnit(with: .kilo)),
            (.waist, .waistCircumference, .meterUnit(with: .centi)),
        ]
        var result: [BodyMeasurement] = []
        for (kind, identifier, unit) in kinds {
            for sample in await quantitySamples(identifier, from: start, to: now, limit: 1000) {
                result.append(BodyMeasurement(kind: kind, date: sample.startDate, value: sample.quantity.doubleValue(for: unit)))
            }
        }
        return result.sorted { $0.date < $1.date }
    }

    /// Saves a measurement entered in the app. Returns false when write access is off.
    func save(_ measurement: BodyMeasurement) async -> Bool {
        let (identifier, unit): (HKQuantityTypeIdentifier, HKUnit)
        switch measurement.kind {
        case .weight: (identifier, unit) = (.bodyMass, .gramUnit(with: .kilo))
        case .bodyFat: (identifier, unit) = (.bodyFatPercentage, .percent())
        case .waist: (identifier, unit) = (.waistCircumference, .meterUnit(with: .centi))
        case .leanMass: (identifier, unit) = (.leanBodyMass, .gramUnit(with: .kilo))
        }
        let type = HKQuantityType(identifier)
        guard isAvailable, store.authorizationStatus(for: type) == .sharingAuthorized else { return false }
        let sample = HKQuantitySample(type: type, quantity: HKQuantity(unit: unit, doubleValue: measurement.value),
                                      start: measurement.date, end: measurement.date)
        do {
            try await store.save(sample)
            return true
        } catch {
            return false
        }
    }

    /// VO2 max estimates (ml/kg/min) from Apple Watch walks and runs, oldest first.
    func vo2Max(days: Int, now: Date = Date()) async -> [(date: Date, value: Double)] {
        guard isAvailable, hasRequestedAccess else { return [] }
        let unit = HKUnit.literUnit(with: .milli).unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute()))
        return await quantitySamples(.vo2Max, from: now.addingTimeInterval(-Double(days) * 86_400), to: now, limit: 500)
            .map { ($0.startDate, $0.quantity.doubleValue(for: unit)) }
    }
}
