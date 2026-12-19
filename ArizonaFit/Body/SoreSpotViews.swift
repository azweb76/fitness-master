import SwiftUI

extension SoreSpot {
    var localizedTitle: String { String(localized: String.LocalizationValue(title)) }

    /// "knee", "lower back and wrist": for the middle of a sentence.
    static func list(_ spots: some Collection<SoreSpot>) -> String {
        let names = SoreSpot.allCases.filter { spots.contains($0) }.map { $0.localizedTitle.lowercased() }
        return ListFormatter.localizedString(byJoining: names)
    }
}

/// Pick the sore spots to go easy on.
struct SoreSpotsView: View {
    @EnvironmentObject private var training: TrainingStore

    var body: some View {
        Form {
            Section {
                ForEach(SoreSpot.allCases) { spot in
                    Toggle(isOn: binding(for: spot)) {
                        Label(LocalizedStringKey(spot.title), systemImage: spot.symbol)
                    }
                }
            } footer: {
                Text("Workouts swap out exercises that load a sore spot for ones that go easy on it, and show the swaps before you start. A rough guide, not a diagnosis: if pain is sharp, gets worse or lasts more than a few days, check with a doctor or physical therapist.")
            }
            if !training.profile.soreSpots.isEmpty {
                Section {
                    Button("I'm better: clear all") {
                        training.updateProfile {
                            $0.soreSpots = []
                            $0.soreSpotsSince = nil
                        }
                    }
                }
            }
        }
        .navigationTitle("Sore spots")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func binding(for spot: SoreSpot) -> Binding<Bool> {
        Binding(get: { training.profile.soreSpots.contains(spot) },
                set: { on in
                    training.updateProfile {
                        if on { $0.soreSpots.insert(spot) } else { $0.soreSpots.remove(spot) }
                        $0.soreSpotsSince = $0.soreSpots.isEmpty ? nil : Date()
                    }
                })
    }
}

/// Today: what's being eased, and a quick way to say something's sore.
struct SoreSpotsCard: View {
    @EnvironmentObject private var training: TrainingStore
    /// The next session's plan, to count its swaps.
    let nextPlan: WorkoutPlan?
    @State private var editing = false

    var body: some View {
        let spots = training.profile.soreSpots
        Group {
            if spots.isEmpty {
                Button {
                    editing = true
                } label: {
                    Label("Something sore? Swap exercises around it", systemImage: "bandage")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, DesignTokens.spaceXS)
            } else {
                VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                    Label("Going easy on your \(SoreSpot.list(spots))", systemImage: "bandage")
                        .font(.headline)
                    Text(detail(spots))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack {
                        Button("Change") { editing = true }
                            .buttonStyle(.bordered)
                        Spacer()
                        Button("I'm better") {
                            training.updateProfile {
                                $0.soreSpots = []
                                $0.soreSpotsSince = nil
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .fmCard()
            }
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                SoreSpotsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { editing = false }
                        }
                    }
            }
        }
    }

    private func detail(_ spots: Set<SoreSpot>) -> LocalizedStringKey {
        guard let nextPlan else { return "Workouts swap out exercises that load it, and show the swaps before you start." }
        let count = SoreSpotSwap.adjust(nextPlan, avoiding: spots, equipment: training.profile.equipment).changes.count
        switch count {
        case 0: return "Your next session doesn't load it, so nothing changes."
        case 1: return "1 exercise in your next session changes. You'll see it before you start."
        default: return "\(count) exercises in your next session change. You'll see them before you start."
        }
    }
}

/// On the workout preview: what was swapped and why.
struct SoreSpotChangesSection: View {
    let changes: [SoreSpotSwap.Change]
    let library: ExerciseLibrary

    private var spots: Set<SoreSpot> {
        changes.reduce(into: Set<SoreSpot>()) { $0.formUnion($1.spots) }
    }

    var body: some View {
        Section {
            ForEach(changes) { change in
                let from = library.exercise(id: change.from)?.name ?? change.from
                if let to = change.to {
                    Label("\(from) → \(library.exercise(id: to)?.name ?? to)", systemImage: "arrow.left.arrow.right")
                } else {
                    Label("\(from): left out", systemImage: "minus.circle")
                }
            }
        } header: {
            Text("Easy on your \(SoreSpot.list(spots))")
        } footer: {
            Text("If something still hurts, skip it. Pain that's sharp or getting worse is worth checking with a doctor or physical therapist.")
        }
    }
}
