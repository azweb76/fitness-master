import SwiftUI
import Charts

struct ProgressRootView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService

    var body: some View {
        NavigationStack {
            List {
                weeklySummarySection
                progressToolsSection
                benchmarkSection
                levelSection
                dailyContextSection
                InsightsSection()
                minutesSection
                balanceSection
                paceSection
                zonesSection
                recordsSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Progress")
            .refreshable {
                guard training.allowsOwnerServices else { return }
                await health.refresh()
                if training.allowsOwnerServices { await app.insights.load(force: true) }
            }
        }
    }

    private var weeklySummarySection: some View {
        let now = Date()
        let progress = WeeklyProgress(data: training.data, external: training.allowsOwnerServices ? health.externalWorkouts : [],
                                      dailyGoalMinutes: app.dailyGoalMinutes, now: now)
        return Section {
            if let report = progress.report, report.workoutDays > 0 || report.programSessionsCompleted > 0 {
                LabeledContent("Training days", value: "\(report.workoutDays) of \(progress.targetDays)")
                LabeledContent("Weekly activity minutes", value: "\(Int(report.minutes.rounded())) of \(progress.targetMinutes)")
                LabeledContent("Daily goals met", value: progress.goalDays.formatted())
                if report.scheduledSessions > 0 || report.programSessionsCompleted > 0 {
                    LabeledContent("Program sessions completed", value: report.programSessionsCompleted.formatted())
                }
            } else {
                Text("Workouts you log this week will appear here.").foregroundStyle(.secondary)
            }
            NavigationLink {
                TrainingHistoryView()
            } label: {
                Label("Training history", systemImage: "clock")
            }
            .accessibilityIdentifier("progress.history")
            NavigationLink {
                WeeklyReportsList()
            } label: {
                Label("Weekly reports", systemImage: "calendar")
            }
            .accessibilityIdentifier("progress.weeklyReports")
            if let records = progress.report?.records, !records.isEmpty {
                ForEach(records, id: \.self) { Label($0, systemImage: "trophy") }
            }
            if let trend = progress.strength, let change = trend.change,
               let exercise = ExerciseLibrary.bundled.exercise(id: trend.exerciseID) {
                NavigationLink {
                    ExerciseTrendView(trend: trend)
                } label: {
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                        LabeledContent(exercise.name, value: StrengthText.percent(change))
                        Text(trend.isWeighted ? "Estimated 1RM change · 4 weeks" : "Best set reps change · 4 weeks")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let focus = progress.balanceFocus {
                NavigationLink {
                    MuscleMapView()
                } label: {
                    LabeledContent("Muscle balance focus", value: focus.title)
                }
            }
        } header: {
            Text("This week")
        }
    }

    private var dailyContextSection: some View {
        let log = training.log(including: health.externalWorkouts)
        let now = Date()
        let streak = log.streakStatus(now: now)
        return Section {
            LabeledContent("Goal days this month", value: log.goalDaysThisMonth(goalMinutes: app.dailyGoalMinutes, now: now).formatted())
            if let saved = streak.shieldDays.last, streak.days > 0,
               let daysAgo = log.calendar.dateComponents([.day], from: saved, to: log.calendar.startOfDay(for: now)).day,
               daysAgo <= 2 {
                Label(daysAgo <= 1 ? "A shield saved your streak yesterday." : "A shield saved your streak.",
                      systemImage: "shield.lefthalf.filled")
            }
            if training.allowsOwnerServices {
                if let steps = health.stepsToday { LabeledContent("Steps today", value: steps.formatted()) }
                if let bpm = health.restingHeartRate { LabeledContent("Resting heart rate", value: "\(bpm) bpm") }
            }
        } header: {
            Text("Daily activity")
        } footer: {
            Text("Any workout counts, including the Workout app. One rest day between keeps it going, and shields cover extra missed days.")
        }
    }

    // MARK: Benchmark

    @ViewBuilder
    private var benchmarkSection: some View {
        let data = training.data
        if let latest = data.latestBenchmark {
            Section {
                ForEach(BenchmarkTest.allCases, id: \.self) { test in
                    LevelRow(title: test.area.title,
                             detail: BenchmarkText.value(test, in: latest, units: data.profile.units),
                             level: latest.level(for: test))
                }
                if let baseline = data.baselineBenchmark, baseline.id != latest.id {
                    let comparison = BenchmarkComparison(baseline: baseline, retest: latest)
                    Label("Better than your first benchmark on \(comparison.improved) of \(comparison.compared)",
                          systemImage: comparison.meetsSuccessMetric ? "checkmark.seal.fill" : "chart.line.uptrend.xyaxis")
                        .foregroundStyle(comparison.meetsSuccessMetric ? DesignTokens.complete : .primary)
                }
                if data.benchmarks.count > 1 {
                    NavigationLink("Benchmark history") { BenchmarkHistoryView() }
                }
            } header: {
                Text("Benchmark · \(latest.date.formatted(date: .abbreviated, time: .omitted))")
            }
        } else {
            Section("Benchmark") {
                if data.benchmarkEstimate != nil {
                    Text("Your plan is based on your starting estimates.").foregroundStyle(.secondary)
                    Button("Take your first measured benchmark") { app.startBenchmark() }
                } else {
                    Button("Take the benchmark") { app.startBenchmark() }
                }
            }
        }
    }

    // MARK: Level, badges and trek

    private var levelSection: some View {
        let status = app.motivation()
        return Section {
            NavigationLink {
                MotivationView()
            } label: {
                HStack(spacing: DesignTokens.spaceSM) {
                    LevelBadge(number: status.level.number, size: 36)
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                        Text(LocalizedStringKey(status.level.title)).font(.headline)
                        XPBar(progress: status.level.progress)
                        Text("\(status.badges.count) of \(Badge.allCases.count) badges · \(status.streak.shields) streak shields")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            NavigationLink {
                TrekView(position: status.trek)
            } label: {
                TrekSummaryRow(position: status.trek)
            }
        } header: {
            Text("Level & badges")
        }
    }

    // MARK: Minutes

    private var minutesSection: some View {
        let weeks = training.log(including: health.externalWorkouts).weeklyMinutes(weeks: 8, now: Date())
        let goalPerWeek = Double(app.dailyGoalMinutes * training.profile.daysPerWeek)
        return Section {
            Chart {
                ForEach(weeks) { week in
                    BarMark(x: .value("Week", week.weekStart, unit: .weekOfYear),
                            y: .value("Minutes", week.minutes))
                        .foregroundStyle(week.minutes >= goalPerWeek ? DesignTokens.complete : DesignTokens.accent)
                        .cornerRadius(4)
                }
                RuleMark(y: .value("Weekly goal", goalPerWeek))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
            .frame(height: 180)
            .padding(.vertical, DesignTokens.spaceXS)
            .accessibilityLabel("Training minutes per week, last 8 weeks")
        } header: {
            Text("Minutes per week")
        } footer: {
            Text("Dashed line: \(Int(goalPerWeek)) min (\(Plural.count(training.profile.daysPerWeek, "day")) × \(app.dailyGoalMinutes) min).")
        }
    }

    // MARK: Balance, pace, effort

    private var stats: ProgressStats {
        ProgressStats(log: training.log(including: health.externalWorkouts))
    }

    @ViewBuilder
    private var balanceSection: some View {
        let patterns = stats.setsByPattern(days: 28, now: Date())
        if !patterns.isEmpty {
            Section {
                Chart {
                    ForEach(patterns) { item in
                        BarMark(x: .value("Sets", item.sets), y: .value("Movement", item.pattern.title))
                            .foregroundStyle(DesignTokens.accent)
                            .cornerRadius(4)
                    }
                }
                .frame(height: CGFloat(patterns.count) * 32 + 24)
                .accessibilityLabel("Sets per movement, last 4 weeks")
            } header: {
                Text("Balance · last 4 weeks")
            } footer: {
                Text("Completed sets per movement pattern in Arizona Fit workouts.")
            }
        }
    }

    @ViewBuilder
    private var paceSection: some View {
        let paces = stats.runPaces(days: 90, now: Date())
        let units = training.profile.units
        if paces.count >= 2 {
            Section {
                Chart {
                    ForEach(paces) { point in
                        LineMark(x: .value("Date", point.date), y: .value("Pace", point.secondsPerKm / 60))
                        PointMark(x: .value("Date", point.date), y: .value("Pace", point.secondsPerKm / 60))
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                .frame(height: 160)
                .accessibilityLabel("Run pace over the last 90 days")
                if let latest = paces.last {
                    LabeledContent("Latest", value: ProgressStats.pace(latest.secondsPerKm, units: units))
                }
                if let best = paces.min(by: { $0.secondsPerKm < $1.secondsPerKm }) {
                    LabeledContent("Best", value: ProgressStats.pace(best.secondsPerKm, units: units))
                }
            } header: {
                Text("Run pace · 90 days")
            } footer: {
                Text("From runs recorded in the Workout app. Higher on the chart is faster.")
            }
        }
    }

    @ViewBuilder
    private var zonesSection: some View {
        let counts = stats.zoneCounts(days: 28, now: Date(), maxHeartRate: app.workoutMaxHeartRate)
        if !counts.isEmpty {
            Section {
                ForEach(1...5, id: \.self) { zone in
                    LabeledContent("Zone \(zone) · \(HeartRateZones.title(zone))", value: "\(counts[zone] ?? 0)")
                }
            } header: {
                Text("Effort · last 4 weeks")
            } footer: {
                if health.customMaxHeartRate == nil {
                    Text("Workouts by average heart rate, from Apple Health. Zones use 220 minus your age.")
                } else {
                    Text("Workouts by average heart rate, from Apple Health. Zones use your max heart rate from Settings.")
                }
            }
        }
    }

    // MARK: Records

    @ViewBuilder
    private var recordsSection: some View {
        let records = training.log.personalRecords().prefix(8)
        if !records.isEmpty {
            Section("Personal records") {
                ForEach(Array(records), id: \.exerciseID) { record in
                    let exercise = ExerciseLibrary.bundled.exercise(id: record.exerciseID)
                    ExerciseLink(exerciseID: record.exerciseID) {
                        LabeledContent {
                            Text(RecordText.describe(record, units: training.profile.units))
                                .monospacedDigit()
                        } label: {
                            Label(exercise?.name ?? record.exerciseID, systemImage: exercise?.symbol ?? "trophy")
                                .symbolRenderingMode(.hierarchical)
                        }
                    }
                }
            }
        }
    }

    private var progressToolsSection: some View {
        Section {
            NavigationLink {
                MilestonesView()
            } label: {
                Label("Milestones", systemImage: "flag")
            }
            .accessibilityIdentifier("progress.milestones")
            NavigationLink {
                LongTermAnalyticsView()
            } label: {
                Label("Long-term analytics", systemImage: "chart.xyaxis.line")
            }
            .accessibilityIdentifier("progress.longTermAnalytics")
            if training.allowsOwnerServices {
                NavigationLink {
                    NutritionProgressView()
                } label: {
                    Label("Hydration & fueling", systemImage: "drop")
                }
            }
        }
    }
}

/// One workout from Arizona Fit or another app.
struct HistoryRow: View {
    let entry: HistoryEntry
    let units: UnitSystem

    var body: some View {
        HStack(spacing: DesignTokens.spaceSM) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(DesignTokens.accent)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch entry {
        case .app(let workout): return workout.kind?.symbol ?? "figure.mixed.cardio"
        case .health(let workout): return workout.symbol
        }
    }

    private var title: String {
        switch entry {
        case .app(let workout): return workout.title
        case .health(let workout): return workout.activityName
        }
    }

    private var detail: String {
        var parts = [entry.date.formatted(date: .abbreviated, time: .shortened), "\(Int(entry.minutes.rounded())) min"]
        switch entry {
        case .app(let workout):
            parts.append(Plural.count(workout.summary.completedSets, "set"))
        case .health(let workout):
            if let meters = workout.distanceMeters, meters > 0 {
                parts.append(String(format: "%.2f %@", units.displayDistance(meters: meters), units.distanceUnit))
            }
            parts.append(workout.sourceName)
        }
        return parts.joined(separator: " · ")
    }
}

struct BenchmarkHistoryView: View {
    @EnvironmentObject private var training: TrainingStore

    var body: some View {
        let results = training.data.benchmarks.sorted { $0.date < $1.date }
        List {
            ForEach(BenchmarkTest.allCases, id: \.self) { test in
                Section(test.area.title) {
                    Chart {
                        ForEach(results.filter { $0.level(for: test) != nil }) { result in
                            LineMark(x: .value("Date", result.date), y: .value("Level", result.level(for: test) ?? 0))
                            PointMark(x: .value("Date", result.date), y: .value("Level", result.level(for: test) ?? 0))
                        }
                    }
                    .chartYScale(domain: 1...5)
                    .frame(height: 120)
                    ForEach(results.reversed()) { result in
                        LabeledContent(result.date.formatted(date: .abbreviated, time: .omitted),
                                       value: BenchmarkText.value(test, in: result, units: training.profile.units))
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Benchmark history")
    }
}

enum RecordText {
    static func describe(_ record: TrainingLog.PersonalRecord, units: UnitSystem) -> String {
        var parts: [String] = []
        if let weight = record.bestWeight { parts.append("\(ActiveWorkoutView.number(weight)) \(units.weightUnit)") }
        if let reps = record.bestReps { parts.append(Plural.count(reps, "rep")) }
        if let seconds = record.longestSeconds { parts.append(ActiveWorkoutView.clock(TimeInterval(seconds))) }
        return parts.joined(separator: " · ")
    }
}
