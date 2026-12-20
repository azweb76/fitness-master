import SwiftUI

struct EquipmentSettingsView: View {
    @EnvironmentObject private var training: TrainingStore
    @State private var addingLocation = false
    @State private var name = ""

    var body: some View {
        List {
            Section {
                Picker("Default location", selection: Binding(
                    get: { training.profile.defaultEquipmentLocationID },
                    set: { id in training.updateProfile { $0.setDefaultEquipmentLocation(id) } }
                )) {
                    ForEach(training.profile.equipmentLocations) { location in
                        Text(location.displayName).tag(location.id)
                    }
                }
            } footer: {
                Text("You can choose a different setup for a single workout in its preview.")
            }
            Section("Locations") {
                ForEach(training.profile.equipmentLocations) { location in
                    NavigationLink {
                        EquipmentLocationEditor(id: location.id)
                    } label: {
                        Text(location.displayName)
                    }
                }
                Button("Add location", systemImage: "plus") {
                    name = ""
                    addingLocation = true
                }
            }
        }
        .navigationTitle("Equipment")
        .alert("Add equipment location", isPresented: $addingLocation) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Add") { training.updateProfile { $0.addEquipmentLocation(named: name) } }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}

private struct EquipmentLocationEditor: View {
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var confirmingDelete = false
    @State private var renaming = false
    @State private var name = ""

    var body: some View {
        if let location = training.profile.equipmentLocation(id) {
            List {
                Section {
                    ForEach(Equipment.allCases, id: \.self) { item in
                        Toggle(LocalizedStringKey(item.displayName), isOn: Binding(
                            get: { training.profile.equipmentLocation(id)?.equipment.contains(item) == true },
                            set: { has in
                                training.updateProfile { profile in
                                    guard var equipment = profile.equipmentLocation(id)?.equipment else { return }
                                    if has { equipment.insert(item) } else { equipment.remove(item) }
                                    profile.setEquipment(equipment, at: id)
                                }
                            }
                        ))
                    }
                } footer: {
                    if location.equipment.contains(.gym) {
                        Text("Gym machines includes access to all listed equipment.")
                    }
                }
                if location.isCustom {
                    Section {
                        Button("Rename location") {
                            name = location.name
                            renaming = true
                        }
                        Button("Delete location", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .navigationTitle(location.displayName)
            .alert("Rename equipment location", isPresented: $renaming) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save") { training.updateProfile { $0.renameEquipmentLocation(id, to: name) } }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .confirmationDialog("Delete this equipment location?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete location", role: .destructive) {
                    if training.updateProfile({ $0.removeEquipmentLocation(id) }) { dismiss() }
                }
            } message: {
                if training.profile.defaultEquipmentLocationID == id {
                    Text("Home will become your default location.")
                }
            }
        }
    }
}
