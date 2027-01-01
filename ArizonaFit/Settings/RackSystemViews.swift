import SwiftUI

/// Pick a rack or all-in-one trainer, check what comes with it, and add it all to an equipment list at once.
struct RackSystemPicker: View {
    @Environment(\.dismiss) private var dismiss
    let locationName: String
    let owned: Set<Equipment>
    let add: (Set<Equipment>) -> Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(RackSystem.all) { rack in
                        NavigationLink(rack.name) {
                            RackSystemContents(rack: rack, locationName: locationName, owned: owned) { added in
                                if add(added) { dismiss() }
                            }
                        }
                    }
                } footer: {
                    Text("Pick your rack to add everything that comes with it. Don’t see it? Pick a similar one and untick what you don’t have.")
                }
            }
            .navigationTitle("Rack systems")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

private struct RackSystemContents: View {
    let rack: RackSystem
    let locationName: String
    let owned: Set<Equipment>
    let add: (Set<Equipment>) -> Void
    @State private var selected: Set<RackSystem.Item.ID>

    init(rack: RackSystem, locationName: String, owned: Set<Equipment>, add: @escaping (Set<Equipment>) -> Void) {
        self.rack = rack
        self.locationName = locationName
        self.owned = owned
        self.add = add
        _selected = State(initialValue: rack.startingSelection(owned: owned))
    }

    var body: some View {
        let additions = rack.additions(selected: selected, owned: owned)
        List {
            Section {
                LabeledContent("Equipment to add", value: additions.count.formatted())
                LabeledContent("New exercises", value: newExerciseCount(adding: additions).formatted())
            } footer: {
                Text("Adds to \(locationName). Equipment already on your list stays.")
            }
            ForEach(RackSystem.Source.allCases, id: \.self) { source in
                Section {
                    ForEach(rack.items(source)) { row($0) }
                } header: {
                    Text(LocalizedStringKey(source.title))
                } footer: {
                    if source == .optional { Text("Tick what you have.") }
                }
            }
            Section {
                DisclosureGroup("Storage and hardware") {
                    ForEach(rack.hardware, id: \.self) { Text(LocalizedStringKey($0)).foregroundStyle(.secondary) }
                }
            } footer: {
                Text("These come with the rack too, but no exercise needs them, so there’s nothing to add.")
            }
        }
        .navigationTitle(rack.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") { add(additions) }
                    .disabled(additions.isEmpty)
            }
        }
    }

    @ViewBuilder
    private func row(_ item: RackSystem.Item) -> some View {
        if item.equipment.isSubset(of: owned) {
            label(item, symbol: "checkmark.circle", detail: Text("Already on your list"))
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
        } else {
            let isSelected = selected.contains(item.id)
            Button {
                if isSelected { selected.remove(item.id) } else { selected.insert(item.id) }
            } label: {
                label(item, symbol: isSelected ? "checkmark.circle.fill" : "circle", detail: detail(item))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }

    private func label(_ item: RackSystem.Item, symbol: String, detail: Text?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                Text(LocalizedStringKey(item.name))
                detail?.font(DesignTokens.TypeStyle.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: symbol)
                .foregroundStyle(symbol == "checkmark.circle.fill" ? AnyShapeStyle(DesignTokens.accent) : AnyShapeStyle(.secondary))
                .accessibilityHidden(true)
        }
    }

    /// Names what one part adds when it covers several entries, like a bench with leg stations.
    private func detail(_ item: RackSystem.Item) -> Text? {
        guard item.equipment.count > 1 else { return nil }
        let names = item.equipment.map { String(localized: String.LocalizationValue($0.displayName)) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return Text(verbatim: names.formatted(.list(type: .and)))
    }

    private func newExerciseCount(adding additions: Set<Equipment>) -> Int {
        let library = ExerciseLibrary.bundled
        return library.available(with: owned.union(additions)).count - library.available(with: owned).count
    }
}
