import Foundation
import Combine
import HealthKit

/// Thin HealthKit wrapper: reads steps and resting heart rate, writes finished workouts.
/// Everything is optional — the app works the same with Health off.
@MainActor
final class HealthService: ObservableObject {
    @Published private(set) var stepsToday: Int?
    @Published private(set) var restingHeartRate: Int?
    @Published private(set) var hasRequestedAccess: Bool

    let isAvailable = HKHealthStore.isHealthDataAvailable()

    private let store = HKHealthStore()
    private let defaults: UserDefaults
    private static let requestedKey = "healthAccessRequested"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.hasRequestedAccess = defaults.bool(forKey: Self.requestedKey)
    }

    private var readTypes: Set<HKObjectType> {
        [
            HKObjectType.workoutType(),
            HKQuantityType(.stepCount),
            HKQuantityType(.heartRate),
            HKQuantityType(.restingHeartRate),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.vo2Max),
        ]
    }

    private var shareTypes: Set<HKSampleType> {
        [HKObjectType.workoutType()]
    }

    /// Shows the system Health sheet (only the first time iOS asks).
    func requestAccess() async {
        guard isAvailable else { return }
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
        } catch {
            // Denied or unavailable: keep going without Health.
        }
        hasRequestedAccess = true
        defaults.set(true, forKey: Self.requestedKey)
        await refresh()
    }

    func refresh() async {
        guard isAvailable, hasRequestedAccess else { return }
        stepsToday = await stepCountToday().map { Int($0.rounded()) }
        restingHeartRate = await latestRestingHeartRate().map { Int($0.rounded()) }
    }

    /// Saves a finished workout to Health. Write access can be off; failures are ignored.
    func save(_ workout: CompletedWorkout) async {
        guard isAvailable, hasRequestedAccess,
              store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else { return }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = Self.activityType(for: workout.kind)
        configuration.locationType = workout.kind == .cardio || workout.kind == .easy ? .outdoor : .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: workout.summary.startedAt)
            try await builder.endCollection(at: workout.summary.endedAt)
            _ = try await builder.finishWorkout()
        } catch {
            builder.discardWorkout()
        }
    }

    static func activityType(for kind: SessionKind?) -> HKWorkoutActivityType {
        switch kind {
        case .strengthA, .strengthB: return .traditionalStrengthTraining
        case .cardio: return .running
        case .easy: return .walking
        case .benchmark, .none: return .functionalStrengthTraining
        }
    }

    private func stepCountToday() async -> Double? {
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let predicate = HKSamplePredicate.quantitySample(
            type: HKQuantityType(.stepCount),
            predicate: HKQuery.predicateForSamples(withStart: start, end: now))
        let descriptor = HKStatisticsQueryDescriptor(predicate: predicate, options: .cumulativeSum)
        do {
            return try await descriptor.result(for: store)?.sumQuantity()?.doubleValue(for: .count())
        } catch {
            return nil
        }
    }

    private func latestRestingHeartRate() async -> Double? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.restingHeartRate))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1)
        do {
            let unit = HKUnit.count().unitDivided(by: .minute())
            return try await descriptor.result(for: store).first?.quantity.doubleValue(for: unit)
        } catch {
            return nil
        }
    }
}
