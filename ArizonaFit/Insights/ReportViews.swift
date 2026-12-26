import SwiftUI
import UniformTypeIdentifiers

/// Patterns between performance and sleep, HRV, time of day and rest days.
struct CorrelationsView: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var insights: InsightsLoader

    var body: some View {
        let findings = Correlations(workouts: training.insightWorkouts, recovery: insights.recoveryByDay).findings()
        List {
            if training.isShowingSampleData {
                Section { Label("Sample data preview", systemImage: "eye").foregroundStyle(.secondary) }
            }
            if findings.isEmpty {
                Section {
                    Text("Not enough data for patterns yet. After about 10 strength workouts (and nights of sleep tracked in Apple Health), patterns show up here.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(findings) { finding in
                        VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                            Text(finding.title).font(.headline)
                            Text(finding.detail)
                            Text("Based on \(Plural.count(finding.sampleSize, "workout"))").font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                } footer: {
                    Text("Performance compares each workout's lifts with your usual for the same exercises. Patterns are associations, not proof, and get more reliable with more workouts.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Patterns")
        .task { await insights.load() }
    }
}

/// Last week's summary, plus earlier weeks.
struct WeeklyReportView: View {
    let report: WeeklyReport
    var showsSampleData = false
    let units: UnitSystem

    var body: some View {
        List {
            if showsSampleData {
                Section { Label("Sample data preview", systemImage: "eye").foregroundStyle(.secondary) }
            }
            Section {
                LabeledContent("Workouts", value: "\(report.workouts)")
                LabeledContent("Minutes", value: "\(Int(report.minutes.rounded()))")
                if report.programSessionsCompleted > 0 {
                    LabeledContent("Program sessions completed", value: "\(report.programSessionsCompleted)")
                }
                if report.partialProgramWorkouts > 0 {
                    LabeledContent("Partial program workouts", value: "\(report.partialProgramWorkouts)")
                }
                LabeledContent("Sets", value: "\(report.sets)\(report.setsChange == 0 ? "" : " (\(report.setsChange > 0 ? "+" : "")\(report.setsChange))")")
                if report.volume > 0 {
                    LabeledContent("Volume", value: "\(Int(report.volume)) \(units.weightUnit)\(report.volumeChange.map { " (\(StrengthText.percent($0)))" } ?? "")")
                }
                LabeledContent("Consistency", value: "\(report.workoutDays) of \(report.targetDays) days")
            } header: {
                Text("Week of \(report.weekStart.formatted(date: .abbreviated, time: .omitted))")
            }
            if report.scheduledSessions > 0 || report.pausedDays > 0 {
                Section("Calendar adherence") {
                    LabeledContent("Completed on time",
                                   value: "\(report.scheduledSessionsCompleted) of \(report.scheduledSessions)")
                    if report.scheduledSessionsCompletedLate > 0 {
                        LabeledContent("Completed after the planned day", value: report.scheduledSessionsCompletedLate.formatted())
                    }
                    if report.missedSessions > 0 {
                        LabeledContent("Missed sessions", value: report.missedSessions.formatted())
                    }
                    if report.pausedDays > 0 {
                        LabeledContent("Paused days", value: report.pausedDays.formatted())
                    }
                }
            }
            if !report.records.isEmpty {
                Section("New records") {
                    ForEach(report.records, id: \.self) { Label($0, systemImage: "trophy.fill").foregroundStyle(.primary) }
                }
            }
            if !report.focus.isEmpty {
                Section {
                    ForEach(report.focus, id: \.self) { Label($0.title, systemImage: "scope") }
                } header: {
                    Text("Focus next week")
                } footer: {
                    Text("The muscles that got the fewest sets over the last 4 weeks.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Weekly report")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareCardButton(card: ShareCardView(
                    eyebrow: "My week", headline: "Week of \(report.weekStart.formatted(date: .abbreviated, time: .omitted))",
                    value: "\(Plural.count(report.workouts, "workout"))",
                    lines: ["\(Int(report.minutes.rounded())) minutes · \(Plural.count(report.sets, "set"))"]
                        + report.records.prefix(2).map { "🏆 \($0)" },
                    symbol: "calendar"))
            }
        }
    }
}

/// The last 8 weekly reports.
struct WeeklyReportsList: View {
    private struct Input: Equatable, Sendable {
        let profile: UUID
        let data: TrainingData
        let external: [ExternalWorkout]
        let previewsSampleData: Bool
        let currentWeek: Date
    }

    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @State private var loaded: (input: Input, reports: [WeeklyReport])?

    var body: some View {
        let calendar = Calendar.current
        let now = Date()
        let input = Input(profile: training.generation, data: training.data,
                          external: training.allowsOwnerServices ? health.externalWorkouts : [],
                          previewsSampleData: training.isShowingSampleData,
                          currentWeek: calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now)
        List {
            if input.previewsSampleData {
                Section { Label("Sample data preview", systemImage: "eye").foregroundStyle(.secondary) }
            }
            if let loaded, loaded.input == input {
                if loaded.reports.isEmpty {
                    Text("Your first report appears the Monday after your first week of training.").foregroundStyle(.secondary)
                }
                ForEach(loaded.reports, id: \.weekStart) { report in
                    NavigationLink {
                        WeeklyReportView(report: report, showsSampleData: input.previewsSampleData, units: input.data.profile.units)
                    } label: {
                        LabeledContent("Week of \(report.weekStart.formatted(date: .abbreviated, time: .omitted))",
                                       value: "\(Plural.count(report.workouts, "workout"))")
                    }
                }
            } else {
                ProgressView("Loading weekly reports…")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Weekly reports")
        .task(id: input) {
            let worker = Task.detached(priority: .userInitiated) {
                var data = input.data
                if input.previewsSampleData { data.workouts = SampleData.workouts(now: now, calendar: calendar) }
                return (1...8).compactMap { offset -> WeeklyReport? in
                    guard !Task.isCancelled,
                          let week = calendar.date(byAdding: .weekOfYear, value: -offset, to: input.currentWeek)
                    else { return nil }
                    return WeeklyReport.make(weekOf: week, data: data, external: input.external, calendar: calendar)
                }
            }
            let reports = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled, input.profile == training.generation else { return }
            loaded = (input, reports)
        }
    }
}

/// Settings: export everything as JSON and CSV.
struct DataExportSection: View {
    @EnvironmentObject private var training: TrainingStore
    @State private var files: [URL] = []
    @State private var error: String?
    @State private var preparing = false

    var body: some View {
        Section {
            if preparing {
                ProgressView("Preparing export…")
            } else if files.isEmpty {
                Button("Prepare export") {
                    error = nil
                    preparing = true
                }
            } else {
                ShareLink(items: files) {
                    Label("Share export (\(files.count) files)", systemImage: "square.and.arrow.up")
                }
            }
            if let error { Text(error).font(.footnote).foregroundStyle(DesignTokens.missed) }
        } header: {
            Text("Your data")
        } footer: {
            Text("All your workouts, sets, benchmarks and settings as JSON, plus CSV files of sets and workouts for a spreadsheet.")
        }
        .task(id: preparing) {
            if preparing { await prepare() }
        }
        .onChange(of: training.generation) { _, _ in
            preparing = false
            files = []
            error = nil
        }
    }

    private func prepare() async {
        let snapshot = training.data
        let generation = training.generation
        let worker = Task.detached(priority: .userInitiated) {
            try Self.makeExport(from: snapshot)
        }
        defer {
            if !Task.isCancelled, training.generation == generation { preparing = false }
        }
        do {
            let output = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled, training.generation == generation else {
                if let folder = output.first?.deletingLastPathComponent() {
                    _ = await Task.detached { try? FileManager.default.removeItem(at: folder) }.value
                }
                return
            }
            files = output
        } catch {
            guard !Task.isCancelled, training.generation == generation else { return }
            self.error = String(localized: "Couldn't prepare the export: \(error.localizedDescription)")
        }
    }

    private nonisolated static func makeExport(from data: TrainingData) throws -> [URL] {
        try Task.checkCancellation()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ArizonaFitExport", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let stamp = Date().formatted(.iso8601.year().month().day())
        let json = folder.appendingPathComponent("arizona-fit-\(stamp).json")
        let sets = folder.appendingPathComponent("arizona-fit-sets-\(stamp).csv")
        let workouts = folder.appendingPathComponent("arizona-fit-workouts-\(stamp).csv")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try DataExport.json(data).write(to: json)
            try Task.checkCancellation()
            try DataExport.setsCSV(data).write(to: sets, atomically: true, encoding: .utf8)
            try Task.checkCancellation()
            try DataExport.workoutsCSV(data).write(to: workouts, atomically: true, encoding: .utf8)
            try Task.checkCancellation()
            return [json, sets, workouts]
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
}
