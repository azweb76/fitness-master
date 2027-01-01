import SwiftUI

extension TrainingStore {
    /// Average exercise minutes per week over the last 4 weeks, from the app and Apple Health.
    func weeklyExerciseMinutes(external: [ExternalWorkout], now: Date = Date()) -> Double? {
        let log = log(including: external)
        guard !log.history.isEmpty else { return nil }
        let calendar = Calendar.current
        let total = (0..<28).reduce(0.0) { sum, offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { return sum }
            return sum + log.minutes(on: day)
        }
        return total / 4
    }
}

/// Health age: how old your body acts, and which measures move it.
struct HealthAgeView: View {
    @EnvironmentObject private var insights: InsightsLoader
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService

    var body: some View {
        List {
            if let result = currentHealthAge {
                Section {
                    VStack(spacing: DesignTokens.spaceXS) {
                        Text("\(result.healthAge)")
                            .font(.system(size: 64, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text(result.summary).font(.headline)
                            .foregroundStyle(result.difference <= 0 ? DesignTokens.complete : DesignTokens.partial)
                        Text("Your age: \(result.age)").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DesignTokens.spaceSM)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Health age \(result.healthAge). \(result.summary).")
                }
                if let lever = result.biggestLever {
                    Section("Biggest gain") {
                        Label {
                            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                Text(lever.kind.title).font(.headline)
                                Text(lever.tip).font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: lever.kind.symbol)
                        }
                    }
                }
                Section("What makes it up") {
                    ForEach(result.factors) { factor in
                        LabeledContent {
                            Text(yearsText(factor.years))
                                .monospacedDigit()
                                .foregroundStyle(factor.years <= 0 ? DesignTokens.complete : DesignTokens.partial)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                    Text(factor.kind.title)
                                    Text(factor.value).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: factor.kind.symbol)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            } else {
                Section {
                    Text(emptyText).foregroundStyle(.secondary)
                }
            }
            Section {
                EmptyView()
            } footer: {
                Text("Health age starts at your real age and adds or takes away years for each measure from the last 30 days, compared with what's typical at your age: cardio fitness (VO2 max) counts most, then resting heart rate, heart rate variability, sleep, steps, weekly exercise and waist or body fat. It's a motivator, not a medical test.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Health age")
        .task { await insights.load() }
        .refreshable {
            await health.refresh()
            await insights.load(force: true)
        }
    }

    private var currentHealthAge: HealthAge? {
        insights.healthAge(weeklyExerciseMinutes: training.weeklyExerciseMinutes(external: health.externalWorkouts),
                           units: training.data.profile.units)
    }

    private var emptyText: String {
        if !health.hasRequestedAccess {
            return "Turn on Apple Health in Settings to see your health age."
        }
        if health.age == nil {
            return "Add your birthday in the Health app (Profile > Health Details) to see your health age."
        }
        return "Not enough Health data yet. Wearing Apple Watch for a few days records resting heart rate, HRV, sleep and VO2 max."
    }

    private func yearsText(_ years: Double) -> String {
        let rounded = (years * 2).rounded() / 2
        if rounded == 0 { return "±0 yr" }
        let value = abs(rounded).truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", abs(rounded)) : String(format: "%.1f", abs(rounded))
        return "\(rounded > 0 ? "+" : "−")\(value) yr"
    }
}
