import SwiftUI

/// Progress tab: links to every insight, with a one-line teaser each.
struct InsightsSection: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var insights: InsightsLoader

    var body: some View {
        let workouts = training.data.workouts
        let plateaus = StrengthTrends(workouts: workouts).plateaus(now: Date()).count
        let under = MuscleBalance(workouts: workouts).underTrained(now: Date()).first
        Section {
            link("Strength trends", "chart.line.uptrend.xyaxis",
                 plateaus > 0 ? "\(Plural.count(plateaus, "lift")) on a plateau" : "1-rep max and volume per lift") { StrengthTrendsView() }
            link("Muscle balance", "figure.arms.open",
                 under.map { "\($0.title) needs more work" } ?? "Weekly sets on a body map") { MuscleMapView() }
            link("Readiness", "gauge.with.needle",
                 insights.readinessToday.map { "Today \($0.score) · \($0.level.title)" } ?? "HRV, resting heart rate and sleep") { ReadinessView() }
            link("Heart rate zones", "heart.text.square", "Time in zones and recovery after sets") { HeartRateTrendsView() }
            link("Cardio fitness", "figure.run", "Pace vs heart rate, VO2 max") { CardioFitnessView() }
            link("Body composition", "scalemass", "Weight and measurements next to strength") { BodyCompositionView() }
            link("Patterns", "sparkles", "What helps you perform best") { CorrelationsView() }
            link("Weekly reports", "calendar", "Volume, records and next week's focus") { WeeklyReportsList() }
        } header: {
            Text("Insights")
        }
        .task { await insights.load() }
    }

    private func link<Destination: View>(_ title: String, _ symbol: String, _ detail: String,
                                         @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: symbol)
            }
        }
    }
}

/// Tempo and fatigue for sets the watch counted, in the workout log.
struct RepQualityRow: View {
    let quality: RepQuality

    var body: some View {
        Label {
            Text(quality.summary).font(.footnote).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: "metronome").foregroundStyle(.secondary)
        }
    }
}
