import SwiftUI
import Charts

/// Heart rate for a past workout: average / max / min and a chart, read from Apple Health
/// for the workout's time window (watch, strap or other apps). Falls back to what was saved with the workout.
struct WorkoutHeartRateSection: View {
    let start: Date
    let end: Date
    var saved: HeartRateStats?
    var echoTrace: EchoWorkoutTrace?
    var healthSamples: [HeartRateSample]?
    @EnvironmentObject private var health: HealthService

    private var samples: [HeartRateSample] {
        if let healthSamples, !healthSamples.isEmpty { return healthSamples }
        return echoTrace?.heartRate ?? []
    }
    private var stats: HeartRateStats? { HeartRateStats(samples: samples) ?? saved }
    private var powerSamples: [EchoPowerSample] { echoTrace?.power ?? [] }
    private var showsPower: Bool { !powerSamples.isEmpty }
    private var timeline: ClosedRange<Date> { start...max(end, start.addingTimeInterval(1)) }

    var body: some View {
        Section {
            if showsPower, stats != nil { Text("Heart rate (bpm)").font(.subheadline.weight(.semibold)) }
            if let stats {
                HStack {
                    stat("Average", stats.average)
                    stat("Max", stats.max)
                    stat("Min", stats.min)
                }
                if showsPower, !samples.isEmpty {
                    heartRateChart(stats).chartXScale(domain: timeline)
                } else if samples.count > 1 {
                    heartRateChart(stats)
                }
            } else if healthSamples != nil {
                Text(health.hasRequestedAccess
                     ? "No heart rate was recorded. Wear your Apple Watch or a heart-rate sensor during workouts."
                     : "Connect Apple Health in Settings to see heart rate for your workouts.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
            if showsPower {
                VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                    Text("Echo power (watts)").font(.subheadline.weight(.semibold))
                    powerChart
                    if echoTrace?.hasPowerGap == true {
                        Text("Gaps show time without recorded watts.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Label(showsPower ? "Heart rate and power" : "Heart rate", systemImage: "heart.fill")
        }
    }

    private func heartRateChart(_ stats: HeartRateStats) -> some View {
        Chart(samples, id: \.date) { sample in
            if samples.count == 1 {
                PointMark(x: .value("Time", sample.date), y: .value("BPM", sample.bpm))
                    .foregroundStyle(.red)
            } else {
                LineMark(x: .value("Time", sample.date), y: .value("BPM", sample.bpm))
                    .foregroundStyle(.red)
                    .interpolationMethod(.monotone)
            }
        }
        .chartYScale(domain: max(showsPower ? 30 : 40, stats.min - 10)...(stats.max + 10))
        .chartXAxis { timeAxis }
        .chartYAxis {
            AxisMarks(position: .trailing) { mark in
                AxisGridLine()
                AxisTick()
                AxisValueLabel(anchor: .leading, orientation: .horizontal) {
                    if let value = mark.as(Double.self) {
                        Text(value.formatted()).frame(width: showsPower ? 38 : nil, alignment: .leading)
                    }
                }
            }
        }
        .frame(height: 160)
        .accessibilityLabel("Heart rate chart, average \(Int(stats.average)) beats per minute")
    }

    private var powerChart: some View {
        let segmentCounts = Dictionary(grouping: powerSamples, by: \.segment).mapValues(\.count)
        let machines = Set(powerSamples.map(\.machine))
        return Chart(powerSamples, id: \.date) { sample in
            if segmentCounts[sample.segment] == 1 {
                PointMark(x: .value("Time", sample.date), y: .value("Watts", sample.watts))
                    .foregroundStyle(by: .value("Echo machine", sample.machine.equipment.displayName))
            } else {
                LineMark(x: .value("Time", sample.date), y: .value("Watts", sample.watts),
                         series: .value("Interval", sample.segment))
                    .foregroundStyle(by: .value("Echo machine", sample.machine.equipment.displayName))
            }
        }
        .chartXScale(domain: timeline)
        .chartYScale(domain: 0...max(10, powerSamples.map(\.watts).max() ?? 0))
        .chartLegend(machines.count > 1 ? .visible : .hidden)
        .chartXAxis { timeAxis }
        .chartYAxis {
            AxisMarks(position: .trailing) { mark in
                AxisGridLine()
                AxisTick()
                AxisValueLabel(anchor: .leading, orientation: .horizontal) {
                    if let value = mark.as(Int.self) { Text(value.formatted()).frame(width: 38, alignment: .leading) }
                }
            }
        }
        .frame(height: 160)
        .accessibilityLabel("Echo power chart in watts")
    }

    @AxisContentBuilder
    private var timeAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { mark in
            if showsPower, let date = mark.as(Date.self) {
                AxisValueLabel(anchor: .top, orientation: .horizontal) {
                    Text(ActiveWorkoutView.clock(date.timeIntervalSince(start)))
                }
            } else {
                AxisValueLabel(format: .dateTime.hour().minute(), anchor: .top, orientation: .horizontal)
            }
        }
    }

    private func stat(_ title: String, _ value: Double) -> some View {
        VStack(spacing: 2) {
            Text("\(Int(value.rounded()))").font(.title3.weight(.semibold)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// A workout recorded by another app (Workout app, Apple Watch, …), with its heart rate.
struct HealthWorkoutDetailView: View {
    @EnvironmentObject private var health: HealthService
    @State private var healthSamples: [HeartRateSample]?
    let workout: ExternalWorkout
    let units: UnitSystem

    var body: some View {
        List {
            Section {
                LabeledContent("Date", value: workout.startDate.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Time", value: "\(Int(workout.minutes.rounded())) min")
                if let meters = workout.distanceMeters, meters > 0 {
                    LabeledContent("Distance", value: String(format: "%.2f %@", units.displayDistance(meters: meters), units.distanceUnit))
                }
                if let calories = workout.activeCalories {
                    LabeledContent("Active calories", value: "\(Int(calories.rounded()))")
                }
                LabeledContent("Recorded by", value: workout.sourceName)
            }
            WorkoutHeartRateSection(start: workout.startDate, end: workout.endDate,
                                    saved: workout.averageHeartRate.map { HeartRateStats(average: $0, max: $0, min: $0) },
                                    healthSamples: healthSamples)
        }
        .task(id: workout.startDate) {
            let samples = await health.heartRateSamples(from: workout.startDate, to: workout.endDate)
            guard !Task.isCancelled else { return }
            healthSamples = samples
        }
        .listStyle(.insetGrouped)
        .navigationTitle(workout.activityName)
        .navigationBarTitleDisplayMode(.inline)
    }
}
