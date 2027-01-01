import Charts
import SwiftUI

struct LongTermAnalyticsView: View {
    @EnvironmentObject private var training: TrainingStore

    var body: some View {
        AnalyticsList()
            .id(training.generation)
    }
}

private struct AnalyticsList: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @State private var period: AnalyticsPeriod = .fourWeeks
    @State private var metric: Metric = .trainingTime
    @State private var exerciseID: String?
    @State private var weightedVolume = false
    @State private var test: BenchmarkTest = .pushUps
    @State private var external: [ExternalWorkout]?
    @State private var healthError = false

    private enum Metric: String, CaseIterable, Identifiable {
        case strength, pace, trainingTime, volume, benchmarks, consistency, recovery
        var id: Self { self }

        var title: String {
            switch self {
            case .strength: String(localized: "Strength")
            case .pace: String(localized: "Run pace")
            case .trainingTime: String(localized: "Training time")
            case .volume: String(localized: "Volume")
            case .benchmarks: String(localized: "Benchmarks")
            case .consistency: String(localized: "Consistency")
            case .recovery: String(localized: "Recovery")
            }
        }
    }

    private struct Point: Identifiable {
        let date: Date
        let value: Double
        var id: Date { date }
    }

    var body: some View {
        let units = training.profile.units
        let workouts = training.allowsOwnerServices ? (external ?? health.externalWorkouts) : []
        let analytics = LongTermAnalytics(period: period, log: training.log(including: workouts),
                                          benchmarks: training.data.benchmarks, units: units, now: Date(),
                                          includeStrength: metric == .strength)
        List {
            Section {
                Picker("Period", selection: $period) {
                    ForEach(AnalyticsPeriod.allCases) { Text($0.title).tag($0) }
                }
                Picker("Metric", selection: $metric) {
                    ForEach(Metric.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("\(analytics.range.lowerBound.formatted(date: .abbreviated, time: .omitted)) – \(analytics.range.upperBound.formatted(date: .abbreviated, time: .omitted)) · Current period in progress")
            }
            if training.allowsOwnerServices && health.hasRequestedAccess {
                if healthError {
                    Text("Older Apple Health workouts couldn’t be loaded. Pull to refresh to try again.")
                        .font(.footnote)
                } else if external == nil {
                    ProgressView("Loading Apple Health workouts")
                }
            }
            switch metric {
            case .strength:
                strengthSection(analytics, units: units)
            case .benchmarks:
                benchmarkSection(analytics, units: units)
            case .trainingTime:
                totalsSection(analytics, label: String(localized: "Minutes"), value: \.minutes,
                              explanation: String(localized: "Active workout minutes from Arizona Fit and available Apple Health workouts."))
            case .volume:
                Section {
                    Toggle("Show load × reps", isOn: $weightedVolume)
                }
                if weightedVolume {
                    totalsSection(analytics, label: String(localized: "Volume (\(units.weightUnit) × reps)"), value: \.loadVolume,
                                  explanation: analytics.assumesLegacyWeightUnits
                                  ? String(localized: "Logged weight multiplied by reps. Older sets without saved units use your current weight unit.")
                                  : String(localized: "Logged weight multiplied by reps in Arizona Fit workouts."))
                } else {
                    totalsSection(analytics, label: String(localized: "Completed sets"), value: { Double($0.completedSets) },
                                  explanation: String(localized: "Completed sets in Arizona Fit workouts."))
                }
            case .consistency:
                totalsSection(analytics, label: String(localized: "Training days"), value: { Double($0.workoutDays) },
                              explanation: String(localized: "Distinct days with an Arizona Fit or available Apple Health workout."))
            case .pace:
                paceSection(analytics, units: units)
            case .recovery:
                recoverySection(analytics)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Long-term analytics")
        .task(id: health.hasRequestedAccess) { await loadHealthWorkouts() }
        .refreshable { await loadHealthWorkouts() }
    }

    private func loadHealthWorkouts() async {
        let generation = training.generation
        guard training.allowsOwnerServices, health.hasRequestedAccess else { return }
        do {
            let workouts = try await health.allExternalWorkouts()
            guard !Task.isCancelled, training.generation == generation, training.allowsOwnerServices else { return }
            external = workouts
            healthError = false
        } catch {
            guard !Task.isCancelled, training.generation == generation, training.allowsOwnerServices else { return }
            healthError = true
        }
    }

    private func totalsSection(_ analytics: LongTermAnalytics, label: String, value: (LongTermAnalytics.Bucket) -> Double,
                               explanation: String) -> some View {
        let points = analytics.buckets.map { Point(date: $0.start, value: value($0)) }
        let total = points.reduce(0) { $0 + $1.value }
        return Section {
            if total > 0 {
                Chart(points) { point in
                    BarMark(x: .value("Period", point.date, unit: analytics.bucketComponent),
                            y: .value(label, point.value))
                        .foregroundStyle(DesignTokens.accent)
                }
                .chartXScale(domain: analytics.range.lowerBound...analytics.range.upperBound)
                .frame(height: 190)
                .accessibilityLabel(label)
                LabeledContent(label, value: total.formatted(.number.precision(.fractionLength(0...1))))
            } else {
                empty
            }
        } header: {
            Text(metric.title)
        } footer: {
            Text(explanation)
        }
    }

    private func strengthSection(_ analytics: LongTermAnalytics, units: UnitSystem) -> some View {
        let trend = analytics.strength.first { $0.exerciseID == exerciseID } ?? analytics.strength.first
        let label = trend?.isWeighted == true
            ? String(localized: "Estimated 1RM (\(units.weightUnit))") : String(localized: "Best set reps")
        return Section {
            if let trend {
                Picker("Exercise", selection: Binding(get: { trend.exerciseID }, set: { exerciseID = $0 })) {
                    ForEach(analytics.strength) { option in
                        Text(ExerciseLibrary.bundled.exercise(id: option.exerciseID)?.name ?? option.exerciseID)
                            .tag(option.exerciseID)
                    }
                }
                let points = trend.points.map { Point(date: $0.date, value: $0.best) }
                pointChart(points, analytics: analytics, label: label)
                LabeledContent(label, value: trend.allTimeBest.formatted(.number.precision(.fractionLength(0...1))))
                ExerciseLink(exerciseID: trend.exerciseID) { Label("Edit exercise", systemImage: "slider.horizontal.3") }
            } else {
                empty
            }
        } header: {
            Text("Strength")
        } footer: {
            if trend?.isWeighted == true {
                Text("Daily best estimated one-rep max from sets of up to 12 reps. The summary shows the best in the selected period.")
                if analytics.assumesLegacyWeightUnits {
                    Text("Older sets without saved units use your current weight unit.")
                }
            } else {
                Text("Daily best set for the selected exercise. The summary shows the best in the selected period.")
            }
        }
    }

    private func benchmarkSection(_ analytics: LongTermAnalytics, units: UnitSystem) -> some View {
        let points = analytics.benchmarks.compactMap { result -> Point? in
            guard let value = result.value(for: test) else { return nil }
            let displayed = test == .runWalk12 ? units.displayDistance(meters: value) : value
            return Point(date: result.date, value: displayed)
        }
        let label = switch test {
        case .pushUps, .squats60: String(localized: "Reps")
        case .plank: String(localized: "Seconds")
        case .runWalk12: units.distanceUnit
        }
        return Section {
            Picker("Test", selection: $test) {
                ForEach(BenchmarkTest.allCases, id: \.self) { Text($0.area.title).tag($0) }
            }
            if points.isEmpty {
                empty
            } else {
                pointChart(points, analytics: analytics, label: label)
                if let latest = analytics.benchmarks.last(where: { $0.value(for: test) != nil }) {
                    LabeledContent("Latest measured", value: BenchmarkText.value(test, in: latest, units: units))
                }
            }
        } header: {
            Text("Benchmarks")
        } footer: {
            Text("Measured benchmark results.")
        }
    }

    private func paceSection(_ analytics: LongTermAnalytics, units: UnitSystem) -> some View {
        let points = analytics.buckets.compactMap { bucket in
            bucket.pace.map { Point(date: bucket.start, value: $0 * units.meters(fromDisplay: 1) / 60_000) }
        }
        let label = String(localized: "Minutes per \(units.distanceUnit)")
        return Section {
            if points.isEmpty {
                empty
            } else {
                pointChart(points, analytics: analytics, label: label, reversed: true)
                if let latest = analytics.buckets.last(where: { $0.pace != nil }), let pace = latest.pace {
                    LabeledContent("Latest period", value: ProgressStats.pace(pace, units: units))
                }
            }
        } header: {
            Text("Run pace")
        } footer: {
            Text("Run time divided by distance for runs of at least 500 m from Apple Health and recorded Arizona Fit run routes. Arizona Fit routes use moving time. Faster pace appears higher.")
        }
    }

    private func recoverySection(_ analytics: LongTermAnalytics) -> some View {
        let points = analytics.buckets.compactMap { bucket in
            bucket.recovery.map { Point(date: bucket.start, value: $0) }
        }
        return Section {
            if points.isEmpty {
                empty
            } else {
                pointChart(points, analytics: analytics, label: String(localized: "Heart-rate drop (bpm)"))
                LabeledContent("Workouts with readings", value: analytics.buckets.reduce(0) { $0 + $1.recoveryCount }.formatted())
            }
        } header: {
            Text("Heart-rate recovery")
        } footer: {
            Text("Average recorded drop in beats per minute around one minute after a set, from Arizona Fit workouts with recovery readings.")
        }
    }

    private func pointChart(_ points: [Point], analytics: LongTermAnalytics, label: String,
                            reversed: Bool = false) -> some View {
        // Enumerated identity preserves separate benchmark samples with the same timestamp.
        Chart(Array(points.enumerated()), id: \.offset) { pair in
            PointMark(x: .value("Date", pair.element.date), y: .value(label, pair.element.value))
                .foregroundStyle(DesignTokens.accent)
        }
        .chartXScale(domain: analytics.range.lowerBound...analytics.range.upperBound)
        .chartYScale(domain: .automatic(includesZero: false, reversed: reversed))
        .frame(height: 190)
        .accessibilityLabel(label)
    }

    private var empty: some View {
        Text("No data for this period")
            .foregroundStyle(.secondary)
    }
}
