import SwiftUI
import Charts

/// Walks and runs: distance per heartbeat over time, pace, and VO2 max from Apple Health.
struct CardioFitnessView: View {
    @EnvironmentObject private var health: HealthService
    @EnvironmentObject private var insights: InsightsLoader
    @EnvironmentObject private var training: TrainingStore

    var body: some View {
        let points = CardioFitness.efficiency(health.externalWorkouts)
        let units = training.profile.units
        let distanceUnit: UnitLength = units == .imperial ? .feet : .meters
        let distanceLabel = units == .imperial ? String(localized: "Feet per beat") : String(localized: "Meters per beat")
        List {
            if let latest = insights.vo2Max.last {
                Section {
                    LabeledContent("VO2 max", value: String(format: "%.1f ml/kg/min", latest.value))
                    LabeledContent("Rating", value: CardioFitness.vo2Rating(latest.value, age: health.age))
                    if insights.vo2Max.count > 1 {
                        Chart(insights.vo2Max, id: \.date) { item in
                            LineMark(x: .value("Date", item.date), y: .value("VO2 max", item.value))
                                .interpolationMethod(.monotone)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 160)
                    }
                } header: {
                    Text("Cardio fitness")
                } footer: {
                    Text("Apple Watch estimates VO2 max during outdoor walks, runs and hikes. Higher is fitter.")
                }
            }
            if points.isEmpty {
                Section {
                    Text("Record walks or runs with Apple Watch (with heart rate and distance) to see how your efficiency changes.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    Chart(points) { point in
                        PointMark(x: .value("Date", point.date), y: .value(distanceLabel, Measurement(value: point.metersPerBeat, unit: UnitLength.meters)
                                           .converted(to: distanceUnit).value))
                            .foregroundStyle(by: .value("Type", point.isRun ? "Run" : "Walk"))
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 200)
                    if let change = CardioFitness.efficiencyChange(points) {
                        Label("\(StrengthText.percent(change)) distance per heartbeat since your first walks and runs here",
                              systemImage: change >= 0 ? "arrow.up.heart" : "arrow.down.heart")
                    }
                } header: {
                    Text("Efficiency")
                } footer: {
                    Text("Distance covered per heartbeat. When the same pace takes fewer beats, your aerobic fitness is improving.")
                }
                Section("Pace and heart rate") {
                    ForEach(points.suffix(10).reversed()) { point in
                        let row = LabeledContent {
                            Text("\(Int(point.averageHeartRate)) bpm")
                        } label: {
                            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                Text(ProgressStats.pace(1000 / point.speed * 60, units: units))
                                Text(point.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if let workout = health.externalWorkouts.first(where: { $0.startDate == point.date }) {
                            NavigationLink { HealthWorkoutDetailView(workout: workout, units: units) } label: { row }
                        } else {
                            row
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Cardio fitness")
        .task { await insights.load() }
    }
}

/// Weight, body fat, lean mass and waist next to strength.
struct BodyCompositionView: View {
    @EnvironmentObject private var insights: InsightsLoader
    @EnvironmentObject private var training: TrainingStore
    @State private var adding = false

    var body: some View {
        let units = training.profile.units
        let strength = StrengthIndex.change(workouts: training.insightWorkouts, days: 90)
        List {
            if let summary = BodyComposition.summary(measurements: insights.body, strengthChange: strength,
                                                     since: Date().addingTimeInterval(-90 * 86_400)) {
                Section { Label(summary, systemImage: "figure.arms.open") }
            }
            ForEach(BodyMeasurement.Kind.allCases, id: \.self) { kind in
                let values = insights.body.filter { $0.kind == kind }
                if !values.isEmpty {
                    Section(kind.title) {
                        if values.count > 1 {
                            Chart(values) { item in
                                LineMark(x: .value("Date", item.date), y: .value(kind.title, item.value))
                                    .interpolationMethod(.monotone)
                            }
                            .chartYScale(domain: .automatic(includesZero: false))
                            .chartYAxis(.hidden)
                            .frame(height: 120)
                        }
                        if let latest = values.last {
                            LabeledContent("Latest · \(latest.date.formatted(date: .abbreviated, time: .omitted))",
                                           value: latest.formatted(units: units))
                        }
                    }
                }
            }
            if let strength {
                Section("Strength · 90 days") {
                    LabeledContent("Change in your lifts", value: StrengthText.percent(strength))
                }
            }
            if insights.body.isEmpty {
                Section {
                    Text("No body measurements in Apple Health yet. Add one here, or use a smart scale that writes to Health.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Body composition")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add measurement")
            }
        }
        .sheet(isPresented: $adding) { AddMeasurementSheet(units: units) }
        .task { await insights.load() }
    }
}

/// Average change across lifts trained in the period (first to last session in it).
enum StrengthIndex {
    static func change(workouts: [CompletedWorkout], days: Int, now: Date = Date()) -> Double? {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let changes = StrengthTrends(workouts: workouts.filter { $0.date >= cutoff }).trends(minimumSessions: 2).compactMap(\.change)
        guard !changes.isEmpty else { return nil }
        return changes.reduce(0, +) / Double(changes.count)
    }
}

private struct AddMeasurementSheet: View {
    let units: UnitSystem
    @EnvironmentObject private var insights: InsightsLoader
    @Environment(\.dismiss) private var dismiss
    @State private var kind: BodyMeasurement.Kind = .weight
    @State private var value: Double?
    @State private var failed = false

    private var unitLabel: String {
        switch kind {
        case .weight, .leanMass: return units.weightUnit
        case .bodyFat: return "%"
        case .waist: return units == .imperial ? "in" : "cm"
        }
    }

    /// What the first tap on + or − gives: your last weight, or a middling number to change from there.
    private var startingValue: Double {
        switch kind {
        case .weight, .leanMass:
            let kilograms = insights.latestWeightKg ?? 75
            return ((units == .imperial ? kilograms * BodyComposition.poundsPerKilogram : kilograms) * 2).rounded() / 2
        case .bodyFat: return 20
        case .waist: return units == .imperial ? 34 : 86
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Measurement", selection: $kind) {
                    ForEach([BodyMeasurement.Kind.weight, .bodyFat, .waist], id: \.self) { Text($0.title).tag($0) }
                }
                NumberField(title: "Value", value: $value, unit: unitLabel, step: 0.5, range: 0.5...1_500, start: startingValue, fractionDigits: 2)
                if failed {
                    Text("Couldn't save to Apple Health. Allow Arizona Fit to write body measurements in the Health app (Sharing > Apps).")
                        .font(.footnote).foregroundStyle(DesignTokens.missed)
                }
            }
            .navigationTitle("Add measurement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled((value ?? 0) <= 0)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() async {
        guard let value else { return }
        let stored: Double
        switch kind {
        case .weight, .leanMass: stored = units == .imperial ? value / BodyComposition.poundsPerKilogram : value
        case .bodyFat: stored = value / 100
        case .waist: stored = units == .imperial ? value * 2.54 : value
        }
        if await insights.add(BodyMeasurement(kind: kind, date: Date(), value: stored)) {
            dismiss()
        } else {
            failed = true
        }
    }
}
