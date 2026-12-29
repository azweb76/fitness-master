import Foundation
import HealthKit

extension HealthService {
    static var workoutDistanceTypes: [HKQuantityTypeIdentifier] {
        var types: [HKQuantityTypeIdentifier] = [.distanceWalkingRunning, .distanceCycling, .distanceSwimming,
                                                 .distanceWheelchair, .distanceDownhillSnowSports]
        if #available(iOS 18, *) {
            types += [.distanceRowing, .distanceCrossCountrySkiing, .distancePaddleSports, .distanceSkatingSports]
        }
        return types
    }

    static var workoutMetricReadTypes: Set<HKObjectType> {
        var speed: [HKQuantityTypeIdentifier] = [.runningSpeed, .walkingSpeed, .cyclingSpeed]
        if #available(iOS 18, *) { speed += [.rowingSpeed, .paddleSportsSpeed, .crossCountrySkiingSpeed] }
        return Set((workoutDistanceTypes + speed + [.runningPower, .cyclingPower, .cyclingCadence]).map { HKQuantityType($0) as HKObjectType })
    }

    func workoutMetrics(id: UUID) async -> HealthWorkoutMetrics? {
        guard isAvailable, hasRequestedAccess else { return nil }
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: id))],
                                                  sortDescriptors: [SortDescriptor(\.startDate)], limit: 1)
        guard let workout = (try? await descriptor.result(for: store))?.first else { return nil }
        let predicate = HKQuery.predicateForObjects(from: workout)
        let activity = workout.workoutActivityType
        let powerTypes: [HKQuantityTypeIdentifier] = activity == .running ? [.runningPower, .cyclingPower] : [.cyclingPower, .runningPower]
        let powerType = powerTypes.first { workout.statistics(for: HKQuantityType($0))?.averageQuantity() != nil }
            ?? (activity == .running || activity == .cycling ? powerTypes[0] : nil)
        let powerStats = powerType.flatMap { workout.statistics(for: HKQuantityType($0)) }
        let recordedDistanceTypes = Self.workoutDistanceTypes.filter {
            workout.statistics(for: HKQuantityType($0))?.sumQuantity() != nil
        }
        let distanceTypes = recordedDistanceTypes.isEmpty
            ? (Self.distanceType(for: activity).map { [$0] } ?? []) : recordedDistanceTypes
        let cadenceType: HKQuantityTypeIdentifier? = activity == .cycling || workout.statistics(for: HKQuantityType(.cyclingCadence)) != nil
            ? .cyclingCadence : nil

        async let hr = quantityReadings(type: .heartRate, unit: HKUnit.count().unitDivided(by: .minute()), predicate: predicate)
        async let distance = distanceReadings(types: distanceTypes, predicate: predicate)
        async let speed = quantityReadings(type: Self.speedType(for: activity), unit: HKUnit.meter().unitDivided(by: .second()), predicate: predicate)
        async let power = quantityReadings(type: powerType, unit: .watt(), predicate: predicate)
        async let cadence = quantityReadings(type: cadenceType, unit: HKUnit.count().unitDivided(by: .minute()), predicate: predicate)
        let intervals = Self.activeIntervals(workout)
        return await HealthWorkoutMetrics(heartRate: hr, distance: distance, speed: speed, power: power,
                                          activeIntervals: intervals, cadence: cadence,
                                          averagePower: powerStats?.averageQuantity()?.doubleValue(for: .watt()),
                                          peakPower: powerStats?.maximumQuantity()?.doubleValue(for: .watt()))
    }

    private static func distanceType(for activity: HKWorkoutActivityType) -> HKQuantityTypeIdentifier? {
        switch activity {
        case .walking, .running, .hiking: return .distanceWalkingRunning
        case .cycling: return .distanceCycling
        case .swimming: return .distanceSwimming
        case .wheelchairWalkPace, .wheelchairRunPace: return .distanceWheelchair
        case .downhillSkiing, .snowboarding: return .distanceDownhillSnowSports
        default: break
        }
        if #available(iOS 18, *) {
            switch activity {
            case .rowing: return .distanceRowing
            case .paddleSports: return .distancePaddleSports
            case .crossCountrySkiing: return .distanceCrossCountrySkiing
            case .skatingSports: return .distanceSkatingSports
            default: break
            }
        }
        return nil
    }

    private func distanceReadings(types: [HKQuantityTypeIdentifier], predicate: NSPredicate) async -> [HealthWorkoutMetrics.Reading] {
        var values: [HealthWorkoutMetrics.Reading] = []
        for type in types where !Task.isCancelled {
            values += await quantityReadings(type: type, unit: .meter(), predicate: predicate)
        }
        return values
    }

    private func quantityReadings(type: HKQuantityTypeIdentifier?, unit: HKUnit,
                                  predicate: NSPredicate) async -> [HealthWorkoutMetrics.Reading] {
        guard let type, !Task.isCancelled else { return [] }
        let query = HKQuantitySeriesSampleQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(type), predicate: predicate))
        do {
            var readings: [HealthWorkoutMetrics.Reading] = []
            for try await item in query.results(for: store) {
                guard !Task.isCancelled else { return [] }
                readings.append(.init(interval: item.dateInterval, value: item.quantity.doubleValue(for: unit)))
            }
            return readings
        } catch { return [] }
    }

    private static func speedType(for activity: HKWorkoutActivityType) -> HKQuantityTypeIdentifier? {
        switch activity {
        case .running: return .runningSpeed
        case .walking, .hiking: return .walkingSpeed
        case .cycling: return .cyclingSpeed
        default: break
        }
        if #available(iOS 18, *) {
            switch activity {
            case .rowing: return .rowingSpeed
            case .paddleSports: return .paddleSportsSpeed
            case .crossCountrySkiing: return .crossCountrySkiingSpeed
            default: break
            }
        }
        return nil
    }

    private static func activeIntervals(_ workout: HKWorkout) -> [DateInterval] {
        var activeStart: Date? = workout.startDate
        var intervals: [DateInterval] = []
        let events = (workout.workoutEvents ?? []).sorted { $0.dateInterval.start < $1.dateInterval.start }
        for event in events {
            let date = event.dateInterval.start
            guard workout.startDate <= date, date <= workout.endDate else { continue }
            switch event.type {
            case .pause, .motionPaused:
                if let start = activeStart, date > start { intervals.append(DateInterval(start: start, end: date)) }
                activeStart = nil
            case .resume, .motionResumed:
                if activeStart == nil { activeStart = date }
            default: break
            }
        }
        if let start = activeStart, workout.endDate > start {
            intervals.append(DateInterval(start: start, end: workout.endDate))
        }
        return intervals
    }
}
