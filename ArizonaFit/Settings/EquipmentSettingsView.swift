import SwiftUI

struct EquipmentSettingsView: View {
    @EnvironmentObject private var training: TrainingStore
    @State private var addingLocation = false
    @State private var name = ""
    @State private var pendingDeletion: ListDeletion<String>?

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
                        LabeledContent {
                            Text("\(location.equipment.count.formatted()) items")
                        } label: {
                            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                Text(location.displayName)
                                if location.id == training.profile.defaultEquipmentLocationID {
                                    Text("Default").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if location.isCustom && !training.isEquipmentLocationUsedByWorkouts(location.id) {
                            Button("Delete", role: .destructive) {
                                pendingDeletion = .init(item: location.id, name: location.displayName, generation: training.generation)
                            }
                        }
                    }
                }
                Button("Add location", systemImage: "plus") {
                    name = ""
                    addingLocation = true
                }
            }
        }
        .navigationTitle("Equipment")
        .confirmListDeletion($pendingDeletion, training: training, message: "If this is your default location, Home will become your default.") { id in
            _ = training.deleteEquipmentLocation(id)
        }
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
    @EnvironmentObject private var household: HouseholdStore
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var addingEquipment = false
    @State private var addingRack = false
    @State private var confirmingDelete = false
    @State private var renaming = false
    @State private var name = ""
    @State private var pairingMachine: RogueEchoMachine?

    var body: some View {
        if let location = training.profile.equipmentLocation(id) {
            let inventory = location.equipment.filter { $0 != .gym }
            List {
                Section {
                    Button("Add a rack system", systemImage: "square.stack.3d.up") { addingRack = true }
                    Button("Add equipment", systemImage: "plus") { addingEquipment = true }
                        .disabled(inventory.count == Equipment.inventoryOptions.count)
                    if inventory.isEmpty {
                        Text("No equipment added").foregroundStyle(.secondary)
                    }
                } footer: {
                    if location.equipment.contains(.gym) {
                        Text("This location previously used Full gym access. Add the equipment available here individually.")
                    }
                }
                ForEach(EquipmentCategory.grouped(inventory), id: \.category) { group in
                    Section(LocalizedStringKey(group.category.title)) {
                        ForEach(group.items, id: \.self) { item in
                            Text(LocalizedStringKey(item.displayName))
                        }
                        .onDelete { offsets in
                            let removed = offsets.map { group.items[$0] }
                            training.updateProfile { profile in
                                guard let current = profile.equipmentLocation(id) else { return }
                                profile.setEquipment(current.equipment.subtracting(removed), at: id)
                            }
                        }
                    }
                }
                let machines = RogueEchoMachine.allCases.filter { location.equipment.contains($0.equipment) }
                if !machines.isEmpty {
                    Section("Bluetooth monitors") {
                        ForEach(machines) { machine in
                            Button(LocalizedStringKey(machine.equipment.displayName), systemImage: "antenna.radiowaves.left.and.right") {
                                pairingMachine = machine
                            }
                        }
                    }
                }
                if location.isCustom {
                    let usedByWorkouts = training.isEquipmentLocationUsedByWorkouts(id)
                    Section {
                        Button("Rename location") {
                            name = location.name
                            renaming = true
                        }
                        Button("Delete location", role: .destructive) { confirmingDelete = true }
                            .disabled(usedByWorkouts)
                    } footer: {
                        if usedByWorkouts {
                            Text("Change the location of workouts that use this location before deleting it.")
                        }
                    }
                }
            }
            .navigationTitle(location.displayName)
            .toolbar {
                if !inventory.isEmpty {
                    ToolbarItem(placement: .primaryAction) { EditButton() }
                }
            }
            .sheet(isPresented: $addingEquipment) {
                AddEquipmentView(existing: location.equipment) { selected in
                    training.updateProfile { $0.addEquipment(selected, at: id) }
                }
                .trainingSaveAlert(training)
            }
            .sheet(isPresented: $addingRack) {
                RackSystemPicker(locationName: location.displayName, owned: location.equipment) { added in
                    training.updateProfile { $0.addEquipment(added, at: id) }
                }
                .trainingSaveAlert(training)
            }
            .sheet(item: $pairingMachine) { machine in
                RogueEchoPairingSettings(pairing: RogueEchoPairing(profileID: household.active.id, locationID: id, machine: machine))
            }
            .alert("Rename equipment location", isPresented: $renaming) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save") { training.updateProfile { $0.renameEquipmentLocation(id, to: name) } }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .confirmationDialog("Delete this equipment location?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete location", role: .destructive) {
                    if training.deleteEquipmentLocation(id) { dismiss() }
                }
            } message: {
                if training.profile.defaultEquipmentLocationID == id {
                    Text("Home will become your default location.")
                }
            }
        }
    }
}

private struct AddEquipmentView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selected: Set<Equipment> = []
    let existing: Set<Equipment>
    let add: (Set<Equipment>) -> Bool

    var body: some View {
        let matches = Equipment.inventoryOptions.filter {
            !existing.contains($0) && (search.isEmpty || $0.displayName.localizedCaseInsensitiveContains(search)
                || String(localized: String.LocalizationValue($0.displayName)).localizedCaseInsensitiveContains(search))
        }
        NavigationStack {
            List {
                ForEach(EquipmentCategory.grouped(matches), id: \.category) { group in
                    Section(LocalizedStringKey(group.category.title)) {
                        ForEach(group.items, id: \.self) { row($0) }
                    }
                }
                if matches.isEmpty, !search.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .navigationTitle("Add equipment")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "Search equipment")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { if add(selected) { dismiss() } }
                        .disabled(selected.isEmpty)
                }
            }
        }
    }

    private func row(_ item: Equipment) -> some View {
        let isSelected = selected.contains(item)
        return Button {
            if isSelected { selected.remove(item) }
            else { selected.insert(item) }
        } label: {
            HStack {
                Text(LocalizedStringKey(item.displayName))
                Spacer()
                if isSelected { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
