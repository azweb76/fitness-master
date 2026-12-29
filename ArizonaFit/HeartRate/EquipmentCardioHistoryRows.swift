import SwiftUI

struct EquipmentCardioHistoryRows: View {
    let samples: [EchoEquipmentSample]
    let recordedCadence: [HealthWorkoutMetrics.Point]
    let start: Date
    let end: Date

    var body: some View {
        let cadence = recordedCadence.isEmpty ? series(\.cadenceRPM) : recordedCadence
        let strokes = series(\.strokeRate)
        let pace = series { $0.paceSecondsPer500Meters.map(Double.init) }
        if !cadence.isEmpty || !strokes.isEmpty || !pace.isEmpty {
            DisclosureGroup("Equipment metrics") {
                if let average = average(cadence) {
                    LabeledContent("Average cadence", value: "\(number(average)) rpm")
                    WorkoutMetricChart(title: "Cadence over time (rpm)", points: cadence, start: start, end: end)
                }
                if let average = average(strokes) {
                    LabeledContent("Average stroke rate", value: "\(number(average)) spm")
                    WorkoutMetricChart(title: "Stroke rate over time (spm)", points: strokes, start: start, end: end)
                }
                if let average = average(pace) {
                    LabeledContent("Average 500 m pace", value: "\(ActiveWorkoutView.clock(average)) / 500 m")
                    WorkoutMetricChart(title: "Pace over time (min/500 m)", points: pace, start: start, end: end, isPace: true)
                }
            }
        }
    }

    private func series(_ value: (EchoEquipmentSample) -> Double?) -> [HealthWorkoutMetrics.Point] {
        var previous: EchoEquipmentSample?
        var segment = -1
        return samples.compactMap { sample in
            guard let value = value(sample) else {
                previous = nil
                return nil
            }
            let continues = previous.map {
                $0.segment == sample.segment && sample.date.timeIntervalSince($0.date) <= EchoPowerRecorder.continuityLimit
            } ?? false
            if !continues { segment += 1 }
            previous = sample
            return .init(date: sample.date, value: value, segment: segment)
        }
    }

    private func average(_ points: [HealthWorkoutMetrics.Point]) -> Double? {
        guard !points.isEmpty else { return nil }
        return points.reduce(0) { $0 + $1.value } / Double(points.count)
    }

    private func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }
}
