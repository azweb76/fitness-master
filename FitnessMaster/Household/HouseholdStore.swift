import Foundation
import Combine

/// Owns the household list and saves it. AppModel switches the training store when the active person changes.
@MainActor
final class HouseholdStore: ObservableObject {
    @Published private(set) var household: Household
    private let file: JSONFileStore<Household>

    init(file: JSONFileStore<Household> = Household.file) {
        self.file = file
        self.household = Household.load(from: file)
    }

    var members: [HouseholdMember] { household.members }
    var active: HouseholdMember { household.active }
    var hasOthers: Bool { household.members.count > 1 }

    @discardableResult
    func add(name: String) -> HouseholdMember? {
        var copy = household
        let member = copy.add(name: name)
        if member != nil { save(copy) }
        return member
    }

    func rename(_ member: HouseholdMember, to name: String) {
        var copy = household
        copy.rename(id: member.id, to: name)
        save(copy)
    }

    /// Removes the person and erases their training.
    func remove(_ member: HouseholdMember) {
        var copy = household
        guard let removed = copy.remove(id: member.id) else { return }
        try? JSONFileStore<TrainingData>.applicationSupport(named: Household.fileName(for: removed)).delete()
        save(copy)
    }

    func activate(_ member: HouseholdMember) {
        var copy = household
        copy.activate(id: member.id)
        save(copy)
    }

    private func save(_ value: Household) {
        household = value
        try? file.save(value)
    }
}
