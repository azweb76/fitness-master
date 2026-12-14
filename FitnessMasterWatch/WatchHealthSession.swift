import Foundation
import HealthKit

/// Runs an HKWorkoutSession while a workout is open: live heart rate, keeps the app on screen,
/// and saves the workout to Apple Health at the end (with active energy and heart rate).
@MainActor
final class WatchHealthSession: NSObject, ObservableObject {
    @Published private(set) var heartRate: Double?

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?

    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)]
        let read: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
        try? await store.requestAuthorization(toShare: share, read: read)
    }

    func start(kind: SessionKind?, at date: Date) async {
        await requestAuthorization()
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = Self.activityType(for: kind)
        configuration.locationType = kind == .cardio || kind == .easy ? .outdoor : .indoor
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
            builder.delegate = self
            self.session = session
            self.builder = builder
            session.startActivity(with: date)
            try await builder.beginCollection(at: date)
        } catch {
            session = nil
            builder = nil   // the workout still runs, just without heart rate or a Health save
        }
    }

    func pause() { session?.pause() }
    func resume() { session?.resume() }

    /// Ends the session. `save` false discards it (nothing was done).
    func end(at date: Date, save: Bool) async {
        guard let session, let builder else { return }
        session.end()
        do {
            try await builder.endCollection(at: date)
            if save { _ = try await builder.finishWorkout() } else { builder.discardWorkout() }
        } catch {
            builder.discardWorkout()
        }
        self.session = nil
        self.builder = nil
        heartRate = nil
    }

    static func activityType(for kind: SessionKind?) -> HKWorkoutActivityType {
        switch kind {
        case .strengthA, .strengthB: return .traditionalStrengthTraining
        case .cardio: return .running
        case .easy: return .walking
        case .benchmark, .none: return .functionalStrengthTraining
        }
    }
}

extension WatchHealthSession: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let type = HKQuantityType(.heartRate)
        guard collectedTypes.contains(type),
              let quantity = workoutBuilder.statistics(for: type)?.mostRecentQuantity() else { return }
        let bpm = quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        Task { @MainActor in self.heartRate = bpm }
    }
}
