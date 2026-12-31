import Foundation
import Combine

/// Owns the household list and saves it. AppModel switches the training store when the active person changes.
@MainActor
final class HouseholdStore: ObservableObject {
    @Published private(set) var household: Household
    @Published var saveError: String?
    private let file: JSONFileStore<Household>

    init(file: JSONFileStore<Household> = Household.file, onCreate: (Household) -> Void = { _ in }) {
        self.file = file
        self.household = Household.load(from: file, onCreate: onCreate)
    }

    var members: [HouseholdMember] { household.members }
    var active: HouseholdMember { household.active }
    var hasOthers: Bool { household.members.count > 1 }

    @discardableResult
    func add(name: String) -> HouseholdMember? {
        var copy = household
        let member = copy.add(name: name)
        guard let member, save(copy) else { return nil }
        return member
    }

    func rename(_ member: HouseholdMember, to name: String) {
        var copy = household
        copy.rename(id: member.id, to: name)
        save(copy)
    }

    /// Removes the person and erases their training.
    func remove(_ member: HouseholdMember) -> Bool {
        var copy = household
        guard let removed = copy.remove(id: member.id) else { return false }
        let trainingFile = trainingFile(for: removed)
        do {
            try trainingFile.clearAuxiliaryFiles()
            try trainingFile.delete()
            try GameStore.file(for: removed).delete()
            return save(copy)
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    func trainingFile(for member: HouseholdMember) -> JSONFileStore<TrainingData> {
        JSONFileStore(url: file.url.deletingLastPathComponent().appendingPathComponent(Household.fileName(for: member)))
    }

    @discardableResult
    func activate(_ member: HouseholdMember) -> Bool {
        var copy = household
        copy.activate(id: member.id)
        guard copy.active.id == member.id else { return false }
        return save(copy)
    }

    @discardableResult
    private func save(_ value: Household) -> Bool {
        do {
            // Refuse to replace a damaged household index with the fallback profile.
            _ = try file.load()
            try file.save(value)
            household = value
            saveError = nil
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }
}
