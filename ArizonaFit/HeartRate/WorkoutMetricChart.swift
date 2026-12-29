import Charts
import SwiftUI

struct WorkoutMetricChart: View {
    let title: LocalizedStringKey
    let points: [HealthWorkoutMetrics.Point]
    let start: Date
    let end: Date
    var isPace = false
    var color: Color = .accentColor

    var body: some View {
        let shown = chartPoints
        let counts = Dictionary(grouping: shown, by: \.segment).mapValues(\.count)
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Text(title).font(.subheadline.weight(.semibold))
            if shown.isEmpty {
                Text("No timeline recorded")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                chart(shown, counts: counts)
            }
        }
    }

    private func chart(_ shown: [HealthWorkoutMetrics.Point], counts: [Int: Int]) -> some View {
        Chart(shown, id: \.date) { point in
            let seconds = point.date.timeIntervalSince(start)
            if counts[point.segment] == 1 {
                PointMark(x: .value("Elapsed workout time", seconds), y: .value(title, point.value))
            } else {
                LineMark(x: .value("Elapsed workout time", seconds), y: .value(title, point.value),
                         series: .value("Interval", point.segment))
            }
        }
        .foregroundStyle(color)
        .chartXScale(domain: 0...max(1, end.timeIntervalSince(start)))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { mark in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let seconds = mark.as(Double.self) { Text(ActiveWorkoutView.clock(seconds)) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing) { mark in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let value = mark.as(Double.self) {
                        if isPace { Text(ActiveWorkoutView.clock(value)) }
                        else { Text(value.formatted(.number.precision(.fractionLength(0...1)))) }
                    }
                }
            }
        }
        .frame(height: 160)
        .accessibilityLabel(title)
    }

    private var chartPoints: [HealthWorkoutMetrics.Point] {
        guard points.count > 800 else { return points }
        let step = (points.count + 799) / 800
        return points.indices.compactMap { index in
            let point = points[index]
            let leadsSegment = index == 0 || points[index - 1].segment != point.segment
            let endsSegment = index == points.count - 1 || points[index + 1].segment != point.segment
            return index.isMultiple(of: step) || leadsSegment || endsSegment ? point : nil
        }
    }
}

struct CardioScoreChart: View {
    let samples: [CardioDistanceScore.Sample]
    let start: Date
    let end: Date
    let units: UnitSystem

    var body: some View {
        WorkoutMetricChart(title: "Score over time (beats/\(units.distanceUnit))",
                           points: samples.map { .init(date: $0.date, value: $0.beatsPerKilometer * (units.splitMeters / 1000), segment: $0.segment) },
                           start: start, end: end)
    }
}
