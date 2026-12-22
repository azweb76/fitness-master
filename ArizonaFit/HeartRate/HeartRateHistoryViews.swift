import SwiftUI
import Charts

/// Heart rate for a past workout: average / max / min and a chart, read from Apple Health
/// for the workout's time window (watch, strap or other apps). Falls back to what was saved with the workout.
struct WorkoutHeartRateSection: View {
    let start: Date
    let end: Date
    var saved: HeartRateStats?
    @EnvironmentObject private var health: HealthService
    @State private var samples: [HeartRateSample] = []
    @State private var loaded = false

    private var stats: HeartRateStats? { HeartRateStats(samples: samples) ?? saved }

    var body: some View {
        Section {
            if let stats {
                HStack {
                    stat("Average", stats.average)
                    stat("Max", stats.max)
                    stat("Min", stats.min)
                }
                if samples.count > 1 {
                    Chart(samples, id: \.date) { sample in
                        LineMark(x: .value("Time", sample.date), y: .value("BPM", sample.bpm))
                            .foregroundStyle(.red)
                            .interpolationMethod(.monotone)
                    }
                    .chartYScale(domain: max(40, stats.min - 10)...(stats.max + 10))
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                            AxisValueLabel(format: .dateTime.hour().minute(), anchor: .top, orientation: .horizontal)
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing) {
                            AxisGridLine()
                            AxisTick()
                            AxisValueLabel(anchor: .leading, orientation: .horizontal)
                        }
                    }
                    .frame(height: 160)
                    .accessibilityLabel("Heart rate chart, average \(Int(stats.average)) beats per minute")
                }
            } else if loaded {
                Text(health.hasRequestedAccess
                     ? "No heart rate was recorded. Wear your Apple Watch or a heart-rate sensor during workouts."
                     : "Connect Apple Health in Settings to see heart rate for your workouts.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        } header: {
            Label("Heart rate", systemImage: "heart.fill")
        }
        .task {
            samples = await health.heartRateSamples(from: start, to: end)
            loaded = true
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
                                    saved: workout.averageHeartRate.map { HeartRateStats(average: $0, max: $0, min: $0) })
        }
        .listStyle(.insetGrouped)
        .navigationTitle(workout.activityName)
        .navigationBarTitleDisplayMode(.inline)
    }
}
