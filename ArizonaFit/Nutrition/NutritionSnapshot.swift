import Foundation

enum NutritionMetric: String, CaseIterable {
    case water, caffeine, protein, carbohydrates
}

struct NutritionReading {
    let id: UUID
    let date: Date
    let amount: Double
    let sourceID: String
    let sourceName: String
}

struct NutritionSourceTotal: Identifiable {
    let id: String
    let name: String
    let amount: Double
}

struct NutritionSnapshot {
    enum Read {
        case loaded([Date: [NutritionSourceTotal]])
        case unavailable
    }

    let calendar: Calendar
    let today: Date
    let reads: [NutritionMetric: Read]
    private let waterReadings: [(date: Date, amount: Double)]

    init(now: Date, calendar: Calendar, readings: [NutritionMetric: [NutritionReading]]) {
        self.calendar = calendar
        today = calendar.startOfDay(for: now)
        let unique = readings.mapValues { readings in
            var seen = Set<UUID>()
            return readings.filter { $0.date <= now && seen.insert($0.id).inserted }
        }
        waterReadings = (unique[.water] ?? []).map { ($0.date, $0.amount) }
        reads = unique.mapValues { readings in
            let days = Dictionary(grouping: readings) { calendar.startOfDay(for: $0.date) }
            return .loaded(days.mapValues { entries in
                Dictionary(grouping: entries, by: \.sourceID).compactMap { id, sourceEntries in
                    guard let first = sourceEntries.first else { return nil }
                    return NutritionSourceTotal(id: id, name: first.sourceName,
                                                amount: sourceEntries.reduce(0) { $0 + $1.amount })
                }.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
            })
        }
    }

    static func waterDays(ending now: Date, calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
    }

    static func weeks(ending now: Date, calendar: Calendar) -> [Date] {
        guard let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        return (0..<4).compactMap { calendar.date(byAdding: .weekOfYear, value: -$0, to: start) }
    }

    func read(_ metric: NutritionMetric) -> Read {
        reads[metric] ?? .unavailable
    }

    func sources(_ metric: NutritionMetric, day: Date) -> [NutritionSourceTotal] {
        guard case let .loaded(days) = read(metric) else { return [] }
        return days[day] ?? []
    }

    func total(_ metric: NutritionMetric, day: Date) -> Double? {
        let entries = sources(metric, day: day)
        return entries.isEmpty ? nil : entries.reduce(0) { $0 + $1.amount }
    }

    func waterTotal(since start: Date, through end: Date) -> Double? {
        let entries = waterReadings.filter { start <= $0.date && $0.date <= end }
        return entries.isEmpty ? nil : entries.reduce(0) { $0 + $1.amount }
    }

    func weeklyTotal(_ metric: NutritionMetric, starting week: Date) -> Double? {
        guard case let .loaded(days) = read(metric),
              let end = calendar.date(byAdding: .weekOfYear, value: 1, to: week) else { return nil }
        let entries = days.filter { (week..<end).contains($0.key) }.values.joined()
        return entries.isEmpty ? nil : entries.reduce(0) { $0 + $1.amount }
    }
}
