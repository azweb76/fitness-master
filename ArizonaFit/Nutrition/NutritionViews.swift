import SwiftUI

struct TodayHydrationProgress: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @AppStorage("nutrition.waterGoalML") private var goal = 0
    @AppStorage(WakingHours.storageKey) private var savedHours = 0

    let now: Date
    var compact = false

    var body: some View {
        Group {
            if let hours = WakingHours(rawValue: savedHours), goal > 0 {
                TimelineView(.everyMinute) { context in
                    progress(at: max(context.date, Date()), hours: hours)
                }
            } else {
                progress(at: now, hours: nil)
            }
        }
        .task { if training.allowsOwnerServices { await health.refreshNutrition() } }
    }

    private func progress(at now: Date, hours: WakingHours?) -> some View {
        let snapshot = health.nutritionSnapshot
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let readsWater = health.isAvailable && health.nutritionReads.contains(.water)
        let expected = readsWater ? hours?.expectedProgressToday(at: now, calendar: calendar) : nil
        let total = readsWater ? snapshot?.total(.water, day: today) : nil
        let units = training.profile.units
        let expectedLabel = expected.map {
            String(localized: "Expected \($0.formatted(.percent.precision(.fractionLength(0)))) by now")
        }
        // Compared as shown, so the plus never appears beside two equal amounts.
        let isPastGoal = goal > 0 && total.map {
            $0 > Double(goal) && NutritionText.water($0, units: units) != NutritionText.water(Double(goal), units: units)
        } ?? false
        return TodayGoalTile(title: compact ? "Water" : "Water today",
                             progress: goal > 0 ? total.map { $0 / Double(goal) } : nil,
                             progressColor: .blue, marker: expected, markerLabel: expectedLabel,
                             pastGoalLabel: isPastGoal ? String(localized: "Past your daily goal") : nil) {
            Text(NutritionText.water(total, units: units))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            if readsWater, goal > 0 {
                Text("Daily goal \(NutritionText.water(Double(goal), units: units))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if health.nutritionReads.contains(.caffeine) {
                let title: LocalizedStringKey = compact ? "Caffeine" : "Caffeine today"
                LabeledContent(title, value: NutritionText.today(.caffeine, unit: UnitMass.milligrams, snapshot: snapshot))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct TodayHydrationLogView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @AppStorage("nutrition.waterGoalML") private var goal = 0
    @State private var editingGoal = false
    @State private var ouncesText = "4"
    @FocusState private var isEditingAmount: Bool

    private var customMilliliters: Double? {
        let text = ouncesText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let ounces = try? Double(text, format: .number, lenient: false),
              ounces.isFinite, ounces > 0 else { return nil }
        let milliliters = UnitSystem.imperial.waterMilliliters(fromDisplay: ounces)
        return milliliters.isFinite && milliliters > 0 ? milliliters : nil
    }

    var body: some View {
        let units = training.profile.units
        NavigationStack {
            Form {
                Section {
                    if health.isAvailable {
                        if !health.nutritionReads.contains(.water) {
                            Button("Set up Water in Apple Health") {
                                let authorized = ownerCheck()
                                Task { await health.connectNutrition([.water], authorized: authorized) }
                            }
                            .disabled(health.nutritionActionInProgress)
                        }
                        LabeledContent("Amount (US fl oz)") {
                            TextField("Amount (US fl oz)", text: $ouncesText)
                                .labelsHidden()
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.decimalPad)
                                .focused($isEditingAmount)
                                .disabled(health.nutritionActionInProgress)
                        }
                        Button("Add water") {
                            guard let customMilliliters else { return }
                            isEditingAmount = false
                            logWater(milliliters: customMilliliters)
                        }
                        .disabled(customMilliliters == nil || health.nutritionActionInProgress)
                        ForEach(units.waterPresets, id: \.self) { amount in
                            Button {
                                isEditingAmount = false
                                logWater(milliliters: units.waterMilliliters(fromDisplay: amount))
                            } label: {
                                Text("Add \(NutritionText.amount(amount, unit: units.waterVolumeUnit))")
                            }
                            .disabled(health.nutritionActionInProgress)
                        }
                        if let amount = health.lastWaterAmount {
                            HStack {
                                Text("Saved \(NutritionText.water(amount, units: units)) to Health")
                                Spacer()
                                Button("Undo") { Task { await health.undoWater() } }
                                    .disabled(health.nutritionActionInProgress)
                            }
                            .font(.subheadline)
                        }
                    } else {
                        Text("Apple Health is unavailable on this device.").foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button(goal > 0 ? "Edit daily water goal" : "Set daily water goal") { editingGoal = true }
                    NavigationLink("Waking hours") { WakingHoursEditor() }
                    NavigationLink("Hydration & fueling") { NutritionProgressView() }
                }
            }
            .navigationTitle("Log hydration")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $editingGoal) { WaterGoalEditor(goal: $goal, units: units) }
            .nutritionErrorAlert(health)
        }
    }

    private func logWater(milliliters: Double) {
        let authorized = ownerCheck()
        Task { await health.logWater(milliliters: milliliters, authorized: authorized) }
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
        let units = training.profile.units
        return Section {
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
                                    LabeledContent(source.name, value: NutritionText.water(source.amount, units: units))
                                }
                            } label: {
                                LabeledContent(day.formatted(date: .abbreviated, time: .omitted),
                                    value: NutritionText.water(snapshot.total(.water, day: day), units: units))
                            }
                        }
                    }
                } else {
                    Text("Water history is unavailable.").foregroundStyle(.secondary)
                }
            }
            connect("Set up Water in Apple Health", metrics: [.water])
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

enum NutritionText {
    static var missing: String { String(localized: "No entries visible") }

    static func water(_ milliliters: Double?, units: UnitSystem) -> String {
        amount(milliliters.map { units.displayWater(milliliters: $0) }, unit: units.waterVolumeUnit)
    }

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
