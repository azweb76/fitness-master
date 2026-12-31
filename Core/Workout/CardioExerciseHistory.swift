import Foundation

struct CardioExerciseHistory {
    let activeSeconds: TimeInterval
    let heartRate: HeartRateStats?
    let heartRateByInterval: [[HeartRateSample]]
    let zoneSeconds: [Int: Double]
    let distanceIntervals: [CardioDistanceInterval]
    let distanceMeters: Double?
    let powerSamples: [EchoPowerSample]
    let averageWatts: Double?
    let peakWatts: Int?
    let machineSummary: FitnessMachineSummary?
    let equipmentSamples: [EchoEquipmentSample]
    let scoreSamples: [CardioDistanceScore.Sample]
    let score: Double?
    let scoreIsEstimate: Bool

    var zoneTwoSeconds: TimeInterval? { zoneSeconds.isEmpty ? nil : (zoneSeconds[2] ?? 0) }

    static func summarize(workout: CompletedWorkout, healthSamples: [HeartRateSample],
                          maxHeartRate: Double?, companionDistance: Double? = nil) -> [String: Self] {
        let sets = workout.log.filter { set in
            !set.skipped && set.endedAt > set.startedAt
                && (workout.kind != nil || workout.replay != nil || set.result?.durationSeconds != nil)
                && ExerciseLibrary.bundled.exercise(id: set.exerciseID)?.kind == .cardio
        }
        guard !sets.isEmpty else { return [:] }
        let pauses = (workout.pauses ?? []).sorted { $0.start < $1.start }
        let maximum = workout.maxHeartRate ?? maxHeartRate
        // The same reading can be in both the workout trace and Apple Health.
        var readings: [Date: HeartRateSample] = [:]
        let savedHeartRates = (workout.echoTrace?.heartRate ?? []) + (workout.cardioDistance ?? []).compactMap(\.heartRate)
        for sample in healthSamples + savedHeartRates where HeartRateStats.plausible.contains(sample.bpm) {
            if !pauses.contains(where: { $0.start <= sample.date && sample.date < $0.end }) {
                readings[sample.date] = sample
            }
        }
        let heartRates = readings.values.sorted { $0.date < $1.date }
        let power = (workout.echoTrace?.power ?? []).filter { $0.watts >= 0 }.sorted { $0.date < $1.date }
        let distanceByPosition = Dictionary(grouping: workout.cardioDistance ?? [], by: \.position)
        let equipmentByPosition = Dictionary(grouping: workout.echoTrace?.equipment ?? [], by: \.position)
        let exerciseIDs = Set(sets.map(\.exerciseID))
        let singleExercise = Set(workout.log.filter { !$0.skipped }.map(\.exerciseID)).count == 1

        return Dictionary(grouping: sets, by: \.exerciseID).mapValues { exerciseSets in
            let efforts = exerciseSets.map { (set: $0, intervals: workIntervals(for: $0, pauses: pauses)) }
            let heartRateByInterval = efforts.flatMap(\.intervals).map { interval in
                heartRates.filter { interval.contains($0.date) }
            }
            var zoneSeconds: [Int: Double] = [:]
            if let maximum, maximum.isFinite, maximum > 0 {
                for samples in heartRateByInterval where samples.count >= 2 {
                    zoneSeconds.merge(HeartRateAnalysis.timeInZones(samples, maxHeartRate: maximum), uniquingKeysWith: +)
                }
            }

            let exerciseID = exerciseSets[0].exerciseID
            let equipmentSamples = exerciseSets.flatMap { set in
                (equipmentByPosition[set.position] ?? []).filter { $0.date < set.endedAt }
            }.sorted { $0.date < $1.date }
            let exercisePower = power.filter { sample in
                efforts.contains { effort in
                    if let position = sample.position {
                        return position == effort.set.position && sample.date < effort.set.endedAt
                    }
                    return (exerciseID == sample.machine.exerciseID || exerciseID == sample.machine.genericExerciseID)
                        && effort.intervals.contains { $0.contains(sample.date) }
                }
            }
            let averageWatts = exercisePower.isEmpty ? nil
                : exercisePower.reduce(0.0) { $0 + Double($1.watts) } / Double(exercisePower.count)
            let activeSeconds = exerciseSets.reduce(0) { $0 + $1.endedAt.timeIntervalSince($1.startedAt) }
            let heartRate = HeartRateStats(samples: heartRateByInterval.flatMap { $0 })
            let recordedDistance = exerciseSets.flatMap { set in
                (distanceByPosition[set.position] ?? []).filter { $0.end <= set.endedAt }
            }
            let distance = recordedDistance.isEmpty && OutdoorCardio.outdoorIDs.contains(exerciseID)
                ? routeDistance(workout.route, efforts: efforts) : recordedDistance
            let machineSummary = Self.machineSummary(workout: workout, exerciseID: exerciseID, exerciseIDs: exerciseIDs)
            let routeMeters = OutdoorCardio.outdoorIDs.contains(exerciseID) && exerciseIDs.intersection(OutdoorCardio.outdoorIDs).count == 1
                ? workout.route?.distanceMeters : nil
            let totalMeters = machineSummary?.distanceMeters.map(Double.init) ?? routeMeters ?? (singleExercise ? companionDistance : nil)
            let pairedMeters = distance.reduce(0) { $0 + $1.meters }
            let distanceMeters = totalMeters.flatMap { $0 > 0 ? $0 : nil } ?? (pairedMeters > 0 ? pairedMeters : nil)
            let (scoreSamples, pairedScore) = CardioDistanceScore.timeline(distance: distance, heartRates: heartRates)
            let estimate: Double?
            if pairedScore == nil, let bpm = heartRate?.average ?? (singleExercise ? workout.heartRate?.average : nil) {
                if distance.isEmpty, let meters = distanceMeters {
                    estimate = CardioDistanceScore.value(bpm: bpm, seconds: activeSeconds, meters: meters)
                } else {
                    estimate = CardioDistanceScore.value(bpm: bpm, seconds: distance.reduce(0) { $0 + $1.seconds },
                                                        meters: pairedMeters)
                }
            } else {
                estimate = nil
            }

            return Self(activeSeconds: activeSeconds, heartRate: heartRate ?? (singleExercise ? workout.heartRate : nil),
                        heartRateByInterval: heartRateByInterval,
                        zoneSeconds: zoneSeconds.isEmpty && singleExercise ? (workout.heartRateSummary?.zoneSeconds ?? [:]) : zoneSeconds,
                        distanceIntervals: distance, distanceMeters: distanceMeters, powerSamples: exercisePower,
                        averageWatts: averageWatts, peakWatts: machineSummary?.peakPowerWatts ?? exercisePower.map(\.watts).max(),
                        machineSummary: machineSummary, equipmentSamples: equipmentSamples,
                        scoreSamples: scoreSamples, score: pairedScore ?? estimate, scoreIsEstimate: estimate != nil)
        }
    }

    private static func routeDistance(_ route: RouteTrack?, efforts: [(set: LoggedSet, intervals: [Range<Date>])])
        -> [CardioDistanceInterval] {
        guard let points = route?.points else { return [] }
        return zip(points, points.dropFirst()).compactMap { start, end in
            let elapsed = end.timestamp.timeIntervalSince(start.timestamp)
            guard start.segment == end.segment, elapsed > 0, elapsed <= 15,
                  let effort = efforts.first(where: { effort in
                      effort.intervals.contains { $0.contains(start.timestamp) && end.timestamp <= $0.upperBound }
                  }) else { return nil }
            return .init(start: start.timestamp, end: end.timestamp, meters: RouteTrack.meters(from: start, to: end),
                         position: effort.set.position, heartRate: nil)
        }
    }

    private static func machineSummary(workout: CompletedWorkout, exerciseID: String, exerciseIDs: Set<String>) -> FitnessMachineSummary? {
        if let machine = RogueEchoMachine.allCases.first(where: { $0.exerciseID == exerciseID || $0.genericExerciseID == exerciseID }),
           !(exerciseIDs.contains(machine.exerciseID) && exerciseIDs.contains(machine.genericExerciseID)) {
            return machine == .bike ? workout.indoorBikeSummary : workout.rogueMachineSummaries?[machine]
        }
        // A ride on a smart trainer. With an air bike in the same workout, the numbers are the air bike's.
        if exerciseID == WorkoutEngine.rideExerciseID,
           exerciseIDs.isDisjoint(with: [RogueEchoMachine.bike.exerciseID, RogueEchoMachine.bike.genericExerciseID]) {
            return workout.indoorBikeSummary
        }
        return nil
    }

    private static func workIntervals(for set: LoggedSet, pauses: [DateInterval]) -> [Range<Date>] {
        // The engine advances the logged start by the paused time. Recover the real work intervals.
        var start = set.startedAt
        var end = set.endedAt
        var intervals: [Range<Date>] = []
        for pause in pauses.reversed() where pause.end <= end && pause.end > start {
            if pause.end < end { intervals.append(pause.end..<end) }
            end = pause.start
            start -= pause.duration
        }
        if start < end { intervals.append(start..<end) }
        return intervals.reversed()
    }
}
