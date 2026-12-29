import SwiftUI

/// A workout recorded by another app, with the metrics Apple Health has for that workout.
struct HealthWorkoutDetailView: View {
    @EnvironmentObject private var health: HealthService
    @State private var healthSamples: [HeartRateSample]?
    @State private var metrics: HealthWorkoutMetrics?
    let workout: ExternalWorkout
    let units: UnitSystem

    var body: some View {
        List {
            Section {
                LabeledContent("Date", value: workout.startDate.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Recorded by", value: workout.sourceName)
            }
            Section {
                CardioHistoryRows(data: CardioHistoryData(workout: workout, metrics: metrics, heartRates: healthSamples ?? [],
                                                          maxHeartRate: health.maxHeartRate),
                                  start: workout.startDate, end: workout.endDate, units: units)
                if healthSamples == nil { ProgressView("Loading workout metrics…") }
            }
        }
        .task(id: workout.id) {
            let metrics = await health.workoutMetrics(id: workout.id)
            guard !Task.isCancelled else { return }
            self.metrics = metrics
            let associated = metrics?.heartRate ?? []
            let samples = associated.isEmpty ? await health.heartRateSamples(from: workout.startDate, to: workout.endDate) : associated
            guard !Task.isCancelled else { return }
            healthSamples = samples
        }
        .listStyle(.insetGrouped)
        .navigationTitle(workout.activityName)
        .navigationBarTitleDisplayMode(.inline)
    }
}
