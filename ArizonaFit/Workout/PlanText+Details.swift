import Foundation

extension PlanText {
    /// "20–25 lb · 60 s rest": the weight and rest of an exercise, or nil when it has neither.
    /// In a superset the rest comes after the whole round, so the superset's heading shows it instead.
    static func load(_ block: PlannedBlock, units: UnitSystem) -> String? {
        var parts: [String] = []
        let weights = block.sets.compactMap(\.weight)
        if let low = weights.min(), let high = weights.max() {
            let range = low == high ? SetInputs.number(low) : "\(SetInputs.number(low))–\(SetInputs.number(high))"
            parts.append("\(range) \(units.weightUnit)")
        }
        if block.supersetGroup == nil, let rest = rest(after: block) {
            parts.append(String(localized: "\(rest) s rest"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "6 rounds · 90 s rest" for the superset containing `index`, or nil when that exercise isn't in one.
    static func superset(in plan: WorkoutPlan, containing index: Int) -> String? {
        guard plan.blocks.indices.contains(index), plan.blocks[index].supersetGroup != nil else { return nil }
        let blocks = plan.blocks[plan.blockRange(containing: index)]
        let rest = blocks.last.flatMap(rest(after:)) ?? 0
        if blocks.contains(where: { $0.unlimitedRounds == true }) {
            return String(localized: "Unlimited rounds · \(rest) s rest")
        }
        let rounds = blocks.map(\.sets.count).max() ?? 0
        return String(localized: "\(rounds) rounds · \(rest) s rest")
    }

    /// The workout's very last set has no rest, so this reads the first one that does.
    private static func rest(after block: PlannedBlock) -> Int? {
        block.sets.first { $0.recovery.kind == .rest && $0.recovery.seconds > 0 }?.recovery.seconds
    }
}
