import Foundation
import HealthKit

/// Runs an HKWorkoutSession while a workout is open: live heart rate, keeps the app on screen,
/// and saves the workout to Apple Health at the end (with active energy and heart rate).
@MainActor
final class WatchHealthSession: NSObject, ObservableObject {
    @Published private(set) var heartRate: Double?
    @Published private(set) var heartRateSample: HeartRateSample?
    @Published private(set) var averageHeartRate: Double?
    /// Meters walked or run in this workout.
    @Published private(set) var distance: Double = 0
    @Published private(set) var activeCalories: Double = 0
    /// Why the workout session couldn't start (for example, Health access was denied).
    @Published private(set) var startError: String?

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?

    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)]
        let read: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned),
                                       HKQuantityType(.distanceWalkingRunning)]
        try? await store.requestAuthorization(toShare: share, read: read)
    }

    func start(kind: SessionKind?, at date: Date) async {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = Self.activityType(for: kind)
        configuration.locationType = kind == .cardio || kind == .easy ? .outdoor : .indoor
        await start(configuration: configuration, at: date)
    }

    func start(configuration: HKWorkoutConfiguration, at date: Date) async {
        await requestAuthorization()
        guard !Task.isCancelled else { return }
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
            builder.delegate = self
            self.session = session
            self.builder = builder
            session.startActivity(with: date)
            try await builder.beginCollection(at: date)
            startError = nil
        } catch {
            session?.end()
            builder?.discardWorkout()
            session = nil
            builder = nil   // the workout still runs, just without heart rate or a Health save
            startError = error.localizedDescription
        }
    }

    func pause() { session?.pause() }
    func resume() { session?.resume() }

    func startMirroringHeartRate() async -> Bool {
        guard let session else { return false }
        do {
            try await session.startMirroringToCompanionDevice()
            return self.session === session
        } catch {
            return false
        }
    }

    func sendMirroredHeartRate(_ sample: HeartRateSample) async -> Bool {
        guard let session, let data = try? JSONEncoder().encode(sample) else { return false }
        do {
            try await session.sendToRemoteWorkoutSession(data: data)
            return true
        } catch {
            return false
        }
    }

    /// Ends the session. `save` false discards it (nothing was done).
    func end(at date: Date, save: Bool) async {
        guard let session, let builder else { return }
        self.session = nil
        self.builder = nil
        heartRate = nil
        heartRateSample = nil
        session.end()
        do {
            try await builder.endCollection(at: date)
            if save { _ = try await builder.finishWorkout() } else { builder.discardWorkout() }
        } catch {
            builder.discardWorkout()
        }
    }

    /// Resets the numbers for a new workout.
    func reset() {
        heartRate = nil
        heartRateSample = nil
        averageHeartRate = nil
        distance = 0
        activeCalories = 0
    }

    static func activityType(for kind: SessionKind?) -> HKWorkoutActivityType {
        switch kind {
        case .strengthA, .strengthB: return .traditionalStrengthTraining
        case .cardio: return .running
        case .easy: return .walking
        case .hiit: return .highIntensityIntervalTraining
        case .zoneTwo: return .mixedCardio
        case .benchmark, .none: return .functionalStrengthTraining
        }
    }
}

extension WatchHealthSession: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let bpmUnit = HKUnit.count().unitDivided(by: .minute())
        let heart = HKQuantityType(.heartRate)
        let distanceType = HKQuantityType(.distanceWalkingRunning)
        let energy = HKQuantityType(.activeEnergyBurned)

        let heartStats = collectedTypes.contains(heart) ? workoutBuilder.statistics(for: heart) : nil
        let bpm = heartStats?.mostRecentQuantity()?.doubleValue(for: bpmUnit)
        let sampleDate = heartStats?.mostRecentQuantityDateInterval()?.end ?? Date()
        let average = heartStats?.averageQuantity()?.doubleValue(for: bpmUnit)
        let meters = collectedTypes.contains(distanceType)
            ? workoutBuilder.statistics(for: distanceType)?.sumQuantity()?.doubleValue(for: .meter()) : nil
        let calories = collectedTypes.contains(energy)
            ? workoutBuilder.statistics(for: energy)?.sumQuantity()?.doubleValue(for: .kilocalorie()) : nil

        Task { @MainActor in
            guard self.builder === workoutBuilder else { return }
            if let bpm {
                self.heartRate = bpm
                self.heartRateSample = HeartRateSample(date: sampleDate, bpm: bpm)
            }
            if let average { self.averageHeartRate = average }
            if let meters { self.distance = meters }
            if let calories { self.activeCalories = calories }
        }
    }
}
