import SwiftUI
import Charts

/// Time in heart-rate zones per week and how fast heart rate falls after a set, from Arizona Fit workouts.
struct HeartRateTrendsView: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService

    private struct ZoneWeek: Identifiable {
        var weekStart: Date
        var zone: Int
        var minutes: Double
        var id: String { "\(weekStart.timeIntervalSince1970)-\(zone)" }
    }

    private var summaries: [(date: Date, summary: HeartRateSummary)] {
        training.insightWorkouts.compactMap { w in w.heartRateSummary.map { (w.date, $0) } }.sorted { $0.date < $1.date }
    }

    private var zoneWeeks: [ZoneWeek] {
        let calendar = Calendar.current
        var totals: [Date: [Int: Double]] = [:]
        for item in summaries {
            guard let week = calendar.dateInterval(of: .weekOfYear, for: item.date)?.start,
                  item.date > Date().addingTimeInterval(-12 * 7 * 86_400) else { continue }
            for (zone, seconds) in item.summary.zoneSeconds { totals[week, default: [:]][zone, default: 0] += seconds / 60 }
        }
        return totals.flatMap { week, zones in zones.map { ZoneWeek(weekStart: week, zone: $0.key, minutes: $0.value) } }
            .sorted { ($0.weekStart, $0.zone) < ($1.weekStart, $1.zone) }
    }

    static func zoneColor(_ zone: Int) -> Color {
        [Color.gray, .blue, .green, .orange, .red][min(max(zone, 1), 5) - 1]
    }

    var body: some View {
        List {
            if summaries.isEmpty {
                Section {
                    Text(health.maxHeartRate == nil
                         ? "Add your birthday in Apple Health, or your max heart rate in Settings > Heart rate, and turn on live heart rate to see zones and recovery."
                         : "Turn on live heart rate (Settings > Heart rate) and finish a workout to see your zones and recovery.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    Chart(zoneWeeks) { item in
                        BarMark(x: .value("Week", item.weekStart, unit: .weekOfYear), y: .value("Minutes", item.minutes))
                            .foregroundStyle(by: .value("Zone", "Z\(item.zone) \(HeartRateZones.title(item.zone))"))
                    }
                    .chartForegroundStyleScale(domain: (1...5).map { "Z\($0) \(HeartRateZones.title($0))" },
                                               range: (1...5).map(Self.zoneColor))
                    .frame(height: 220)
                    .accessibilityLabel("Minutes in each heart-rate zone per week")
                } header: {
                    Text("Minutes per zone · 12 weeks")
                } footer: {
                    if let max = health.maxHeartRate {
                        if health.customMaxHeartRate != nil {
                            Text("Zones use your max heart rate of \(Int(max)) bpm from Settings.")
                        } else {
                            Text("Zones use a maximum of \(Int(max)) bpm (220 minus your age from Apple Health).")
                        }
                    }
                }
                let recovery = summaries.compactMap { item in item.summary.recoveryBpm.map { (date: item.date, bpm: $0) } }
                if !recovery.isEmpty {
                    Section {
                        Chart(recovery, id: \.date) { item in
                            LineMark(x: .value("Date", item.date), y: .value("Drop", item.bpm))
                                .interpolationMethod(.monotone)
                            PointMark(x: .value("Date", item.date), y: .value("Drop", item.bpm))
                        }
                        .frame(height: 180)
                        .accessibilityLabel("Heart-rate drop one minute after sets, over time")
                        if let latest = recovery.last {
                            LabeledContent("Latest", value: "−\(Int(latest.bpm.rounded())) bpm in 1 min")
                        }
                    } header: {
                        Text("Recovery after sets")
                    } footer: {
                        Text("How far your heart rate falls in the minute after a hard set. A bigger drop over the weeks means better fitness.")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Heart rate zones")
    }
}

/// Zones for one workout (from its saved summary), shown in the workout log.
struct WorkoutZonesSection: View {
    let summary: HeartRateSummary

    var body: some View {
        Section("Heart rate zones") {
            ForEach(1...5, id: \.self) { zone in
                if let seconds = summary.zoneSeconds[zone], seconds >= 30 {
                    LabeledContent {
                        Text(ActiveWorkoutView.clock(seconds))
                    } label: {
                        Label("Z\(zone) \(HeartRateZones.title(zone))", systemImage: "circle.fill")
                            .foregroundStyle(HeartRateTrendsView.zoneColor(zone))
                    }
                }
            }
            if let recovery = summary.recoveryBpm {
                LabeledContent("Recovery after sets", value: "−\(Int(recovery.rounded())) bpm in 1 min")
            }
        }
    }
}
