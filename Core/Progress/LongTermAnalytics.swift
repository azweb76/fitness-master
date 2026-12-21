import Foundation

enum AnalyticsPeriod: String, CaseIterable, Identifiable, Sendable {
    case fourWeeks, twelveWeeks, sixMonths, year, allTime

    var id: Self { self }

    var title: String {
        switch self {
        case .fourWeeks: String(localized: "4 weeks")
        case .twelveWeeks: String(localized: "12 weeks")
        case .sixMonths: String(localized: "6 months")
        case .year: String(localized: "Yearly")
        case .allTime: String(localized: "All time")
        }
    }

    func range(now: Date, earliest: Date?, calendar: Calendar) -> Range<Date> {
        let component = bucketComponent(now: now, earliest: earliest, calendar: calendar)
        let current = calendar.dateInterval(of: component, for: now)?.start ?? now
        let offset: Int
        switch self {
        case .fourWeeks: offset = -3
        case .twelveWeeks: offset = -11
        case .sixMonths: offset = -5
        case .year: offset = -11
        case .allTime:
            let first = min(earliest ?? now, now)
            return (calendar.dateInterval(of: component, for: first)?.start ?? first)..<now
        }
        return (calendar.date(byAdding: component, value: offset, to: current) ?? current)..<now
    }

    func bucketComponent(now: Date, earliest: Date?, calendar: Calendar) -> Calendar.Component {
        switch self {
        case .fourWeeks, .twelveWeeks: return .weekOfYear
        case .sixMonths, .year: return .month
        case .allTime:
            let threshold = calendar.date(byAdding: .year, value: -2, to: now) ?? now
            return (earliest ?? now) < threshold ? .year : .month
        }
    }
}

struct LongTermAnalytics: Sendable {
    struct Bucket: Identifiable, Sendable {
        let start: Date
        var id: Date { start }
        var minutes = 0.0
        var workoutDays = 0
        var completedSets = 0
        var loadVolume = 0.0
        var runSeconds = 0.0
        var runMeters = 0.0
        var recoveryTotal = 0.0
        var recoveryCount = 0

        var pace: Double? { runMeters > 0 ? runSeconds / (runMeters / 1000) : nil }
        var recovery: Double? { recoveryCount > 0 ? recoveryTotal / Double(recoveryCount) : nil }
    }

    let range: Range<Date>
    let bucketComponent: Calendar.Component
    let buckets: [Bucket]
    let benchmarks: [BenchmarkResult]
    let strength: [ExerciseTrend]
    let assumesLegacyWeightUnits: Bool

    init(period: AnalyticsPeriod, log: TrainingLog, benchmarks: [BenchmarkResult], units: UnitSystem, now: Date,
         includeStrength: Bool = true) {
        let calendar = log.calendar
        let measured = benchmarks.filter { $0.isMeasured && $0.date < now }
        let earliest = [log.workouts.first?.date, log.external.first?.startDate, measured.map(\.date).min()]
            .compactMap { $0 }.min()
        let range = period.range(now: now, earliest: earliest, calendar: calendar)
        let component = period.bucketComponent(now: now, earliest: earliest, calendar: calendar)
        self.range = range
        bucketComponent = component
        self.benchmarks = measured.filter { range.contains($0.date) }.sorted { $0.date < $1.date }
        let workouts = log.workouts.filter { range.contains($0.date) }
        let external = log.external.filter { range.contains($0.startDate) }

        func bucketStart(_ date: Date) -> Date {
            calendar.dateInterval(of: component, for: date)?.start ?? range.lowerBound
        }

        var values: [Date: Bucket] = [:]
        var start = range.lowerBound
        while start < range.upperBound {
            values[start] = Bucket(start: start)
            guard let next = calendar.date(byAdding: component, value: 1, to: start), next > start else { break }
            start = next
        }
        let normalized = workouts.map { workout in
            guard let recorded = workout.replay?.units ?? workout.loggedWeightUnits, recorded != units else { return workout }
            var copy = workout
            let factor = recorded == .imperial ? 0.45359237 : 1 / 0.45359237
            for index in copy.log.indices {
                if let weight = copy.log[index].result?.weight {
                    copy.log[index].result?.weight = weight * factor
                }
            }
            return copy
        }
        let filteredLog = TrainingLog(workouts: workouts, external: external, calendar: calendar)
        for day in filteredLog.workoutDays { values[bucketStart(day)]?.workoutDays += 1 }
        for workout in normalized {
            let start = bucketStart(workout.date)
            values[start]?.minutes += workout.minutes
            let sets = workout.log.filter { !$0.skipped }
            values[start]?.completedSets += sets.count
            for set in sets {
                guard let weight = set.result?.weight, weight.isFinite, weight > 0,
                      let reps = set.result?.reps, reps > 0 else { continue }
                values[start]?.loadVolume += weight * Double(reps)
            }
            let outdoorIDs = Set(sets.map(\.exerciseID)).intersection(OutdoorCardio.outdoorIDs)
            if outdoorIDs == [ExerciseLibrary.ID.easyRun], let route = workout.route {
                let meters = route.distanceMeters
                let seconds = route.movingSeconds
                if meters.isFinite, meters >= 500, seconds.isFinite, seconds > 0 {
                    values[start]?.runSeconds += seconds
                    values[start]?.runMeters += meters
                }
            }
            if let drop = workout.heartRateSummary?.recoveryBpm, drop.isFinite {
                values[start]?.recoveryTotal += drop
                values[start]?.recoveryCount += 1
            }
        }
        for workout in external {
            let start = bucketStart(workout.startDate)
            if workout.minutes.isFinite, workout.minutes > 0 {
                values[start]?.minutes += workout.minutes
            }
            if let pace = workout.paceSecondsPerKm, pace.isFinite, pace > 0,
               let meters = workout.distanceMeters, meters.isFinite {
                values[start]?.runSeconds += workout.durationSeconds
                values[start]?.runMeters += meters
            }
        }
        buckets = values.values.sorted { $0.start < $1.start }

        strength = includeStrength ? StrengthTrends(workouts: normalized, calendar: calendar).trends() : []
        assumesLegacyWeightUnits = workouts.contains { workout in
            workout.replay?.units == nil && workout.loggedWeightUnits == nil && workout.log.contains { !$0.skipped && ($0.result?.weight ?? 0) > 0 }
        }
    }
}
