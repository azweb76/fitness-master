import SwiftUI
import Charts

extension TrainingStore {
    /// Today's workouts from the app and from Apple Health, for the body battery.
    func batteryActivities(external: [ExternalWorkout], now: Date = Date()) -> [BodyBattery.Activity] {
        let calendar = Calendar.current
        let own = data.workouts
            .filter { calendar.isDate($0.summary.startedAt, inSameDayAs: now) }
            .map { BodyBattery.Activity(title: $0.title, start: $0.summary.startedAt, end: $0.summary.endedAt,
                                        averageHeartRate: $0.heartRate?.average) }
        let others = (isPrimaryUser ? external : [])
            .filter { calendar.isDate($0.startDate, inSameDayAs: now) }
            .map { BodyBattery.Activity(title: $0.activityName, start: $0.startDate, end: $0.endDate,
                                        averageHeartRate: $0.averageHeartRate) }
        return own + others
    }
}

/// Today card: how much energy is left, and what used it.
struct BodyBatteryCard: View {
    @EnvironmentObject private var insights: InsightsLoader
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @ScaledMetric(relativeTo: .title3) private var gaugeSize: CGFloat = 64

    var body: some View {
        // Redraws every 5 minutes so the battery keeps draining while Today is open.
        TimelineView(.periodic(from: .now, by: 300)) { context in
            if let battery = insights.bodyBattery(activities: training.batteryActivities(external: health.externalWorkouts),
                                                  now: context.date) {
                NavigationLink {
                    BodyBatteryView()
                } label: {
                    HStack(spacing: DesignTokens.spaceMD) {
                        BodyBatteryGauge(value: battery.current)
                            .frame(width: gaugeSize, height: gaugeSize)
                        VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                            Text("BODY BATTERY").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Text(battery.level.title).font(.headline)
                            Text(detail(battery)).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Body battery \(battery.current) of 100, \(battery.level.title)")
                    .accessibilityHint(detail(battery))
                }
                .buttonStyle(.plain)
                .fmCard()
            }
        }
    }

    private func detail(_ battery: BodyBattery) -> String {
        if let workout = battery.drains.first(where: { $0.kind == .workout }) {
            return "Charged to \(battery.morningCharge). \(workout.title) used \(workout.amount)."
        }
        return "Charged to \(battery.morningCharge) overnight."
    }
}

struct BodyBatteryGauge: View {
    let value: Int

    static func color(_ level: BodyBattery.Level) -> Color {
        switch level {
        case .low: return DesignTokens.partial
        case .medium: return DesignTokens.accent
        case .high: return DesignTokens.complete
        }
    }

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 7)
            Circle()
                .trim(from: 0, to: CGFloat(value) / 100)
                .stroke(Self.color(BodyBattery.level(for: value)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Image(systemName: "bolt.fill").font(.caption2).foregroundStyle(.secondary)
                Text("\(value)").font(.title3.weight(.semibold)).monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Body battery \(value) of 100")
    }
}

/// Body battery in detail: today's curve, what charged it and what used it.
struct BodyBatteryView: View {
    @EnvironmentObject private var insights: InsightsLoader
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService

    var body: some View {
        List {
            if let battery = insights.bodyBattery(activities: training.batteryActivities(external: health.externalWorkouts)) {
                Section {
                    HStack(spacing: DesignTokens.spaceLG) {
                        BodyBatteryGauge(value: battery.current).frame(width: 88, height: 88)
                        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                            Text(battery.level.title).font(.title3.weight(.semibold))
                            Text(battery.level.advice).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, DesignTokens.spaceXS)
                    if battery.timeline.count > 1 {
                        Chart(battery.timeline, id: \.date) { point in
                            AreaMark(x: .value("Time", point.date), y: .value("Battery", point.level))
                                .foregroundStyle(DesignTokens.accent.opacity(0.15))
                            LineMark(x: .value("Time", point.date), y: .value("Battery", point.level))
                                .foregroundStyle(DesignTokens.accent)
                        }
                        .chartYScale(domain: 0...100)
                        .frame(height: 160)
                        .accessibilityLabel("Battery through the day, from \(battery.morningCharge) to \(battery.current)")
                    }
                } header: {
                    Text("Now")
                }
                Section {
                    LabeledContent("Morning charge", value: "\(battery.morningCharge)")
                    ForEach(battery.chargeFactors, id: \.self) { Label($0, systemImage: "moon.zzz").font(.subheadline) }
                    NavigationLink("Readiness history") { ReadinessView() }
                } header: {
                    Text("Overnight")
                } footer: {
                    if battery.chargeFactors.isEmpty {
                        Text("No sleep, HRV or resting heart rate for last night, so the day started at a normal 70. Wearing Apple Watch overnight records all three.")
                    }
                }
                if !battery.drains.isEmpty {
                    Section("Used today") {
                        ForEach(battery.drains) { drain in
                            LabeledContent {
                                Text("−\(drain.amount)").monospacedDigit()
                            } label: {
                                Label(drain.title, systemImage: symbol(drain.kind))
                            }
                        }
                    }
                }
            } else {
                Section {
                    Text(health.hasRequestedAccess
                         ? "No sleep, HRV or heart rate in Apple Health for today yet. Wearing Apple Watch overnight and during the day keeps the battery up to date."
                         : "Turn on Apple Health in Settings to see your body battery: charged by sleep, used by workouts and busy hours.")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                EmptyView()
            } footer: {
                Text("The battery starts the day from your readiness (last night's sleep, heart rate variability and resting heart rate against your normal). It goes down a little every hour you're awake, more during workouts (the higher your heart rate, the faster), and when your heart rate stays well above resting outside workouts. Apple Health has no all-day stress reading, so this is an estimate, not a diagnosis.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Body battery")
        .task { await insights.load() }
        .refreshable {
            await health.refresh()
            await insights.load(force: true)
        }
    }

    private func symbol(_ kind: BodyBattery.Drain.Kind) -> String {
        switch kind {
        case .awake: return "sun.max"
        case .workout: return "figure.strengthtraining.traditional"
        case .raisedHeartRate: return "heart"
        }
    }
}
