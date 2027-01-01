import SwiftUI
import Charts

/// Every lift you've logged: estimated 1RM (or best reps) and volume over time, with plateau alerts.
struct StrengthTrendsView: View {
    @EnvironmentObject private var training: TrainingStore
    private let library = ExerciseLibrary.bundled

    var body: some View {
        let trends = StrengthTrends(workouts: training.insightWorkouts)
        let all = trends.trends()
        let plateaus = trends.plateaus(now: Date())
        List {
            if training.isShowingSampleData {
                Section { Label("Sample data preview", systemImage: "eye").foregroundStyle(.secondary) }
            }
            if !plateaus.isEmpty {
                Section {
                    ForEach(plateaus) { plateau in
                        ExerciseLink(exerciseID: plateau.exerciseID) {
                            Label {
                                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                    Text(name(plateau.exerciseID)).font(.headline)
                                    Text("No new best in \(Plural.count(plateau.sessions, "session")) since \(plateau.since.formatted(date: .abbreviated, time: .omitted)). Try a lighter week, a rep range change or a variation.")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DesignTokens.partial)
                            }
                        }
                    }
                } header: {
                    Text("Plateaus")
                }
            }
            if all.isEmpty {
                ContentUnavailableView("No lifts yet", systemImage: "dumbbell",
                                       description: Text("Finish a strength workout and your trends show up here."))
            } else {
                Section {
                    ForEach(all) { trend in
                        NavigationLink {
                            ExerciseTrendView(trend: trend, showsSampleData: training.isShowingSampleData)
                        } label: {
                            TrendRow(trend: trend, name: name(trend.exerciseID), units: training.profile.units)
                        }
                    }
                } footer: {
                    Text("Weighted lifts show an estimated one-rep max (Epley formula, from sets of 12 reps or fewer). Bodyweight exercises show your best set.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Strength trends")
    }

    private func name(_ id: String) -> String { library.exercise(id: id)?.name ?? id }
}

private struct TrendRow: View {
    let trend: ExerciseTrend
    let name: String
    let units: UnitSystem

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                Text(name).font(.headline)
                Text(StrengthText.best(trend.latest?.best ?? 0, weighted: trend.isWeighted, units: units))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Chart(trend.points) {
                LineMark(x: .value("Date", $0.date), y: .value("Best", $0.best))
                    .interpolationMethod(.monotone)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(width: 80, height: 32)
            .accessibilityHidden(true)
            if let change = trend.change {
                Text(StrengthText.percent(change))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(change >= 0 ? DesignTokens.complete : DesignTokens.missed)
                    .frame(width: 54, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One lift in detail: best over time and volume per session.
struct ExerciseTrendView: View {
    let trend: ExerciseTrend
    var showsSampleData = false
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var insights: InsightsLoader

    var body: some View {
        let units = training.profile.units
        let exercise = ExerciseLibrary.bundled.exercise(id: trend.exerciseID)
        List {
            if showsSampleData {
                Section { Label("Sample data preview", systemImage: "eye").foregroundStyle(.secondary) }
            }
            Section {
                Chart(trend.points) { point in
                    LineMark(x: .value("Date", point.date), y: .value("Best", point.best))
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Date", point.date), y: .value("Best", point.best))
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 200)
                .accessibilityLabel(trend.isWeighted ? "Estimated one-rep max over time" : "Best set over time")
                LabeledContent("Latest", value: StrengthText.best(trend.latest?.best ?? 0, weighted: trend.isWeighted, units: units))
                LabeledContent("All-time best", value: StrengthText.best(trend.allTimeBest, weighted: trend.isWeighted, units: units))
                if training.allowsOwnerServices, trend.isWeighted, let kg = insights.latestWeightKg,
                   let ratio = BodyComposition.relativeStrength(oneRepMax: trend.allTimeBest, bodyweightKg: kg, units: units) {
                    LabeledContent("Relative to bodyweight", value: String(format: "%.2f×", ratio))
                }
            } header: {
                Text(trend.isWeighted ? "Estimated 1-rep max" : "Best set (reps)")
            }
            Section {
                Chart(trend.points) { point in
                    BarMark(x: .value("Date", point.date, unit: .day), y: .value("Volume", point.volume))
                        .foregroundStyle(DesignTokens.accent)
                }
                .frame(height: 160)
                .accessibilityLabel("Volume per session")
            } header: {
                Text(trend.isWeighted ? "Volume (reps × \(units.weightUnit))" : "Total reps")
            }
            if let exercise {
                Section {
                    ExerciseLink(exerciseID: exercise.id) { Label("Edit exercise", systemImage: "slider.horizontal.3") }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(exercise?.name ?? trend.exerciseID)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareCardButton(card: ShareCardView(
                    eyebrow: "Personal record", headline: exercise?.name ?? trend.exerciseID,
                    value: StrengthText.best(trend.allTimeBest, weighted: trend.isWeighted, units: units),
                    lines: [trend.isWeighted ? "Estimated one-rep max" : "Best set",
                            trend.change.map { "\(StrengthText.percent($0)) since my first session" } ?? ""].filter { !$0.isEmpty }))
            }
        }
        .task { if training.allowsOwnerServices { await insights.load() } }
    }
}

enum StrengthText {
    static func best(_ value: Double, weighted: Bool, units: UnitSystem) -> String {
        weighted ? "\(Int(value.rounded())) \(units.weightUnit)" : Plural.count(Int(value), "rep")
    }

    static func percent(_ change: Double) -> String {
        let value = Int((change * 100).rounded())
        return value > 0 ? "+\(value)%" : "\(value)%"
    }
}
