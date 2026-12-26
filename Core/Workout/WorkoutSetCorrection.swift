import Foundation

struct WorkoutSetCorrection: Codable, Hashable, Sendable {
    let date: Date
    private let revision: UUID

    init(date: Date) {
        self.date = date
        revision = UUID()
    }

    func isNewer(than other: Self?) -> Bool {
        guard let other else { return true }
        return date == other.date ? revision.uuidString > other.revision.uuidString : date > other.date
    }
}

extension LoggedSet {
    var canCorrectReps: Bool {
        guard !skipped else { return false }
        switch target {
        case .reps, .maxReps, .repsInTime: return true
        case .duration, .maxDuration: return result?.reps != nil
        }
    }

    var canCorrectWeight: Bool {
        !skipped && (result?.weight != nil || ExerciseLibrary.bundled.exercise(id: exerciseID)?.isWeighted == true)
    }
}

extension CompletedWorkout {
    mutating func correctSet(at index: Int, reps: Int?, weight: Double?, units: UnitSystem, now: Date) -> Bool {
        guard kind != .benchmark, log.indices.contains(index), !log[index].skipped,
              reps.map((0...1000).contains) ?? true,
              weight.map({ $0.isFinite && (0...1000).contains($0) }) ?? true else { return false }
        let set = log[index]
        let repsChanged = reps != set.result?.reps
        let weightChanged = weight != set.result?.weight
        guard (!repsChanged || set.canCorrectReps), (!weightChanged || set.canCorrectWeight) else { return false }
        guard repsChanged || weightChanged else { return true }

        let lastEdit = [set.repsCorrection?.date, set.weightCorrection?.date].compactMap { $0 }.max()
        let correction = WorkoutSetCorrection(date: max(now, lastEdit?.addingTimeInterval(0.001) ?? now))
        var corrected = set
        var result = set.result ?? SetResult()
        if repsChanged {
            result.reps = reps
            corrected.repsCorrection = correction
        }
        if weightChanged {
            result.weight = weight
            corrected.weightCorrection = correction
            if replay?.units == nil, loggedWeightUnits == nil { loggedWeightUnits = units }
        }
        corrected.result = result
        applyCorrection(corrected, at: index, repsChanged: repsChanged, weightChanged: weightChanged)
        recalculateVolume()
        return true
    }

    mutating func mergeSetCorrections(from peer: CompletedWorkout?) {
        guard let peer else { return }
        var changed = false
        for index in log.indices where peer.log.indices.contains(index) {
            let local = log[index]
            let remote = peer.log[index]
            guard !local.skipped, !remote.skipped, local.position == remote.position,
                  local.exerciseID == remote.exerciseID, local.startedAt == remote.startedAt else { continue }
            let repsChanged = remote.repsCorrection?.isNewer(than: local.repsCorrection) == true
            let weightChanged = remote.weightCorrection?.isNewer(than: local.weightCorrection) == true
            guard repsChanged || weightChanged else { continue }
            var corrected = local
            var result = local.result ?? SetResult()
            if repsChanged {
                result.reps = remote.result?.reps
                corrected.repsCorrection = remote.repsCorrection
            }
            if weightChanged {
                result.weight = remote.result?.weight
                corrected.weightCorrection = remote.weightCorrection
                if replay?.units == nil, loggedWeightUnits == nil { loggedWeightUnits = peer.loggedWeightUnits }
            }
            corrected.result = result
            applyCorrection(corrected, at: index, repsChanged: repsChanged, weightChanged: weightChanged)
            changed = true
        }
        if changed { recalculateVolume() }
    }

    private mutating func applyCorrection(_ set: LoggedSet, at index: Int, repsChanged: Bool, weightChanged: Bool) {
        log[index] = set
        if repsChanged {
            log[index].result?.repTimes = nil
            log[index].result?.repSpeeds = nil
        }
        replay?.applyCorrection(for: set, repsChanged: repsChanged, weightChanged: weightChanged)
        if let index = targetChanges?.firstIndex(where: { $0.id == set.position }) {
            if repsChanged { targetChanges?[index].reps = nil }
            if weightChanged { targetChanges?[index].weight = nil }
            if targetChanges?[index].reps == nil, targetChanges?[index].weight == nil {
                targetChanges?.remove(at: index)
            }
        }
    }

    private mutating func recalculateVolume() {
        summary.volume = log.reduce(into: 0) { total, set in
            guard !set.skipped, let reps = set.result?.reps, let weight = set.result?.weight else { return }
            total += Double(reps) * weight
        }
    }
}
