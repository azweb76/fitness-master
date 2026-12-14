import Foundation

/// One person using the app on this device. The primary person owns the device's Apple Health,
/// Apple Watch and iCloud; everyone else's training lives only in the app.
struct HouseholdMember: Codable, Hashable, Identifiable, Sendable {
    var id: UUID = UUID()
    var name: String
    var isPrimary: Bool = false
}

/// The people on this device and who is training now. Each person has their own training file.
struct Household: Codable, Hashable, Sendable {
    static let maxMembers = 6

    private(set) var members: [HouseholdMember]
    private(set) var activeID: UUID

    init(primaryName: String = "Me") {
        let me = HouseholdMember(name: primaryName, isPrimary: true)
        members = [me]
        activeID = me.id
    }

    var primary: HouseholdMember { members.first(where: \.isPrimary) ?? members[0] }
    var active: HouseholdMember { members.first { $0.id == activeID } ?? primary }
    var canAdd: Bool { members.count < Self.maxMembers }

    func member(id: UUID) -> HouseholdMember? { members.first { $0.id == id } }

    @discardableResult
    mutating func add(name: String) -> HouseholdMember? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canAdd, !trimmed.isEmpty else { return nil }
        let member = HouseholdMember(name: trimmed)
        members.append(member)
        return member
    }

    mutating func rename(id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = members.firstIndex(where: { $0.id == id }) else { return }
        members[index].name = trimmed
    }

    /// Removes someone (never the primary person). If they were active, the primary person becomes active.
    @discardableResult
    mutating func remove(id: UUID) -> HouseholdMember? {
        guard let index = members.firstIndex(where: { $0.id == id }), !members[index].isPrimary else { return nil }
        let removed = members.remove(at: index)
        if activeID == id { activeID = primary.id }
        return removed
    }

    mutating func activate(id: UUID) {
        guard member(id: id) != nil else { return }
        activeID = id
    }

    /// The primary person keeps the original file, so existing data stays theirs.
    static func fileName(for member: HouseholdMember) -> String {
        member.isPrimary ? "training.json" : "training-\(member.id.uuidString).json"
    }

    static let file = JSONFileStore<Household>.applicationSupport(named: "household.json")

    static func load(from file: JSONFileStore<Household> = Household.file) -> Household {
        (try? file.load()) ?? Household()
    }
}
