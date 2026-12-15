import SwiftUI

/// Home equipment beyond dumbbells. Exercises that need it show up in pickers and plans.
struct EquipmentSettingsView: View {
    @EnvironmentObject private var training: TrainingStore

    static let options: [Equipment] = [.bench, .barbell, .kettlebell, .bands, .pullUpBar]

    var body: some View {
        List {
            Section {
                ForEach(Self.options, id: \.self) { item in
                    Toggle(LocalizedStringKey(item.displayName), isOn: Binding(
                        get: { training.profile.equipment.contains(item) },
                        set: { has in
                            training.updateProfile {
                                if has { $0.equipment.insert(item) } else { $0.equipment.remove(item) }
                            }
                        }))
                }
            } footer: {
                Text("Exercises that need this equipment appear when you add exercises to a workout.")
            }
        }
        .navigationTitle("Equipment")
    }
}
