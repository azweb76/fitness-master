import Foundation

struct WorkoutLeadIn {
    static let seconds = 5
    private let end: ContinuousClock.Instant

    init(startedAt: ContinuousClock.Instant = .now) {
        end = startedAt.advanced(by: .seconds(Self.seconds))
    }

    func remaining(at now: ContinuousClock.Instant = .now) -> Int {
        guard now < end else { return 0 }
        let time = now.duration(to: end).components
        return min(Self.seconds, Int(time.seconds) + (time.attoseconds > 0 ? 1 : 0))
    }
}
