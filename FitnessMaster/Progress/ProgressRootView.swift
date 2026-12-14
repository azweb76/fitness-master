import SwiftUI
import Charts

struct ProgressRootView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore

    var body: some View {
        NavigationStack {
            List {
                benchmarkSection
                minutesSection
                recordsSection
                historySection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Progress")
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
                Button("Take the benchmark") { app.startBenchmark() }
            }
        }
    }

    // MARK: Minutes

    private var minutesSection: some View {
        let weeks = training.log.weeklyMinutes(weeks: 8, now: Date())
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
            Text("Dashed line: \(Int(goalPerWeek)) min (\(training.profile.daysPerWeek) days × \(app.dailyGoalMinutes) min).")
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

    // MARK: History

    @ViewBuilder
    private var historySection: some View {
        let workouts = training.data.workouts.sorted { $0.date > $1.date }.prefix(20)
        if workouts.isEmpty {
            Section("Workouts") {
                Text("Finished workouts show up here.").foregroundStyle(.secondary)
            }
        } else {
            Section("Recent workouts") {
                ForEach(Array(workouts)) { workout in
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                        Text(workout.title)
                        Text("\(workout.date.formatted(date: .abbreviated, time: .shortened)) · \(Int(workout.minutes.rounded())) min · \(workout.summary.completedSets) sets")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { training.deleteWorkout(id: workout.id) }
                    }
                }
            }
        }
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
        if let reps = record.bestReps { parts.append("\(reps) reps") }
        if let seconds = record.longestSeconds { parts.append(ActiveWorkoutView.clock(TimeInterval(seconds))) }
        return parts.joined(separator: " · ")
    }
}
