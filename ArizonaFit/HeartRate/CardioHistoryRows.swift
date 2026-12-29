import SwiftUI

struct CardioHistoryData {
    let activeSeconds: TimeInterval?
    let distanceMeters: Double?
    let calories: Double?
    let distance: [HealthWorkoutMetrics.Point]
    let speed: [HealthWorkoutMetrics.Point]
    let heartRate: HeartRateStats?
    let averageHeartRate: Double?
    let heartRates: [HealthWorkoutMetrics.Point]
    let zones: [Int: Double]
    let averagePower: Double?
    let peakPower: Double?
    let power: [HealthWorkoutMetrics.Point]
    let score: Double?
    let scoreIsEstimate: Bool
    let scoreSamples: [CardioDistanceScore.Sample]
    let equipment: [EchoEquipmentSample]
    let recordedCadence: [HealthWorkoutMetrics.Point]

    init(exercise: CardioExerciseHistory?) {
        activeSeconds = exercise?.activeSeconds
        distanceMeters = exercise?.distanceMeters
        calories = exercise?.machineSummary?.energyKilocalories.map(Double.init)
        let intervals = exercise?.distanceIntervals ?? []
        distance = HealthWorkoutMetrics.distanceTimeline(intervals)
        speed = HealthWorkoutMetrics.distancePoints(intervals) { $0.meters / $0.seconds }
        heartRate = exercise?.heartRate
        averageHeartRate = exercise?.heartRate?.average
        heartRates = HealthWorkoutMetrics.heartRateTimeline(exercise?.heartRateByInterval ?? [])
        zones = exercise?.zoneSeconds ?? [:]
        averagePower = exercise?.averageWatts
        peakPower = exercise?.peakWatts.map(Double.init)
        power = (exercise?.powerSamples ?? []).map { .init(date: $0.date, value: Double($0.watts), segment: $0.segment) }
        score = exercise?.score
        scoreIsEstimate = exercise?.scoreIsEstimate ?? false
        scoreSamples = exercise?.scoreSamples ?? []
        equipment = exercise?.equipmentSamples ?? []
        recordedCadence = []
    }

    init(workout: ExternalWorkout, metrics: HealthWorkoutMetrics?, heartRates: [HeartRateSample], maxHeartRate: Double?) {
        activeSeconds = workout.durationSeconds
        distanceMeters = workout.distanceMeters ?? metrics?.distanceTimeline.last?.value
        calories = workout.activeCalories
        distance = metrics?.distanceTimeline ?? []
        speed = metrics?.speed ?? []
        let availableHeartRate = HeartRateStats(samples: heartRates)
        heartRate = availableHeartRate
        averageHeartRate = availableHeartRate?.average ?? workout.averageHeartRate
        let groupedHeartRates = metrics?.activeIntervals.map { interval in
            heartRates.filter { interval.contains($0.date) }
        } ?? [heartRates]
        self.heartRates = HealthWorkoutMetrics.heartRateTimeline(groupedHeartRates)
        zones = metrics?.zones(maxHeartRate: maxHeartRate)?.zoneSeconds ?? [:]
        averagePower = metrics?.averagePower
        peakPower = metrics?.peakPower
        power = metrics?.power ?? []
        let cardioScore = metrics?.cardioScore
        scoreSamples = cardioScore?.points ?? []
        equipment = []
        recordedCadence = metrics?.cadence ?? []
        if let value = cardioScore?.value {
            score = value
            scoreIsEstimate = false
        } else if let meters = workout.distanceMeters, let bpm = workout.averageHeartRate ?? availableHeartRate?.average {
            score = CardioDistanceScore.value(bpm: bpm, seconds: workout.durationSeconds, meters: meters)
            scoreIsEstimate = score != nil
        } else {
            score = nil
            scoreIsEstimate = false
        }
    }
}

/// Shared layout for an Arizona Fit cardio exercise and a cardio workout imported from Apple Health.
struct CardioHistoryRows: View {
    let data: CardioHistoryData
    let start: Date
    let end: Date
    let units: UnitSystem
    @State private var showsPace = false

    var body: some View {
        metric("Active time", data.activeSeconds.map(ActiveWorkoutView.clock))
        let meters = data.distanceMeters.flatMap { $0 > 0 ? $0 : nil }
        let averageSpeed = data.activeSeconds.flatMap { seconds in meters.flatMap { seconds > 0 ? $0 / seconds : nil } }
        metric("Distance", meters.map(units.distanceText(meters:)))
        metric("Average speed", averageSpeed.map(speedText(metersPerSecond:)))
        metric("Average pace", averageSpeed.map { units.paceText(secondsPerUnit: units.splitMeters / $0) })
        metric("Calories", data.calories.map { "\(whole($0)) kcal" })
        metric("Average heart rate", data.averageHeartRate.map { "\(whole($0)) bpm" })
        metric("Peak heart rate", data.heartRate.map { "\(whole($0.max)) bpm" })
        metric("Lowest heart rate", data.heartRate.map { "\(whole($0.min)) bpm" })
        metric("Time in Zone 2", data.zones.isEmpty ? nil : ActiveWorkoutView.clock(data.zones[2] ?? 0))
        DisclosureGroup("Heart rate zones") {
            ForEach(1...5, id: \.self) { zone in
                LabeledContent {
                    Text(data.zones.isEmpty ? String(localized: "Not recorded") : ActiveWorkoutView.clock(data.zones[zone] ?? 0))
                        .foregroundStyle(.secondary)
                } label: {
                    Label("Z\(zone) \(HeartRateZones.title(zone))", systemImage: "circle.fill")
                        .foregroundStyle(HeartRateTrendsView.zoneColor(zone))
                }
            }
        }
        metric("Average power", data.averagePower.map { "\(whole($0)) W" })
        metric("Peak power", data.peakPower.map { "\(whole($0)) W" })
        metric("Cardio score", data.score.map {
            let text = CardioDistanceScore.displayValue($0, units: units)
            return data.scoreIsEstimate ? String(localized: "\(text) (estimated)") : text
        })

        WorkoutMetricChart(title: "Heart rate over time (bpm)", points: data.heartRates, start: start, end: end, color: .red)
        WorkoutMetricChart(title: "Distance over time (\(units.distanceUnit))",
                           points: converted(data.distance) { units.displayDistance(meters: $0) }, start: start, end: end)
        VStack(spacing: DesignTokens.spaceSM) {
            Picker("Movement chart", selection: $showsPace) {
                Text("Speed").tag(false)
                Text("Pace").tag(true)
            }
            .pickerStyle(.segmented)
            let points = converted(data.speed) { value in
                showsPace ? units.splitMeters / value : units.displayDistance(meters: value * 3600)
            }
            WorkoutMetricChart(title: showsPace ? "Pace over time (min/\(units.distanceUnit))" : "Speed over time (\(units.distanceUnit)/h)",
                               points: points, start: start, end: end, isPace: showsPace)
        }
        WorkoutMetricChart(title: "Power over time (W)", points: data.power, start: start, end: end)
        CardioScoreChart(samples: data.scoreSamples, start: start, end: end, units: units)
        EquipmentCardioHistoryRows(samples: data.equipment, recordedCadence: data.recordedCadence, start: start, end: end)
    }

    private func metric(_ title: LocalizedStringKey, _ value: String?) -> some View {
        LabeledContent(title) {
            Text(value ?? String(localized: "Not recorded"))
                .foregroundStyle(.secondary)
        }
    }

    private func converted(_ points: [HealthWorkoutMetrics.Point], value: (Double) -> Double) -> [HealthWorkoutMetrics.Point] {
        var previousSegment: Int?
        var segment = -1
        return points.compactMap { point in
            let scaled = value(point.value)
            guard scaled.isFinite else {
                previousSegment = nil
                return nil
            }
            if previousSegment != point.segment { segment += 1 }
            previousSegment = point.segment
            return .init(date: point.date, value: scaled, segment: segment)
        }
    }

    private func speedText(metersPerSecond: Double) -> String {
        let speed = units.displayDistance(meters: metersPerSecond * 3600)
        return String(localized: "\(speed, format: .number.precision(.fractionLength(1))) \(units.distanceUnit)/h")
    }

    private func whole(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0))) }
}
