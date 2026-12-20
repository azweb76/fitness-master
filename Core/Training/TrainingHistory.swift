import Foundation

struct TrainingHistory: Sendable {
    enum Completion: String, CaseIterable, Identifiable, Sendable {
        case completed, partial, unclassified
        var id: Self { self }

        var title: String {
            switch self {
            case .completed: String(localized: "Completed")
            case .partial: String(localized: "Partial")
            case .unclassified: String(localized: "Unclassified")
            }
        }
    }

    struct Filters: Equatable, Sendable {
        var query = ""
        var start: Date?
        var end: Date?
        var activity: String?
        var source: Source?
        var equipment: Equipment?
        var completion: Completion?
        var recordsOnly = false

        var hasFilters: Bool {
            start != nil || end != nil || activity != nil || source != nil || equipment != nil
                || completion != nil || recordsOnly
        }
    }

    enum Source: Hashable, Sendable {
        case arizonaFit
        case health(String)

        var title: String {
            switch self {
            case .arizonaFit: "Arizona Fit"
            case .health(let name): name
            }
        }
    }

    struct Row: Identifiable, Sendable {
        var id: UUID { entry.id }
        let entry: HistoryEntry
        let title: String
        let activity: String
        let source: Source
        let completion: Completion
        let isRecord: Bool
        let exercises: [String]
        let equipment: Set<Equipment>
        let searchText: String
    }

    let rows: [Row]
    let activities: [String]
    let sources: [Source]

    init(log: TrainingLog, library: ExerciseLibrary = .bundled) {
        let recordIDs = log.recordSummary().workoutIDs
        let exercisesByID = Dictionary(uniqueKeysWithValues: library.exercises.map { ($0.id, $0) })
        rows = log.history.map { entry in
            switch entry {
            case .app(let workout):
                let ids = Set(workout.log.map(\.exerciseID)).sorted()
                let exercises = ids.map { exercisesByID[$0]?.name ?? $0 }
                let activity = workout.kind?.title ?? String(localized: "Other workout")
                let completion: Completion
                if workout.durationRecord?.completion == .partial || workout.programCredit?.attemptWasPartial == true
                    || workout.summary.endedEarly || workout.summary.skippedSets > 0 {
                    completion = .partial
                } else {
                    completion = .completed
                }
                return Row(entry: entry, title: workout.title, activity: activity, source: .arizonaFit,
                           completion: completion, isRecord: recordIDs.contains(workout.id), exercises: exercises,
                           equipment: Set(ids.compactMap { exercisesByID[$0] }.flatMap(\.equipment)),
                           searchText: Self.fold(([workout.title, activity] + exercises + ids).joined(separator: "\n")))
            case .health(let workout):
                return Row(entry: entry, title: workout.activityName, activity: workout.activityName,
                           source: .health(workout.sourceName), completion: .unclassified, isRecord: false,
                           exercises: [], equipment: [], searchText: Self.fold(workout.activityName))
            }
        }
        activities = Set(rows.map(\.activity)).sorted()
        sources = Set(rows.map(\.source)).sorted { $0.title < $1.title }
    }

    func matching(_ filters: Filters, calendar: Calendar = .current) -> [Row] {
        let terms = Self.fold(filters.query).split(whereSeparator: \.isWhitespace)
        let start = filters.start.map { calendar.startOfDay(for: $0) }
        let end = filters.end.flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) }
        return rows.filter { row in
            (start.map { row.entry.date >= $0 } ?? true)
                && (end.map { row.entry.date < $0 } ?? true)
                && (filters.activity.map { row.activity == $0 } ?? true)
                && (filters.source.map { row.source == $0 } ?? true)
                && (filters.equipment.map { row.equipment.contains($0) } ?? true)
                && (filters.completion.map { row.completion == $0 } ?? true)
                && (!filters.recordsOnly || row.isRecord)
                && terms.allSatisfy { row.searchText.contains($0) }
        }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}
