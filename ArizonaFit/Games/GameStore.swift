import Foundation
import Combine

/// One person's game results and settings. They stay on this device, next to their training file.
@MainActor
final class GameStore: ObservableObject {
    @Published private(set) var book: GameBook
    @Published private(set) var saveError: String?
    private let file: JSONFileStore<GameBook>
    /// An unreadable file is left alone instead of being replaced by an empty one.
    private let canSave: Bool

    init(file: JSONFileStore<GameBook>) {
        self.file = file
        do {
            book = try file.load() ?? GameBook()
            canSave = true
        } catch {
            book = GameBook()
            canSave = false
            saveError = error.localizedDescription
        }
    }

    convenience init(member: HouseholdMember) { self.init(file: Self.file(for: member)) }

    nonisolated static func file(for member: HouseholdMember) -> JSONFileStore<GameBook> {
        .applicationSupport(named: member.isPrimary ? "games.json" : "games-\(member.id.uuidString).json")
    }

    /// Keeps a finished game's result. Returns true for a new best.
    func record(_ game: any PowerGame) -> Bool {
        var isBest = false
        update { isBest = $0.record(game, at: Date()) }
        return isBest
    }

    func update(_ change: (inout GameBook) -> Void) {
        var copy = book
        change(&copy)
        guard copy != book else { return }
        book = copy
        guard canSave else { return }
        do {
            try file.save(copy)
            saveError = nil
        } catch { saveError = error.localizedDescription }
    }
}
