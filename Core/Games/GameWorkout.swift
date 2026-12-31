import Foundation

/// The workout behind a game: one continuous set on an Echo machine.
extension WorkoutEngine {
    /// This game ended at `date`, with the machine's own numbers. A paused game stopped when it was paused.
    /// Nil before the game starts.
    func endingGame(at date: Date, on machine: RogueEchoMachine, totals: FitnessMachineSummary?,
                    power: [EchoPowerSample]) -> WorkoutEngine? {
        guard startedAt != nil else { return nil }
        guard !isFinished else { return self }
        var game = self
        let end = pausedAt ?? date
        game.resume(at: end)
        game.completeSet(SetResult(), at: end)
        if let totals {
            if machine == .bike { game.indoorBikeSummary = totals }
            else { game.rogueMachineSummaries = [machine: totals] }
        }
        game.echoPowerSamples = power.isEmpty ? nil : power
        return game
    }

    /// Any game you rode, rowed or skied is a workout, however short.
    var isPlayedGame: Bool {
        guard let summary, summary.completedSets > 0, summary.activeSeconds > 0 else { return false }
        let totals = [indoorBikeSummary].compactMap { $0 } + (rogueMachineSummaries.map { Array($0.values) } ?? [])
        return totals.contains { ($0.distanceMeters ?? 0) > 0 || ($0.peakPowerWatts ?? 0) > 0 }
    }
}
