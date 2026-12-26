import SwiftUI
import WidgetKit

@main
struct ArizonaFitWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        GoalComplication()
        FastingComplication()
    }
}

struct GoalEntry: TimelineEntry {
    let date: Date
    let snapshot: WatchWidgetSnapshot?
}

/// Reads what the watch app last wrote; redraws at midnight so the ring starts the new day empty.
struct GoalProvider: TimelineProvider {
    func placeholder(in context: Context) -> GoalEntry {
        GoalEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (GoalEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GoalEntry>) -> Void) {
        let now = Date()
        let midnight = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400 + 60)
        completion(Timeline(entries: [entry(at: now), entry(at: midnight)], policy: .after(midnight)))
    }

    private func entry(at date: Date) -> GoalEntry {
        let stored = WatchWidgetSnapshot.load(from: UserDefaults(suiteName: WatchWidgetSnapshot.appGroup))
        return GoalEntry(date: date, snapshot: stored?.resolved(now: date))
    }
}

/// Daily goal ring, streak and next workout: circular, corner, inline and Smart Stack (rectangular).
struct GoalComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchWidgetSnapshot.complicationKind, provider: GoalProvider()) { entry in
            GoalComplicationView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Arizona Fit")
        .description("Today's goal, your streak and the next workout.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
    }
}

struct GoalComplicationView: View {
    let entry: GoalEntry
    @Environment(\.widgetFamily) private var family

    private var today: WatchToday? { entry.snapshot?.today }
    private var progress: Double { today?.progress ?? 0 }
    private var minutesText: String { "\(Int((today?.minutes ?? 0).rounded()))" }

    var body: some View {
        switch family {
        case .accessoryCircular where today == nil:
            // No shared data (App Group off on a free team): a plain launcher.
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "figure.strengthtraining.functional").font(.title3)
            }
        case .accessoryCircular:
            Gauge(value: progress) {
                Image(systemName: "figure.strengthtraining.functional")
            } currentValueLabel: {
                Text(minutesText)
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .widgetLabel { Text("\(today?.streak ?? 0)-day streak") }
        case .accessoryCorner:
            Image(systemName: "flame.fill")
                .font(.title3)
                .widgetLabel {
                    Gauge(value: progress) { Text("Goal") }
                        .gaugeStyle(.accessoryLinearCapacity)
                }
        case .accessoryInline:
            Text(inlineText)
        default:
            rectangular
        }
    }

    private var inlineText: String {
        guard let today else { return "Arizona Fit" }
        return "\(minutesText)/\(today.goalMinutes) min · \(today.streak)🔥"
    }

    private var rectangular: some View {
        HStack(spacing: 8) {
            Gauge(value: progress) { EmptyView() } currentValueLabel: { Text(minutesText) }
                .gaugeStyle(.accessoryCircularCapacity)
            VStack(alignment: .leading, spacing: 1) {
                Text(today.map { "\(minutesText) of \($0.goalMinutes) min" } ?? "Arizona Fit")
                    .font(.headline)
                    .widgetAccentable()
                Label("\(today?.streak ?? 0)-day streak", systemImage: "flame.fill")
                    .font(.caption)
                if let next = entry.snapshot?.nextTitle {
                    Text("Next: \(next)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else if today == nil {
                    Text("Open the app to sync").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
