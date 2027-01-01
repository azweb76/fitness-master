import SwiftUI

/// Train: today's HIIT class at the length you like, and the other focuses.
struct HIITClassSection: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @AppStorage("hiitClassMinutes") private var minutes = 45

    var body: some View {
        let today = Date()
        let todaysFocus = HIITClass.focus(for: today)
        let seed = HIITClass.seed(for: today)
        Section {
            Picker("Length", selection: $minutes) {
                ForEach(HIITClass.lengths, id: \.self) { Text("\($0) min").tag($0) }
            }
            .pickerStyle(.segmented)
            LowImpactToggle()
            ForEach([todaysFocus] + HIITClass.Focus.allCases.filter { $0 != todaysFocus }) { focus in
                let plan = HIITClass.make(focus: focus, minutes: minutes, equipment: training.profile.equipment, seed: seed)
                let flags = focus == .power ? training.profile.enabledMovementFlags
                    : training.profile.movementFlags(for: plan)
                    NavigationLink {
                        ClassDetailView(plan: plan, focus: focus)
                    } label: {
                        VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                            HStack {
                                Text(LocalizedStringKey(focus.title))
                                if focus == todaysFocus {
                                    Text("Today").font(.caption.weight(.semibold)).foregroundStyle(DesignTokens.accent)
                                }
                            }
                            Text(LocalizedStringKey(focus.subtitle)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    .labeledForMovement(flags)
            }
        } header: {
            Text("HIIT class")
        } footer: {
            Text("A coached class at home: warm-up, cardio and strength stations in turn, a Tabata finisher and a cool-down, built from your equipment. A new mix each day. Turn on the spoken coach to be talked through it.")
        }
    }
}

/// A class's stations before you start.
struct ClassDetailView: View {
    let plan: WorkoutPlan
    let focus: HIITClass.Focus

    @EnvironmentObject private var app: AppModel
    private let library = ExerciseLibrary.bundled

    /// Stations in order: label, its blocks.
    private func stations(in plan: WorkoutPlan) -> [(title: String, blocks: [PlannedBlock])] {
        var result: [(title: String, blocks: [PlannedBlock])] = []
        for block in plan.blocks {
            let title = block.label ?? block.section.title
            if result.last?.title == title {
                result[result.count - 1].blocks.append(block)
            } else {
                result.append((title, [block]))
            }
        }
        return result
    }

    var body: some View {
        let prepared = app.previewPrescription(for: plan)
        List {
            Section {
                Text(LocalizedStringKey(focus.subtitle)).foregroundStyle(.secondary)
                LabeledContent("Estimated time", value: "\(Int((WorkoutEstimate.seconds(for: prepared.plan) / 60).rounded())) min")
            }
            MovementSubstitutionSections(prescription: prepared, library: library)
            ForEach(Array(stations(in: prepared.plan).enumerated()), id: \.offset) { _, station in
                Section {
                    ForEach(moves(in: station.blocks), id: \.id) { move in
                        let exercise = library.exercise(id: move.id)
                        ExerciseLink(exerciseID: move.id) {
                            Label {
                                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                    Text(exercise?.name ?? move.id)
                                    Text(move.detail).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: exercise?.symbol ?? "figure.mixed.cardio")
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(DesignTokens.accent)
                            }
                        }
                    }
                } header: {
                    Text(String(localized: String.LocalizationValue(station.title)))
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(LocalizedStringKey(focus.title))
        .toolbar {
            ToolbarItem(placement: .primaryAction) { WorkoutFavoriteButton(id: .hiit(focus)) }
        }
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                app.startClass(plan, focus: focus)
            } label: {
                Text("Start class").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(DesignTokens.spaceMD)
            .background(.regularMaterial)
        }
    }

    /// Each exercise once per station: "3 × 0:40", or "5 × 1:00 · walk 0:30".
    private func moves(in blocks: [PlannedBlock]) -> [(id: String, detail: String)] {
        var order: [String] = []
        var sets: [String: [PlannedSet]] = [:]
        for block in blocks {
            if sets[block.exerciseID] == nil { order.append(block.exerciseID) }
            sets[block.exerciseID, default: []] += block.sets
        }
        return order.map { id in
            let all = sets[id] ?? []
            guard let first = all.first else { return (id, "") }
            let target = ActiveWorkoutView.describe(first.target)
            var detail = all.count > 1 ? "\(all.count) × \(target)" : target
            if first.recovery.kind == .walk, first.recovery.seconds > 0 {
                detail += " · " + String(localized: "walk \(ActiveWorkoutView.clock(TimeInterval(first.recovery.seconds)))")
            }
            return (id, detail)
        }
    }
}
