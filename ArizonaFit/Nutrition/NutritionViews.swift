import SwiftUI

struct TodayHydrationCard: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @AppStorage("nutrition.waterGoalML") private var goal = 0
    @State private var editingGoal = false

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            NavigationLink {
                NutritionProgressView()
            } label: {
                TodayLinkRow(title: "Hydration", symbol: "drop")
            }
            .buttonStyle(.plain)
            if health.isAvailable {
                if health.nutritionReads.contains(.water) {
                    LabeledContent("Water today", value: NutritionText.today(.water, unit: UnitVolume.milliliters,
                                                                             snapshot: health.nutritionSnapshot))
                    if goal > 0 {
                        let total = health.nutritionSnapshot?.total(.water, day: Calendar.current.startOfDay(for: Date()))
                        if let total {
                            ProgressView(value: min(total, Double(goal)), total: Double(goal)) {
                                Text("Daily goal")
                            } currentValueLabel: {
                                Text(NutritionText.amount(Double(goal), unit: UnitVolume.milliliters))
                            }
                        } else {
                            LabeledContent("Daily goal", value: NutritionText.amount(Double(goal), unit: UnitVolume.milliliters))
                        }
                    }
                } else {
                    Button("Read water from Apple Health") {
                        let authorized = ownerCheck()
                        Task { await health.connectNutrition([.water], authorized: authorized) }
                    }
                    .disabled(health.nutritionActionInProgress)
                }
                HStack {
                    ForEach([250, 500], id: \.self) { amount in
                        Button {
                            let authorized = ownerCheck()
                            Task { await health.logWater(milliliters: amount, authorized: authorized) }
                        } label: {
                            Text("Add \(NutritionText.amount(Double(amount), unit: UnitVolume.milliliters))")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .disabled(health.nutritionActionInProgress)
                if let amount = health.lastWaterAmount {
                    HStack {
                        Text("Saved \(NutritionText.amount(amount, unit: UnitVolume.milliliters)) to Health")
                        Spacer()
                        Button("Undo") { Task { await health.undoWater() } }
                            .disabled(health.nutritionActionInProgress)
                    }
                    .font(.subheadline)
                }
            } else {
                Text("Apple Health is unavailable on this device.").foregroundStyle(.secondary)
            }
            Button(goal > 0 ? "Edit daily water goal" : "Set daily water goal") { editingGoal = true }
                .font(.subheadline)
            if health.nutritionReads.contains(.caffeine) {
                Divider()
                LabeledContent("Caffeine today", value: NutritionText.today(.caffeine, unit: UnitMass.milligrams,
                                                                             snapshot: health.nutritionSnapshot))
            }
        }
        .fmCard()
        .task { if training.allowsOwnerServices { await health.refreshNutrition() } }
        .sheet(isPresented: $editingGoal) { WaterGoalEditor(goal: $goal) }
        .nutritionErrorAlert(health)
    }

    private func ownerCheck() -> () -> Bool {
        let generation = training.generation
        return { training.canSync(generation) }
    }
}

struct NutritionProgressView: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    private var macros: Set<NutritionMetric> { [.protein, .carbohydrates] }

    var body: some View {
        List {
            if health.isAvailable {
                waterHistory
                caffeine
                fuelingTrends
            } else {
                Text("Apple Health is unavailable on this device.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Hydration & fueling")
        .task { await refresh() }
        .refreshable { await refresh() }
        .nutritionErrorAlert(health)
    }

    private var waterHistory: some View {
        Section {
            if health.nutritionReads.contains(.water) {
                if let snapshot = health.nutritionSnapshot, case .loaded = snapshot.read(.water) {
                    ForEach(NutritionSnapshot.waterDays(ending: Date(), calendar: snapshot.calendar), id: \.self) { day in
                        let sources = snapshot.sources(.water, day: day)
                        if sources.isEmpty {
                            LabeledContent(day.formatted(date: .abbreviated, time: .omitted),
                                           value: NutritionText.missing)
                        } else {
                            DisclosureGroup {
                                ForEach(sources) { source in
                                    LabeledContent(source.name, value: NutritionText.amount(source.amount, unit: UnitVolume.milliliters))
                                }
                            } label: {
                                LabeledContent(day.formatted(date: .abbreviated, time: .omitted),
                                    value: NutritionText.amount(snapshot.total(.water, day: day), unit: UnitVolume.milliliters))
                            }
                        }
                    }
                } else {
                    Text("Water history is unavailable.").foregroundStyle(.secondary)
                }
            } else {
                connect("Read water from Apple Health", metrics: [.water])
            }
            Link("Set up HidrateSpark", destination: URL(string: "https://hidratespark.zendesk.com/hc/en-us/articles/219256347--Apple-Health-Watch")!)
        } header: {
            Text("Water · last 7 days")
        } footer: {
            Text("In HidrateSpark, open Profile → Integrations → Apple Health. Allow HidrateSpark to write Water and Arizona Fit to read Water in Health. Expand a day to see the sources Health reports.")
            Text("Each separate Water entry in Apple Health counts toward the total.")
        }
    }

    private var caffeine: some View {
        Section {
            if health.nutritionReads.contains(.caffeine) {
                LabeledContent("Logged today", value: NutritionText.today(.caffeine, unit: UnitMass.milligrams,
                                                                           snapshot: health.nutritionSnapshot))
                Button("Hide caffeine tracking") { Task { await health.disconnectNutrition([.caffeine]) } }
                    .disabled(health.nutritionActionInProgress)
            } else {
                connect("Show caffeine from Apple Health", metrics: [.caffeine])
            }
            Link("Set up Ember", destination: URL(string: "https://support.ember.com/en-US/how-do-you-use-the-ember-with-health-kit-1757601")!)
        } header: {
            Text("Caffeine")
        } footer: {
            Text("Ember can estimate caffeine from a drink preset that uses Apple Health.")
        }
    }

    private var fuelingTrends: some View {
        Section {
            if macros.isSubset(of: health.nutritionReads) {
                if let snapshot = health.nutritionSnapshot {
                    let weeks = NutritionSnapshot.weeks(ending: Date(), calendar: snapshot.calendar)
                    ForEach(weeks, id: \.self) { week in
                        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                            Text(week == weeks.first
                                 ? String(localized: "This week so far")
                                 : week.formatted(date: .abbreviated, time: .omitted))
                                .font(.subheadline.weight(.semibold))
                            LabeledContent("Protein", value: weeklyAmount(.protein, week: week, snapshot: snapshot))
                            LabeledContent("Carbohydrates", value: weeklyAmount(.carbohydrates, week: week, snapshot: snapshot))
                        }
                    }
                }
                Button("Hide protein and carbs") { Task { await health.disconnectNutrition(macros) } }
                    .disabled(health.nutritionActionInProgress)
            } else {
                connect("Show protein and carbs from Apple Health", metrics: macros)
            }
        } header: {
            Text("Logged protein & carbs · weekly")
        } footer: {
            Text("Totals reflect the entries available from Apple Health. To import meals, enable Protein and Carbohydrates in your nutrition tracker's Health settings. If entries are missing, check Arizona Fit’s read access in Health.")
        }
    }

    private func weeklyAmount(_ metric: NutritionMetric, week: Date, snapshot: NutritionSnapshot) -> String {
        guard case .loaded = snapshot.read(metric) else { return String(localized: "Unavailable") }
        return NutritionText.amount(snapshot.weeklyTotal(metric, starting: week), unit: UnitMass.grams)
    }

    private func connect(_ title: LocalizedStringKey, metrics: Set<NutritionMetric>) -> some View {
        Button(title) {
            let generation = training.generation
            Task { await health.connectNutrition(metrics) { training.canSync(generation) } }
        }
        .disabled(health.nutritionActionInProgress)
    }

    private func refresh() async {
        if training.allowsOwnerServices { await health.refreshNutrition() }
    }
}

private struct WaterGoalEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var goal: Int
    @State private var draft: Int?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Daily goal (mL)", value: $draft, format: .number)
                    .keyboardType(.numberPad)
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
                        guard let draft, draft > 0 else { return }
                        goal = draft
                        dismiss()
                    }
                    .disabled((draft ?? 0) <= 0)
                }
            }
        }
        .onAppear { draft = goal > 0 ? goal : nil }
    }
}

private enum NutritionText {
    static var missing: String { String(localized: "No entries visible") }

    static func today<Unit: Dimension>(_ metric: NutritionMetric, unit: Unit, snapshot: NutritionSnapshot?) -> String {
        guard let snapshot, snapshot.today == Calendar.current.startOfDay(for: Date()),
              case .loaded = snapshot.read(metric) else { return String(localized: "Unavailable") }
        return amount(snapshot.total(metric, day: snapshot.today), unit: unit)
    }

    static func amount<Unit: Dimension>(_ amount: Double?, unit: Unit) -> String {
        guard let amount else { return missing }
        return Measurement(value: amount, unit: unit)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }
}

private extension View {
    func nutritionErrorAlert(_ health: HealthService) -> some View {
        alert("Apple Health", isPresented: Binding(
            get: { health.nutritionError != nil },
            set: { if !$0 { health.nutritionError = nil } }
        )) {
            Button("OK") { health.nutritionError = nil }
        } message: {
            Text(health.nutritionError ?? "")
        }
    }
}
