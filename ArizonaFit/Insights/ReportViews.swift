import SwiftUI
import UniformTypeIdentifiers

/// Patterns between performance and sleep, HRV, time of day and rest days.
struct CorrelationsView: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var insights: InsightsLoader

    var body: some View {
        let findings = Correlations(workouts: training.insightWorkouts, recovery: insights.recoveryByDay).findings()
        List {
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
    let units: UnitSystem

    var body: some View {
        List {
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

/// Today card on Monday to Wednesday: last week at a glance.
struct WeeklyReportCard: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService

    var body: some View {
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: Date())   // 2 = Monday
        if (2...4).contains(weekday), let lastWeek = calendar.date(byAdding: .weekOfYear, value: -1, to: Date()),
           let report = WeeklyReport.make(weekOf: lastWeek, data: training.data, external: training.allowsOwnerServices ? health.externalWorkouts : []) {
            NavigationLink {
                WeeklyReportView(report: report, units: training.profile.units)
            } label: {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                    HStack {
                        Text("LAST WEEK").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    Text("\(Plural.count(report.workouts, "workout")) · \(Int(report.minutes.rounded())) min · \(report.workoutDays) of \(report.targetDays) days")
                        .font(.headline)
                    if let record = report.records.first {
                        Label(record, systemImage: "trophy.fill").font(.subheadline)
                    }
                    if let focus = report.focus.first {
                        Text("Focus this week: \(focus.title.lowercased())").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fmCard()
        }
    }
}

/// The last 8 weekly reports.
struct WeeklyReportsList: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService

    var body: some View {
        let calendar = Calendar.current
        let reports = (1...8).compactMap { offset in
            calendar.date(byAdding: .weekOfYear, value: -offset, to: Date()).flatMap {
                WeeklyReport.make(weekOf: $0, data: training.insightData, external: training.allowsOwnerServices ? health.externalWorkouts : [])
            }
        }
        List {
            if reports.isEmpty {
                Text("Your first report appears the Monday after your first week of training.").foregroundStyle(.secondary)
            }
            ForEach(reports, id: \.weekStart) { report in
                NavigationLink {
                    WeeklyReportView(report: report, units: training.profile.units)
                } label: {
                    LabeledContent("Week of \(report.weekStart.formatted(date: .abbreviated, time: .omitted))",
                                   value: "\(Plural.count(report.workouts, "workout"))")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Weekly reports")
    }
}

/// Settings: export everything as JSON and CSV.
struct DataExportSection: View {
    @EnvironmentObject private var training: TrainingStore
    @State private var files: [URL] = []
    @State private var error: String?

    var body: some View {
        Section {
            if files.isEmpty {
                Button("Prepare export") { prepare() }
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
    }

    private func prepare() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ArizonaFitExport", isDirectory: true)
        let stamp = Date().formatted(.iso8601.year().month().day())
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let json = folder.appendingPathComponent("arizona-fit-\(stamp).json")
            let sets = folder.appendingPathComponent("arizona-fit-sets-\(stamp).csv")
            let workouts = folder.appendingPathComponent("arizona-fit-workouts-\(stamp).csv")
            try DataExport.json(training.data).write(to: json)
            try DataExport.setsCSV(training.data).write(to: sets, atomically: true, encoding: .utf8)
            try DataExport.workoutsCSV(training.data).write(to: workouts, atomically: true, encoding: .utf8)
            files = [json, sets, workouts]
            error = nil
        } catch {
            self.error = "Couldn't prepare the export: \(error.localizedDescription)"
        }
    }
}
