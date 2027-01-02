import SwiftUI

private struct ExerciseLocationKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    /// The equipment location of the workout an exercise is shown in. Nil uses the default location.
    var exerciseLocationID: String? {
        get { self[ExerciseLocationKey.self] }
        set { self[ExerciseLocationKey.self] = newValue }
    }
}

/// Other exercises for the same muscle at the workout's location, or the default one. Each opens when tapped.
struct ExerciseAlternatesSection: View {
    let exercise: Exercise
    /// Handles a tap in place of opening the exercise, for the exercise picker.
    var onSelect: ((Exercise) -> Void)?
    var showsWeightFinder = true

    @EnvironmentObject private var training: TrainingStore
    @Environment(\.exerciseLocationID) private var locationID
    @State private var showsAll = false
    private let shortCount = 5

    var body: some View {
        let muscles = ExerciseAlternates.targetMuscles(of: exercise)
        if !muscles.isEmpty {
            let profile = training.profile
            let location = profile.workoutEquipmentLocation(locationID) ?? profile.defaultEquipmentLocation
            let alternates = ExerciseAlternates.exercises(for: exercise, equipment: location.equipment, profile: profile)
            let names = Muscle.allCases.filter(muscles.contains)
                .map { String(localized: String.LocalizationValue($0.title)) }.formatted(.list(type: .and))
            Section {
                if alternates.isEmpty {
                    Text("No alternates with the equipment at this location.").foregroundStyle(.secondary)
                }
                ForEach(showsAll ? alternates : Array(alternates.prefix(shortCount))) { row($0) }
                if !showsAll, alternates.count > shortCount {
                    Button("Show all \(alternates.count)") { showsAll = true }
                }
            } header: {
                Text("Alternates at \(location.displayName)")
            } footer: {
                Text("Same muscle: \(names)")
            }
        }
    }

    @ViewBuilder
    private func row(_ alternate: Exercise) -> some View {
        if let onSelect {
            Button { onSelect(alternate) } label: {
                HStack {
                    ExerciseRow(exercise: alternate)
                    Spacer()
                    OpensIndicator()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink {
                EditableExerciseView(exercise: alternate, showsWeightFinder: showsWeightFinder)
                    .environment(\.exerciseLocationID, locationID)
            } label: {
                ExerciseRow(exercise: alternate)
            }
        }
    }
}
