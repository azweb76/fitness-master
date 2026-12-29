import Foundation
import Combine
import HealthKit

/// Thin HealthKit wrapper: reads steps, resting heart rate and workouts from other apps
/// (Apple Workout app, Watch), and writes finished Arizona Fit workouts.
/// Everything is optional — the app works the same with Health off.
@MainActor
final class HealthService: ObservableObject {
    @Published private(set) var stepsToday: Int?
    @Published private(set) var restingHeartRate: Int?
    /// Workouts recorded by other apps in the last `externalWindowDays` days. Arizona Fit's own are excluded.
    @Published private(set) var externalWorkouts: [ExternalWorkout] = []
    /// From the Health profile's birthday, for heart-rate zones.
    @Published private(set) var age: Int?
    /// From the Health profile, for health age norms. Nil when not set or not shared.
    @Published private(set) var sex: HealthAge.Sex?
    @Published private(set) var hasRequestedAccess: Bool
    /// Max heart rate the person entered (from a test or their doctor); nil to estimate it from age.
    @Published var customMaxHeartRate: Int? {
        didSet { defaults.set(customMaxHeartRate ?? 0, forKey: Self.customMaxKey) }
    }

    /// Metrics the person chose to show in the app. HealthKit keeps read permission private.
    @Published private(set) var nutritionReads: Set<NutritionMetric>
    @Published private(set) var nutritionSnapshot: NutritionSnapshot?
    @Published private(set) var nutritionActionInProgress = false
    @Published private(set) var lastWaterEntry: HKQuantitySample?
    @Published var nutritionError: String?
    private var nutritionRefresh = 0

    let isAvailable = HKHealthStore.isHealthDataAvailable()

    let store = HKHealthStore()
    private let defaults: UserDefaults
    private static let requestedKey = "healthAccessRequested"
    private static let customMaxKey = "customMaxHeartRate"
    static let maxHeartRateRange = 120...220
    static let externalWindowDays = 365

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        nutritionReads = Set(NutritionMetric.allCases.filter {
            defaults.bool(forKey: Self.nutritionKey($0))
        })
        self.hasRequestedAccess = defaults.bool(forKey: Self.requestedKey)
        let storedMax = defaults.integer(forKey: Self.customMaxKey)
        self.customMaxHeartRate = Self.maxHeartRateRange.contains(storedMax) ? storedMax : nil
    }

    private var readTypes: Set<HKObjectType> {
        let base: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKQuantityType(.stepCount),
            HKQuantityType(.heartRate),
            HKQuantityType(.restingHeartRate),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.vo2Max),
            HKQuantityType(.activeEnergyBurned),
            HKCharacteristicType(.dateOfBirth),
            // Health age: norms differ by sex.
            HKCharacteristicType(.biologicalSex),
            // Insights: readiness, body composition.
            HKQuantityType(.heartRateVariabilitySDNN),
            HKCategoryType(.sleepAnalysis),
            HKQuantityType(.bodyMass),
            HKQuantityType(.bodyFatPercentage),
            HKQuantityType(.leanBodyMass),
            HKQuantityType(.waistCircumference),
        ]
        return base.union(Self.workoutMetricReadTypes)
    }

    private var shareTypes: Set<HKSampleType> {
        // Heart rate: live readings from a Bluetooth strap or the watch are saved with the workout.
        // Body measurements entered in the app are saved to Health too.
        [HKObjectType.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.bodyMass),
         HKQuantityType(.bodyFatPercentage), HKQuantityType(.waistCircumference)]
    }

    /// Asks again when an update added data types that Health hasn't asked about yet.
    /// Health shows its sheet only for the new types.
    func requestNewTypesIfNeeded() async {
        guard isAvailable, hasRequestedAccess else { return }
        do {
            let status = try await store.statusForAuthorizationRequest(toShare: shareTypes, read: readTypes)
            guard status == .shouldRequest else { return }
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
        } catch {
            DiagnosticLog.shared.record("health: new permissions: \(error.localizedDescription)")
        }
    }

    /// Heart-rate readings in a time window (any source: watch, strap, other apps), oldest first.
    func heartRateSamples(from start: Date, to end: Date) async -> [HeartRateSample] {
        guard isAvailable, hasRequestedAccess else { return [] }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.heartRate),
                                         predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [SortDescriptor(\.startDate)],
            limit: 2000)
        let unit = HKUnit.count().unitDivided(by: .minute())
        do {
            return try await descriptor.result(for: store).map {
                HeartRateSample(date: $0.startDate, bpm: $0.quantity.doubleValue(for: unit))
            }
        } catch {
            return []
        }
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
        externalWorkouts = await otherAppWorkouts()
        age = readAge()
        sex = readSex()
    }

    /// 220 minus age, from the Health birthday.
    var estimatedMaxHeartRate: Double? { age.map(HeartRateZones.maxHeartRate(age:)) }

    /// For heart-rate zones: the person's own number when they entered one, otherwise the estimate.
    var maxHeartRate: Double? { customMaxHeartRate.map(Double.init) ?? estimatedMaxHeartRate }

    private func readAge() -> Int? {
        guard let birthday = try? store.dateOfBirthComponents(),
              let date = Calendar.current.date(from: birthday) else { return nil }
        return Calendar.current.dateComponents([.year], from: date, to: Date()).year
    }

    private func readSex() -> HealthAge.Sex? {
        switch (try? store.biologicalSex())?.biologicalSex {
        case .female: return .female
        case .male: return .male
        default: return nil
        }
    }

    /// Saves a finished workout to Health. Write access can be off; failures are ignored.
    /// `heartRate`: live readings from the workout, saved with it when write access allows.
    func save(_ workout: CompletedWorkout, heartRate: [HeartRateSample] = [],
              pauses: [DateInterval] = []) async {
        guard isAvailable, hasRequestedAccess,
              store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else { return }
        let configuration = HKWorkoutConfiguration()
        let machine = Self.cardioMachineActivity(for: workout)
        configuration.activityType = machine ?? Self.activityType(for: workout.kind)
        // Outdoor when it had a walk, run, hike or ride outside (an indoor swap on a hot day is indoor).
        let outdoors = machine == nil && workout.log.contains { OutdoorCardio.outdoorIDs.contains($0.exerciseID) }
        configuration.locationType = outdoors ? .outdoor : .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: workout.summary.startedAt)
            if !pauses.isEmpty {
                // HealthKit needs paired events to exclude paused time from the workout duration.
                let events = pauses.flatMap { pause in
                    [HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: pause.start, duration: 0), metadata: nil),
                     HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: pause.end, duration: 0), metadata: nil)]
                }
                try await builder.addWorkoutEvents(events)
            }
            let heartType = HKQuantityType(.heartRate)
            if !heartRate.isEmpty, store.authorizationStatus(for: heartType) == .sharingAuthorized {
                let unit = HKUnit.count().unitDivided(by: .minute())
                let samples = heartRate.map {
                    HKQuantitySample(type: heartType, quantity: HKQuantity(unit: unit, doubleValue: $0.bpm),
                                     start: $0.date, end: $0.date)
                }
                try? await builder.addSamples(samples)
            }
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
        case .hiit: return .highIntensityIntervalTraining
        case .zoneTwo: return .mixedCardio
        case .benchmark, .none: return .functionalStrengthTraining
        }
    }

    private static func cardioMachineActivity(for workout: CompletedWorkout) -> HKWorkoutActivityType? {
        guard workout.kind == .cardio || workout.kind == .zoneTwo, let plan = workout.replay?.plan else { return nil }
        let main = Set(workout.log.filter {
            !$0.skipped && plan.blocks.indices.contains($0.position.block)
                && plan.blocks[$0.position.block].section == .main
        }.map(\.exerciseID))
        guard main.count == 1, let exerciseID = main.first else { return nil }
        switch RogueEchoMachine.forExercise(exerciseID)?.genericExerciseID ?? exerciseID {
        case "stationary-bike", "air-bike": return .cycling
        case "rowing-machine": return .rowing
        case "ski-trainer": return .mixedCardio
        default: return nil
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

    /// Full history is loaded only on demand in the owner’s history screen.
    func allExternalWorkouts() async throws -> [ExternalWorkout] {
        guard isAvailable, hasRequestedAccess else { return [] }
        return try await readExternalWorkouts(start: nil, limit: nil)
    }

    private func otherAppWorkouts() async -> [ExternalWorkout] {
        let start = Calendar.current.date(byAdding: .day, value: -Self.externalWindowDays, to: Date()) ?? Date()
        return (try? await readExternalWorkouts(start: start, limit: 1000)) ?? []
    }

    /// Exclude Arizona Fit’s own HealthKit samples to avoid duplicate entries.
    private func readExternalWorkouts(start: Date?, limit: Int?) async throws -> [ExternalWorkout] {
        let ownBundleID = Bundle.main.bundleIdentifier ?? HKSource.default().bundleIdentifier
        let predicate = start.map { HKQuery.predicateForSamples(withStart: $0, end: nil) }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: limit)
        return try await descriptor.result(for: store)
            .filter { !$0.sourceRevision.source.bundleIdentifier.hasPrefix(ownBundleID) }
            .map(Self.external(from:))
    }

    static func external(from workout: HKWorkout) -> ExternalWorkout {
        let info = activityInfo(workout.workoutActivityType)
        let energy = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()
        let heartRate = workout.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()
        return ExternalWorkout(
            id: workout.uuid,
            activityName: info.name,
            symbol: info.symbol,
            sourceName: workout.sourceRevision.source.name,
            startDate: workout.startDate,
            endDate: workout.endDate,
            durationSeconds: workout.duration,
            distanceMeters: recordedDistance(workout),
            activeCalories: energy?.doubleValue(for: .kilocalorie()),
            averageHeartRate: heartRate?.doubleValue(for: HKUnit.count().unitDivided(by: .minute())),
            isRun: workout.workoutActivityType == .running)
    }

    private static func recordedDistance(_ workout: HKWorkout) -> Double? {
        workoutDistanceTypes.lazy.compactMap {
            workout.statistics(for: HKQuantityType($0))?.sumQuantity()?.doubleValue(for: .meter())
        }.first { $0 > 0 }
    }

    /// Some older Watch workouts saved their distance only in the companion Health workout.
    func companionWorkoutDistance(from start: Date, to end: Date) async -> Double? {
        guard isAvailable, hasRequestedAccess, let bundleID = Bundle.main.bundleIdentifier else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start - 2, end: end + 2,
                                                    options: [.strictStartDate, .strictEndDate])
        let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate)])
        let workouts = (try? await query.result(for: store)) ?? []
        let candidates = workouts.filter {
            abs($0.startDate.timeIntervalSince(start)) < 2 && abs($0.endDate.timeIntervalSince(end)) < 2
                && $0.sourceRevision.source.bundleIdentifier == "\(bundleID).watchkitapp"
        }
        guard candidates.count == 1, let workout = candidates.first else { return nil }
        return Self.recordedDistance(workout)
    }

    static func activityInfo(_ type: HKWorkoutActivityType) -> (name: String, symbol: String) {
        switch type {
        case .running: return ("Run", "figure.run")
        case .walking: return ("Walk", "figure.walk")
        case .hiking: return ("Hike", "figure.hiking")
        case .cycling: return ("Cycle", "figure.outdoor.cycle")
        case .swimming: return ("Swim", "figure.pool.swim")
        case .traditionalStrengthTraining: return ("Strength training", "figure.strengthtraining.traditional")
        case .functionalStrengthTraining: return ("Functional strength", "figure.strengthtraining.functional")
        case .highIntensityIntervalTraining: return ("HIIT", "figure.highintensity.intervaltraining")
        case .coreTraining: return ("Core training", "figure.core.training")
        case .yoga: return ("Yoga", "figure.yoga")
        case .pilates: return ("Pilates", "figure.pilates")
        case .elliptical: return ("Elliptical", "figure.elliptical")
        case .rowing: return ("Rowing", "figure.rower")
        case .stairClimbing, .stairs: return ("Stairs", "figure.stair.stepper")
        case .mixedCardio: return ("Mixed cardio", "figure.mixed.cardio")
        case .crossTraining: return ("Cross training", "figure.cross.training")
        case .dance, .socialDance, .cardioDance: return ("Dance", "figure.dance")
        case .cooldown: return ("Cooldown", "figure.cooldown")
        case .flexibility, .mindAndBody: return ("Flexibility", "figure.flexibility")
        case .tennis: return ("Tennis", "figure.tennis")
        case .pickleball: return ("Pickleball", "figure.pickleball")
        case .golf: return ("Golf", "figure.golf")
        case .soccer: return ("Soccer", "figure.soccer")
        case .basketball: return ("Basketball", "figure.basketball")
        default: return ("Workout", "figure.mixed.cardio")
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

private extension NutritionMetric {
    var quantityType: HKQuantityType {
        switch self {
        case .water: return HKQuantityType(.dietaryWater)
        case .caffeine: return HKQuantityType(.dietaryCaffeine)
        case .protein: return HKQuantityType(.dietaryProtein)
        case .carbohydrates: return HKQuantityType(.dietaryCarbohydrates)
        }
    }

    var unit: HKUnit {
        switch self {
        case .water: return .literUnit(with: .milli)
        case .caffeine: return .gramUnit(with: .milli)
        case .protein, .carbohydrates: return .gram()
        }
    }
}

extension HealthService {
    private static func nutritionKey(_ metric: NutritionMetric) -> String { "nutrition.read.\(metric.rawValue)" }

    nonisolated static func nutritionSetupTypes(for metrics: Set<NutritionMetric>)
        -> (toShare: Set<HKSampleType>, read: Set<HKObjectType>) {
        let toShare: Set<HKSampleType> = metrics.contains(.water) ? [NutritionMetric.water.quantityType] : []
        return (toShare, Set(metrics.map(\.quantityType)))
    }

    func connectNutrition(_ metrics: Set<NutritionMetric>, authorized: () -> Bool) async {
        guard isAvailable, !nutritionActionInProgress, authorized() else { return }
        nutritionActionInProgress = true
        defer { nutritionActionInProgress = false }
        do {
            let types = Self.nutritionSetupTypes(for: metrics)
            try await store.requestAuthorization(toShare: types.toShare, read: types.read)
            guard authorized() else { return }
            // HealthKit deliberately does not reveal whether read access was granted.
            nutritionReads.formUnion(metrics)
            for metric in metrics { defaults.set(true, forKey: Self.nutritionKey(metric)) }
            await refreshNutrition()
        } catch {
            nutritionError = String(localized: "Couldn’t request access to Apple Health.")
        }
    }

    func disconnectNutrition(_ metrics: Set<NutritionMetric>) async {
        nutritionReads.subtract(metrics)
        for metric in metrics { defaults.removeObject(forKey: Self.nutritionKey(metric)) }
        await refreshNutrition()
    }

    func refreshNutrition() async {
        nutritionRefresh += 1
        let ticket = nutritionRefresh
        let metrics = nutritionReads
        guard isAvailable, !metrics.isEmpty else {
            nutritionSnapshot = nil
            return
        }
        let now = Date()
        let calendar = Calendar.current
        let waterStart = NutritionSnapshot.waterDays(ending: now, calendar: calendar).last ?? now
        let weeksStart = NutritionSnapshot.weeks(ending: now, calendar: calendar).last ?? now
        var readings: [NutritionMetric: [NutritionReading]] = [:]
        for metric in metrics {
            let start = switch metric {
            case .water: waterStart
            case .caffeine: calendar.startOfDay(for: now)
            case .protein, .carbohydrates: weeksStart
            }
            let query = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: metric.quantityType,
                    predicate: HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate))],
                sortDescriptors: [SortDescriptor(\.startDate)])
            do {
                readings[metric] = try await query.result(for: store).map { sample in
                    let source = sample.sourceRevision.source
                    return NutritionReading(id: sample.uuid, date: sample.startDate,
                                            amount: sample.quantity.doubleValue(for: metric.unit),
                                            sourceID: source.bundleIdentifier, sourceName: source.name)
                }
            } catch {
                DiagnosticLog.shared.record("health: nutrition query failed for \(metric.rawValue)")
            }
            guard ticket == nutritionRefresh, !Task.isCancelled else { return }
        }
        nutritionSnapshot = NutritionSnapshot(now: now, calendar: calendar, readings: readings)
    }

    @discardableResult
    func logWater(milliliters: Double, requestAccessIfNeeded: Bool = true, authorized: () -> Bool) async -> Bool {
        guard isAvailable, !nutritionActionInProgress, authorized(),
              milliliters.isFinite, milliliters > 0 else { return false }
        nutritionActionInProgress = true
        defer { nutritionActionInProgress = false }
        let type = NutritionMetric.water.quantityType
        let date = Date()
        do {
            if requestAccessIfNeeded, store.authorizationStatus(for: type) == .notDetermined {
                try await store.requestAuthorization(toShare: [type], read: [])
            }
            guard authorized() else { return false }
            guard store.authorizationStatus(for: type) == .sharingAuthorized else {
                nutritionError = String(localized: "To log water here, open Health, tap your profile, then go to Apps → Arizona Fit and turn on Water under Allow Arizona Fit to Write.")
                return false
            }
            let sample = HKQuantitySample(type: type,
                quantity: HKQuantity(unit: NutritionMetric.water.unit, doubleValue: milliliters),
                start: date, end: date, metadata: [HKMetadataKeyWasUserEntered: true])
            try await store.save(sample)
            lastWaterEntry = sample
            await refreshNutrition()
            return true
        } catch {
            nutritionError = String(localized: "Couldn’t save water to Apple Health.")
            return false
        }
    }

    func undoWater() async {
        guard !nutritionActionInProgress, let sample = lastWaterEntry else { return }
        nutritionActionInProgress = true
        defer { nutritionActionInProgress = false }
        do {
            try await store.delete(sample)
            lastWaterEntry = nil
            await refreshNutrition()
        } catch {
            nutritionError = String(localized: "Couldn’t remove the last water entry from Apple Health.")
        }
    }

    var lastWaterAmount: Double? {
        lastWaterEntry?.quantity.doubleValue(for: NutritionMetric.water.unit)
    }
}
