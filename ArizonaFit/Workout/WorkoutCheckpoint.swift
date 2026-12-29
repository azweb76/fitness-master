import Foundation

/// Local recovery data kept separately from training history and iCloud.
struct WorkoutCheckpoint: Codable, Equatable {
    static let currentVersion = 1

    enum Profile: Codable, Equatable {
        case owner
        case member(UUID)

        init(_ member: HouseholdMember) {
            self = member.isPrimary ? .owner : .member(member.id)
        }
    }

    var version = WorkoutCheckpoint.currentVersion
    let profile: Profile
    let request: ActiveWorkoutRequest
    var engine: WorkoutEngine
    let savedAt: Date
    var heartRate: [HeartRateSample] = []
    var route: RouteTrack?
    var routeWeather: RouteWeather?
    var maxHeartRate: Double?
    var units: UnitSystem?

    var completedSets: Int { engine.log.count(where: { !$0.skipped }) }

    /// Freeze the timer at the last write. A workout already paused keeps its original pause.
    func pausedEngine() -> WorkoutEngine {
        var recovered = engine
        recovered.pause(at: savedAt)
        return recovered
    }

    func completedWorkout() -> CompletedWorkout? {
        guard let summary = engine.summary, summary.completedSets > 0 else { return nil }
        let shortened = request.durationSelection?.reason.isShortened == true
        let duration = request.durationSelection?.record(for: engine, prescription: request.plan)
        let challenge = !shortened && summary.skippedSets == 0 && !summary.endedEarly ? request.challengeDay : nil
        let changes = WorkoutTargetChange.changes(in: engine)
        func recordedDuringWorkout(_ date: Date) -> Bool {
            date >= summary.startedAt && date <= summary.endedAt
                && !engine.completedPauses.contains { pause in date > pause.start && date < pause.end }
        }
        let power = (engine.echoPowerSamples ?? []).filter { recordedDuringWorkout($0.date) }
        let equipment = (engine.echoEquipmentSamples ?? []).filter { recordedDuringWorkout($0.date) }
        let echoTrace = power.isEmpty && equipment.isEmpty ? nil : EchoWorkoutTrace(power: power, heartRate: heartRate,
                                                                                    equipment: equipment.isEmpty ? nil : equipment)
        return CompletedWorkout(
            id: request.id, programSessionID: request.programSessionID, kind: request.kind,
            title: engine.plan.title, summary: summary, log: engine.log, challengeDay: challenge,
            heartRate: HeartRateStats(samples: heartRate),
            heartRateSummary: HeartRateSummary(samples: heartRate, maxHeartRate: maxHeartRate,
                                               setEnds: engine.log.filter { !$0.skipped }.map(\.endedAt)),
            route: route.flatMap { $0.isEmpty ? nil : $0 },
            routeWeather: route?.isEmpty == false ? routeWeather : nil,
            programCredit: request.programSessionID.map { _ in
                (request.programTargets ?? ProgramWorkoutTargets(plan: request.plan))
                    .credit(for: engine, timedPrescription: shortened ? request.plan : nil,
                            acceptedCappedPrescription: shortened && request.plan.interval?.capSeconds != nil &&
                                duration?.completion == .completed)
            },
            replay: WorkoutReplay(plan: engine.plan, log: engine.log, source: request.workoutSource, units: units),
            durationRecord: duration,
            targetChanges: changes.isEmpty ? nil : changes,
            targetSourceWorkoutID: changes.isEmpty ? nil : request.workoutSource?.customID ?? request.equipmentSource?.plan.id,
            indoorBikeSummary: engine.indoorBikeSummary,
            rogueMachineSummaries: engine.rogueMachineSummaries,
            echoTrace: echoTrace,
            pauses: engine.completedPauses.isEmpty ? nil : engine.completedPauses,
            maxHeartRate: maxHeartRate,
            cardioDistance: engine.cardioDistance)
    }

    func validate(for profile: Profile) throws {
        guard version == Self.currentVersion, self.profile == profile,
              let startedAt = engine.startedAt, savedAt >= startedAt,
              engine.pausedAt.map({ (startedAt...savedAt).contains($0) }) ?? true,
              route?.points.last.map({ (0..<Int.max).contains($0.segment) }) ?? true else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let positions = Set(engine.plan.setOrder)
        if let position = engine.currentPosition, !positions.contains(position) {
            throw CocoaError(.fileReadCorruptFile)
        }
        guard engine.log.allSatisfy({ positions.contains($0.position) }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if case .notStarted = engine.phase { throw CocoaError(.fileReadCorruptFile) }
    }
}

enum WorkoutRecoveryState: Equatable {
    case none
    case available(WorkoutCheckpoint)
    case unreadable
}

enum WorkoutSaveResult {
    case saved(Celebration?)
    case noSets
    case failed(String)
}
