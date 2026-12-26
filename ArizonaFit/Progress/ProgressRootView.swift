import SwiftUI
import Charts

struct ProgressRootView: View {
    private struct WeeklyInput: Equatable, Sendable {
        let profile: UUID
        let data: TrainingData
        let external: [ExternalWorkout]
        let goal: Int
        let day: Date
    }

    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @ScaledMetric(relativeTo: .body) private var chartHeight = 180.0
    @State private var weekly: (input: WeeklyInput, progress: WeeklyProgress)?

    var body: some View {
        let now = Date()
        let input = WeeklyInput(profile: training.generation, data: training.data,
                                external: training.allowsOwnerServices ? health.externalWorkouts : [],
                                goal: app.dailyGoalMinutes, day: Calendar.current.startOfDay(for: now))
        NavigationStack {
            List {
                weeklySummarySection(weekly?.input == input ? weekly?.progress : nil)
                MuscleHeatMapSection()
                progressToolsSection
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
        .task(id: input) {
            let progress = await Task.detached(priority: .userInitiated) {
                WeeklyProgress(data: input.data, external: input.external, dailyGoalMinutes: input.goal, now: now)
            }.value
            guard !Task.isCancelled, input.profile == training.generation else { return }
            weekly = (input, progress)
        }
    }

    private func weeklySummarySection(_ progress: WeeklyProgress?) -> some View {
        Section {
            if let progress, let report = progress.report, report.workoutDays > 0 || report.programSessionsCompleted > 0 {
                LabeledContent("Training days", value: "\(report.workoutDays) of \(progress.targetDays)")
                LabeledContent("Weekly activity minutes", value: "\(Int(report.minutes.rounded())) of \(progress.targetMinutes)")
                LabeledContent("Daily goals met", value: progress.goalDays.formatted())
                if report.scheduledSessions > 0 || report.programSessionsCompleted > 0 {
                    LabeledContent("Program sessions completed", value: report.programSessionsCompleted.formatted())
                }
            } else if progress != nil {
                Text("Workouts you log this week will appear here.").foregroundStyle(.secondary)
            } else {
                ProgressView("Loading weekly progress…")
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
            if let records = progress?.report?.records, !records.isEmpty {
                ForEach(records, id: \.self) { Label($0, systemImage: "trophy") }
            }
            if let trend = progress?.strength, let change = trend.change,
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
            if let focus = progress?.balanceFocus {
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
                AxisMarks(values: .stride(by: .weekOfYear, count: 2)) {
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day(),
                                   collisionResolution: .greedy(minimumSpacing: 8), orientation: .horizontal)
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) {
                    AxisGridLine()
                    AxisValueLabel(collisionResolution: .greedy(minimumSpacing: 4))
                }
            }
            .frame(height: chartHeight)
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
                let maximum = patterns.map(\.sets).max() ?? 1
                VStack(spacing: DesignTokens.spaceMD) {
                    ForEach(patterns) { item in
                        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                            LabeledContent {
                                Text(item.sets, format: .number)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            } label: {
                                Text(LocalizedStringKey(item.pattern.title))
                            }
                            .font(.subheadline)
                            .accessibilityElement(children: .combine)

                            GeometryReader { geometry in
                                Capsule()
                                    .fill(DesignTokens.accent)
                                    .frame(width: geometry.size.width * CGFloat(item.sets) / CGFloat(maximum))
                            }
                            .frame(height: 8)
                            .background(.secondary.opacity(0.15), in: Capsule())
                            .accessibilityHidden(true)
                        }
                    }
                }
                .padding(.vertical, DesignTokens.spaceXS)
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
                        LineMark(x: .value("Date", point.date), y: .value("Pace", point.secondsPerKm))
                        PointMark(x: .value("Date", point.date), y: .value("Pace", point.secondsPerKm))
                            .accessibilityValue(Text(ProgressStats.pace(point.secondsPerKm, units: units)))
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) {
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day(),
                                       collisionResolution: .greedy(minimumSpacing: 8), orientation: .horizontal)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine()
                        AxisValueLabel(collisionResolution: .greedy(minimumSpacing: 4)) {
                            if let seconds = value.as(Double.self) {
                                Text(ProgressStats.pace(seconds, units: units))
                            }
                        }
                    }
                }
                .frame(height: chartHeight)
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
