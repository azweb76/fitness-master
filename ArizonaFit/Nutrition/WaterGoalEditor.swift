import SwiftUI

struct WaterGoalEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var health: HealthService
    @EnvironmentObject private var training: TrainingStore
    @Binding var goal: Int
    // Keep the editor's units steady if Settings changes in another window while editing.
    @State private var units: UnitSystem
    @State private var draft: Double?
    @State private var reference: Int
    @State private var weight: BodyMeasurement?
    @State private var loadingEstimate = false
    @State private var checkedWeight = false

    init(goal: Binding<Int>, units: UnitSystem) {
        _goal = goal
        _units = State(initialValue: units)
        _reference = State(initialValue: goal.wrappedValue)
        _draft = State(initialValue: goal.wrappedValue > 0
                       ? WaterGoal.editorAmount(milliliters: goal.wrappedValue, units: units) : nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                NumberField(title: units == .imperial ? "Daily goal (US fl oz)" : "Daily goal (mL)", value: $draft,
                            step: units == .imperial ? 4 : 100, range: units == .imperial ? 4...1_000 : 100...30_000,
                            start: units == .imperial ? 64 : 2_000, fractionDigits: 1)
                Section {
                    Button("Estimate from body weight") {
                        let generation = training.generation
                        Task {
                            loadingEstimate = true
                            defer { loadingEstimate = false }
                            guard training.canSync(generation) else { return }
                            let latest = await health.latestBodyWeight()
                            guard training.canSync(generation) else { return }
                            weight = latest
                            checkedWeight = true
                        }
                    }
                    .disabled(loadingEstimate)
                    if let weight, let estimate = WaterGoal.estimate(weightKg: weight.value) {
                        let amount = NutritionText.water(Double(estimate), units: units)
                        LabeledContent("Starting estimate", value: amount)
                        Text("Based on \(weight.formatted(units: units)) recorded on \(weight.date.formatted(date: .abbreviated, time: .omitted)).")
                            .foregroundStyle(.secondary)
                        Button("Use estimate") {
                            reference = estimate
                            draft = WaterGoal.editorAmount(milliliters: estimate, units: units)
                        }
                    } else if checkedWeight {
                        Text("No recent body weight is available. You can enter a goal manually or add a weight in Apple Health and allow Arizona Fit to read it.")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("The estimate uses 30 mL per kg of body weight as an editable starting point. Water needs vary, and food and other drinks contribute to total intake.")
                }
                if goal > 0 {
                    Button("Remove goal", role: .destructive) { goal = 0; dismiss() }
                }
            }
            .navigationTitle("Daily water goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let saved = WaterGoal.milliliters(input: draft, reference: reference, units: units) else { return }
                        goal = saved
                        dismiss()
                    }
                    .disabled(WaterGoal.milliliters(input: draft, reference: reference, units: units) == nil)
                }
            }
        }
    }
}
