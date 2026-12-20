import Foundation

/// Voluntary notes about one saved workout. These never change its recorded activity.
struct WorkoutFeedback: Codable, Hashable, Sendable {
    enum Difficulty: String, Codable, CaseIterable, Identifiable, Sendable {
        case tooEasy, justRight, tooHard

        var id: String { rawValue }
        var title: String {
            switch self {
            case .tooEasy: String(localized: "Too easy")
            case .justRight: String(localized: "Just right")
            case .tooHard: String(localized: "Too hard")
            }
        }
    }

    static let maximumNoteLength = 500
    var difficulty: Difficulty?
    var exertion: Int?
    var discomfort: Set<SoreSpot> = []
    var notes: String?

    var isEmpty: Bool { difficulty == nil && exertion == nil && discomfort.isEmpty && notes == nil }
    var reportedHighEffort: Bool { difficulty == .tooHard || (exertion ?? 0) >= 9 }
    var reportedLowEffort: Bool { difficulty == .tooEasy && (exertion ?? 0) < 8 }

    var normalized: Self {
        var value = self
        value.exertion = exertion.flatMap { (1...10).contains($0) ? $0 : nil }
        if let notes {
            let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            value.notes = trimmed.isEmpty ? nil : String(trimmed.prefix(Self.maximumNoteLength))
        }
        return value
    }

    func reportedDiscomfort(for exercise: Exercise) -> Bool {
        !JointLoad.spots(for: exercise).isDisjoint(with: discomfort)
    }
}

/// A separately merged edit. Nil feedback is a deletion marker so an old device
/// cannot restore removed notes. Numeric timestamps retain subsecond order on disk.
struct WorkoutFeedbackEdit: Codable, Hashable, Sendable {
    let feedback: WorkoutFeedback?
    private let editedSeconds: TimeInterval
    let revision: UUID

    var editedAt: Date { Date(timeIntervalSince1970: editedSeconds) }

    init(feedback: WorkoutFeedback?, now: Date, after previous: Self? = nil, revision: UUID = UUID()) {
        self.feedback = feedback
        editedSeconds = max(now.timeIntervalSince1970, previous?.editedSeconds.nextUp ?? -.infinity)
        self.revision = revision
    }

    static func newest(_ lhs: Self, _ rhs: Self) -> Self {
        if lhs.editedSeconds != rhs.editedSeconds { return lhs.editedSeconds > rhs.editedSeconds ? lhs : rhs }
        if (lhs.feedback == nil) != (rhs.feedback == nil) { return lhs.feedback == nil ? lhs : rhs }
        return lhs.revision.uuidString >= rhs.revision.uuidString ? lhs : rhs
    }
}
