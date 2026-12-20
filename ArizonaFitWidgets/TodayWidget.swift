import SwiftUI
import WidgetKit

/// Home Screen (small, medium) and Lock Screen (circular, rectangular, inline) widget:
/// today's goal ring, streak, readiness and the next workout. Reads what the app saved in the App Group.
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PhoneWidgetSnapshot.widgetKind, provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Arizona Fit")
        .description("Your goal, streak, readiness and next workout.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct TodayEntry: TimelineEntry {
    var date: Date
    var snapshot: PhoneWidgetSnapshot?
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: Date(), snapshot: .placeholder) }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(TodayEntry(date: Date(), snapshot: context.isPreview ? .placeholder : PhoneWidgetSnapshot.load() ?? .placeholder))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date()
        let snapshot = PhoneWidgetSnapshot.load()
        let calendar = Calendar.current
        let midnight = calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(86_400)
        var entries = [TodayEntry(date: now, snapshot: snapshot)]
        if let expiry = snapshot?.recommendationExpiresAt, expiry > now, expiry < midnight {
            entries.append(TodayEntry(date: expiry, snapshot: snapshot))
        }
        entries.append(TodayEntry(date: midnight, snapshot: snapshot))
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
    }
}

struct TodayWidgetView: View {
    let entry: TodayEntry
    @Environment(\.widgetFamily) private var family

    private var minutes: Double { entry.snapshot?.minutes(on: entry.date) ?? 0 }
    private var goal: Int { entry.snapshot?.goalMinutes ?? 30 }
    private var progress: Double { goal > 0 ? min(minutes / Double(goal), 1) : 0 }
    private var streak: Int { entry.snapshot?.streak ?? 0 }
    private var nextWorkout: String? {
        entry.snapshot?.hasRecommendation(on: entry.date) == true ? entry.snapshot?.nextWorkout : nil
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: progress) {
                Image(systemName: "figure.run")
            } currentValueLabel: {
                Text("\(Int(minutes))")
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
        case .accessoryInline:
            Label("\(streak)-day streak · \(Int(minutes))/\(goal) min", systemImage: "flame.fill")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label("\(streak)-day streak", systemImage: "flame.fill").font(.headline).widgetAccentable()
                Text("\(Int(minutes)) of \(goal) min today")
                Text(nextWorkout ?? "Open Arizona Fit to plan").lineLimit(1)
            }
        case .systemMedium:
            HStack(spacing: 16) {
                ring
                VStack(alignment: .leading, spacing: 6) {
                    Label("\(streak)-day streak", systemImage: "flame.fill").font(.headline).foregroundStyle(.orange)
                    if let score = entry.snapshot?.readinessScore {
                        Label("Readiness \(score) · \(entry.snapshot?.readinessTitle ?? "")", systemImage: "gauge.with.needle")
                            .font(.subheadline)
                    }
                    if let next = nextWorkout {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Next: \(next)").font(.subheadline.weight(.semibold)).lineLimit(1)
                            if let detail = entry.snapshot?.nextWorkoutDetail {
                                Text(detail).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                ring
                Label("\(streak)-day streak", systemImage: "flame.fill").font(.caption.weight(.semibold)).foregroundStyle(.orange)
                if let score = entry.snapshot?.readinessScore {
                    Text("Readiness \(score)").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 8)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(progress >= 1 ? Color.green : Color.accentColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(Int(minutes))").font(.title3.weight(.semibold)).monospacedDigit()
                Text("of \(goal)").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(width: 64, height: 64)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Int(minutes)) of \(goal) minutes today")
    }
}
