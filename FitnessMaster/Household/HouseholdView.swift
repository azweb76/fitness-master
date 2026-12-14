import SwiftUI

/// Settings → People: who trains on this device. Each person has their own plan, history, goal and reminder.
struct HouseholdView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var household: HouseholdStore

    @State private var newName = ""
    @State private var adding = false
    @State private var renaming: HouseholdMember?
    @State private var renameText = ""
    @State private var removing: HouseholdMember?

    var body: some View {
        List {
            Section {
                ForEach(household.members) { member in
                    Button { app.switchPerson(to: member) } label: {
                        HStack {
                            PersonBadge(name: member.name)
                            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                                Text(member.name).foregroundStyle(.primary)
                                if member.isPrimary {
                                    Text("Device owner · Apple Health, Watch and iCloud")
                                        .font(DesignTokens.TypeStyle.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if member.id == household.active.id {
                                Image(systemName: "checkmark").foregroundStyle(DesignTokens.accent)
                                    .accessibilityLabel("Training now")
                            }
                        }
                    }
                    .swipeActions {
                        if !member.isPrimary {
                            Button("Remove", role: .destructive) { removing = member }
                        }
                        Button("Rename") { renameText = member.name; renaming = member }
                            .tint(.gray)
                    }
                    .contextMenu {
                        Button("Rename", systemImage: "pencil") { renameText = member.name; renaming = member }
                        if !member.isPrimary {
                            Button("Remove", systemImage: "trash", role: .destructive) { removing = member }
                        }
                    }
                }
            } footer: {
                Text("Tap a person to switch. Each person has their own plan, workouts, goal and reminder. Apple Health, the watch and iCloud belong to the device owner.")
            }

            if household.household.canAdd {
                Section {
                    Button("Add person", systemImage: "person.badge.plus") { newName = ""; adding = true }
                }
            }
        }
        .navigationTitle("People")
        .alert("Add person", isPresented: $adding) {
            TextField("Name", text: $newName)
            Button("Add") {
                if let member = household.add(name: newName) { app.switchPerson(to: member) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They'll set up their own plan with a short benchmark.")
        }
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Save") { if let member = renaming { household.rename(member, to: renameText) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Remove \(removing?.name ?? "")?",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("Remove and erase their data", role: .destructive) {
                if let member = removing { app.removePerson(member) }
            }
        } message: {
            Text("Their plan and workout history are deleted from this device.")
        }
    }
}

/// Initial in a circle, for the person switcher.
struct PersonBadge: View {
    let name: String

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(Circle().fill(DesignTokens.accent))
            .accessibilityHidden(true)
    }
}

/// Toolbar menu to switch people quickly; shown only when there's more than one person.
struct PersonSwitcher: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var household: HouseholdStore

    var body: some View {
        if household.hasOthers {
            Menu {
                Picker("Who's training", selection: Binding(
                    get: { household.active.id },
                    set: { id in if let member = household.household.member(id: id) { app.switchPerson(to: member) } })) {
                    ForEach(household.members) { Text($0.name).tag($0.id) }
                }
            } label: {
                PersonBadge(name: household.active.name)
            }
            .accessibilityLabel("Switch person, \(household.active.name) is training")
        }
    }
}
