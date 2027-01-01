import Foundation

/// How a duration moves when + or − is tapped, and the quick picks offered beside it.
/// Values are in the picker's own unit (seconds or minutes). A value off the grid, such as an older saved 0:07,
/// is kept as it is until it is changed; a tap then moves it to the nearest step in that direction.
struct DurationSteps: Equatable, Sendable {
    struct Tier: Equatable, Sendable {
        /// The tier covers values below this one.
        let below: Int
        let step: Int
    }

    enum Grid: Equatable, Sendable {
        /// Finer steps for short times, coarser for long ones.
        case tiers([Tier])
        /// Only these values, in order.
        case values([Int])
    }

    let range: ClosedRange<Int>
    let grid: Grid
    let quickPicks: [Int]

    /// The value one tap of + gives, or nil when it can't go higher.
    func increased(from value: Int) -> Int? {
        let next: Int?
        switch grid {
        case .tiers(let tiers):
            let step = Self.step(for: value, in: tiers)
            next = (value / step + 1) * step
        case .values(let values):
            next = values.first { $0 > value }
        }
        guard let next else { return nil }
        let clamped = min(max(next, range.lowerBound), range.upperBound)
        return clamped > value ? clamped : nil
    }

    /// The value one tap of − gives, or nil when it can't go lower.
    func decreased(from value: Int) -> Int? {
        let next: Int?
        switch grid {
        case .tiers(let tiers):
            let step = Self.step(for: value - 1, in: tiers)
            next = ((value - 1) / step) * step
        case .values(let values):
            next = values.last { $0 < value }
        }
        guard let next else { return nil }
        let clamped = max(min(next, range.upperBound), range.lowerBound)
        return clamped < value ? clamped : nil
    }

    private static func step(for value: Int, in tiers: [Tier]) -> Int {
        max(1, (tiers.first { value < $0.below } ?? tiers.last)?.step ?? 1)
    }
}

extension DurationSteps {
    /// An exercise done for time, in seconds: 5 s steps under a minute, 15 s to 5 minutes, 30 s to 15, then minutes.
    static let exerciseTime = DurationSteps(
        range: CustomItem.customDurationRange.lowerBound...CustomItem.secondsRange.upperBound,
        grid: .tiers([Tier(below: 60, step: 5), Tier(below: 300, step: 15), Tier(below: 900, step: 30),
                      Tier(below: .max, step: 60)]),
        quickPicks: [20, 30, 45, 60, 120, 300])

    /// Rest between sets or rounds, in seconds, in the 15 s steps the steppers used.
    static let rest = DurationSteps(range: CustomItem.restRange, grid: .tiers([Tier(below: .max, step: 15)]),
                                    quickPicks: [30, 60, 90, 120, 180])

    /// How long to make a workout, in minutes.
    static let workoutLength = DurationSteps(range: 1...Int.max, grid: .values(WorkoutDurationAdapter.minutes),
                                             quickPicks: WorkoutDurationAdapter.minutes)
}
