import SwiftUI
import Charts

/// Today card: readiness score and what to do with it.
struct ReadinessCard: View {
    @EnvironmentObject private var insights: InsightsLoader
    @ScaledMetric(relativeTo: .title3) private var gaugeSize: CGFloat = 64

    var body: some View {
        if let readiness = insights.readinessToday {
            NavigationLink {
                ReadinessView()
            } label: {
                HStack(spacing: DesignTokens.spaceMD) {
                    ReadinessGauge(score: readiness.score, level: readiness.level)
                        .frame(width: gaugeSize, height: gaugeSize)
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                        Text("READINESS").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(readiness.level.title).font(.headline)
                        Text(readiness.factors.first ?? "").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Readiness \(readiness.score) of 100, \(readiness.level.title)")
                .accessibilityHint(readiness.factors.joined(separator: ", "))
            }
            .buttonStyle(.plain)
            .fmCard()
        }
    }
}

struct ReadinessGauge: View {
    let score: Int
    let level: Readiness.Level

    static func color(_ level: Readiness.Level) -> Color {
        switch level {
        case .low: return DesignTokens.partial
        case .normal: return DesignTokens.accent
        case .high: return DesignTokens.complete
        }
    }

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 7)
            Circle()
                .trim(from: 0, to: CGFloat(score) / 100)
                .stroke(Self.color(level), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(score)").font(.title3.weight(.semibold)).monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Readiness \(score) of 100")
    }
}

/// Readiness in detail: today's factors and the last 30 days.
struct ReadinessView: View {
    @EnvironmentObject private var insights: InsightsLoader
    @EnvironmentObject private var health: HealthService

    var body: some View {
        List {
            if let readiness = insights.readinessToday {
                Section {
                    HStack(spacing: DesignTokens.spaceLG) {
                        ReadinessGauge(score: readiness.score, level: readiness.level).frame(width: 88, height: 88)
                        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                            Text(readiness.level.title).font(.title3.weight(.semibold))
                            Text(readiness.level.advice).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, DesignTokens.spaceXS)
                    ForEach(readiness.factors, id: \.self) { Label($0, systemImage: "circle.fill").font(.subheadline) }
                } header: {
                    Text("Today")
                }
            } else {
                Section {
                    Text(health.hasRequestedAccess
                         ? "No HRV, resting heart rate or sleep in Apple Health for today yet. Wearing Apple Watch overnight records all three."
                         : "Turn on Apple Health in Settings to get a daily readiness score from HRV, resting heart rate and sleep.")
                        .foregroundStyle(.secondary)
                }
            }
            let history = insights.readinessHistory(days: 30)
            if history.count > 1 {
                Section("Last 30 days") {
                    Chart(history, id: \.day) { item in
                        BarMark(x: .value("Day", item.day, unit: .day), y: .value("Score", item.readiness.score))
                            .foregroundStyle(ReadinessGauge.color(item.readiness.level))
                    }
                    .chartYScale(domain: 0...100)
                    .frame(height: 180)
                }
            }
            Section {
                EmptyView()
            } footer: {
                Text("Readiness compares last night's heart rate variability, your resting heart rate and sleep with your own normal over the previous 30 days. It's guidance, not a diagnosis.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Readiness")
        .task { await insights.load() }
        .refreshable { await insights.load(force: true) }
    }
}
