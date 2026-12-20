import SwiftUI

/// Progress tab: links to every insight, with a one-line teaser each.
struct InsightsSection: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var insights: InsightsLoader
    @EnvironmentObject private var health: HealthService

    var body: some View {
        let workouts = training.insightWorkouts
        let plateaus = StrengthTrends(workouts: workouts).plateaus(now: Date()).count
        let under = MuscleBalance(workouts: workouts).underTrained(now: Date()).first
        Section {
            link("Strength trends", "chart.line.uptrend.xyaxis",
                 plateaus > 0 ? "\(Plural.count(plateaus, "lift")) on a plateau" : "1-rep max and volume per lift") { StrengthTrendsView() }
            link("Muscle balance", "figure.arms.open",
                 under.map { "\($0.title) needs more work" } ?? "Weekly sets on a body map") { MuscleMapView() }
            if training.allowsOwnerServices {
                link("Health age", "heart.text.clipboard",
                     healthAgeTeaser ?? "How old your body acts, from Apple Health") { HealthAgeView() }
                link("Body battery", "bolt.heart",
                     bodyBatteryTeaser ?? "Charged by sleep, used by workouts") { BodyBatteryView() }
                link("Readiness", "gauge.with.needle",
                     insights.readinessToday.map { "Today \($0.score) · \($0.level.title)" } ?? "HRV, resting heart rate and sleep") { ReadinessView() }
                link("Heart rate zones", "heart.text.square", "Time in zones and recovery after sets") { HeartRateTrendsView() }
                link("Cardio fitness", "figure.run", "Pace vs heart rate, VO2 max") { CardioFitnessView() }
                link("Body composition", "scalemass", "Weight and measurements next to strength") { BodyCompositionView() }
                link("Patterns", "sparkles", "What helps you perform best") { CorrelationsView() }
            }
            link("Weekly reports", "calendar", "Volume, records and next week's focus") { WeeklyReportsList() }
            if training.data.workouts.count < TrainingStore.sampleThreshold {
                Toggle("Preview with sample data", isOn: $training.previewsSampleData)
            }
        } header: {
            Text("Insights")
        } footer: {
            if training.isShowingSampleData {
                Text("Showing eight weeks of sample training so you can explore. It turns off by itself once you've logged \(TrainingStore.sampleThreshold) workouts, and is never saved.")
            }
        }
        .task { if training.allowsOwnerServices { await insights.load() } }
    }

    private var healthAgeTeaser: String? {
        insights.healthAge(weeklyExerciseMinutes: training.weeklyExerciseMinutes(external: health.externalWorkouts),
                           units: training.data.profile.units)
            .map { "\($0.healthAge) · \($0.summary)" }
    }

    private var bodyBatteryTeaser: String? {
        guard training.isPrimaryUser else { return nil }
        return insights.bodyBattery(activities: training.batteryActivities(external: health.externalWorkouts))
            .map { "Now \($0.current) · \($0.level.title)" }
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
            .accessibilityElement(children: .combine)
        }
    }
}

/// Tempo and fatigue for sets the watch counted, in the workout log.
struct RepQualityRow: View {
    let quality: RepQuality
    var speeds: [Double]? = nil

    private var speedText: String? {
        guard let speeds, !speeds.isEmpty else { return nil }
        let mean = speeds.reduce(0, +) / Double(speeds.count)
        var text = String(format: "Rep speed %.2f m/s", mean)
        if let loss = BarSpeed.velocityLoss(speeds) {
            text += String(format: ", %.0f%% slower by the last rep", loss * 100)
            if loss >= 0.3 { text += " (a hard set; 20–30% is a common stopping point)" }
        }
        return text + "."
    }

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(quality.summary)
                if let speedText { Text(speedText) }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        } icon: {
            Image(systemName: "metronome").foregroundStyle(.secondary)
        }
    }
}
