import AppIntents
import CoreSpotlight
import Foundation

/// A library exercise as Siri AI and Spotlight see it.
struct ExerciseEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Exercise"
    static let defaultQuery = ExerciseQuery()

    let id: String
    let name: String
    let symbol: String

    @Property(title: "Set measurement", description: "How each set is measured, either repetitions or seconds.")
    private(set) var setMeasurement: String

    init(_ exercise: Exercise) {
        id = exercise.id
        name = exercise.name
        symbol = exercise.symbol
        setMeasurement = exercise.metric == .duration ? "seconds" : "repetitions"
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: symbol))
    }

    static var all: [ExerciseEntity] { ExerciseLibrary.bundled.exercises.map(ExerciseEntity.init) }
}

private extension EntityProperty where Value == String {
    // Keep the same Spotlight entity on older iOS versions, where properties only support titles.
    convenience init(title: LocalizedStringResource, description: LocalizedStringResource) {
        #if compiler(>=6.4.4)
        if #available(iOS 27.3, *) {
            self.init(title: title, description: description, authenticationPolicy: nil)
            return
        }
        #endif
        self.init(title: title)
    }
}

struct ExerciseQuery: EntityStringQuery {
    func entities(for identifiers: [ExerciseEntity.ID]) async throws -> [ExerciseEntity] {
        identifiers.compactMap { ExerciseLibrary.bundled.exercise(id: $0) }.map(ExerciseEntity.init)
    }

    func entities(matching string: String) async throws -> [ExerciseEntity] {
        ExerciseMatcher.matches(string).map(ExerciseEntity.init)
    }

    func suggestedEntities() async throws -> [ExerciseEntity] {
        ExerciseEntity.all
    }
}

/// On iOS 18+, exercises go into the Spotlight semantic index so Siri can match them by meaning.
@available(iOS 18.0, *)
extension ExerciseEntity: IndexedEntity {}

enum SiriIndexing {
    static func indexExercises() async {
        if #available(iOS 18.0, *) {
            try? await CSSearchableIndex.default().indexAppEntities(ExerciseEntity.all)
        }
    }
}
