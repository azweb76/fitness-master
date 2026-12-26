import SwiftUI
import WidgetKit

struct FastingComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchFastingSnapshot.complicationKind, provider: FastingProvider()) { entry in
            FastingComplicationView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Arizona Fit Fasting")
        .description("Your current fast and weekly fasting progress.")
        .supportedFamilies([.accessoryCircular, .accessoryInline, .accessoryRectangular])
    }
}

private struct FastingEntry: TimelineEntry {
    let date: Date
    let snapshot: WatchFastingSnapshot?
}

private struct FastingProvider: TimelineProvider {
    func placeholder(in context: Context) -> FastingEntry {
        let now = Date()
        let preview = WatchFastingSnapshot(revision: 0, isEnabled: true,
                                           startedAt: now - 6 * 3600, goalDate: now + 6 * 3600,
                                           weeklyGoal: 2, completedThisWeek: 1,
                                           week: Calendar.current.dateInterval(of: .weekOfYear, for: now))
        return FastingEntry(date: now, snapshot: preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (FastingEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : FastingEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FastingEntry>) -> Void) {
        let now = Date()
        let snapshot = snapshot
        let entries = (snapshot?.complicationDates(startingAt: now) ?? [now]).map {
            FastingEntry(date: $0, snapshot: snapshot)
        }
        completion(Timeline(entries: entries, policy: .never))
    }

    private var snapshot: WatchFastingSnapshot? {
        WatchFastingSnapshot.load(from: UserDefaults(suiteName: WatchWidgetSnapshot.appGroup))
    }
}

private struct FastingComplicationView: View {
    let entry: FastingEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot = entry.snapshot, snapshot.isEnabled {
            let count = snapshot.completedCount(at: entry.date)
            let goal = snapshot.weeklyGoal
            switch family {
            case .accessoryCircular:
                Gauge(value: snapshot.activeProgress(at: entry.date) ?? min(1, Double(count) / Double(goal))) {
                    Text("Fasting")
                } currentValueLabel: {
                    if let progress = snapshot.activeProgress(at: entry.date), let start = snapshot.startedAt {
                        if progress >= 1 {
                            Text(start, style: .timer)
                                .font(.system(size: 10, weight: .semibold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                        } else {
                            Image(systemName: "hourglass")
                        }
                    } else {
                        Text("\(count)/\(goal)")
                    }
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .accessibilityValue(status(snapshot))
            case .accessoryInline:
                status(snapshot)
            default:
                VStack(alignment: .leading, spacing: 2) {
                    Label("Fasting", systemImage: "hourglass").font(.headline).widgetAccentable()
                    if snapshot.activeInterval != nil {
                        status(snapshot).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Text("\(count) of \(goal) this week")
                }
                .font(.caption)
            }
        } else if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "hourglass")
            }
            .accessibilityLabel("Fasting")
        } else {
            Text("Fasting")
        }
    }

    private func status(_ snapshot: WatchFastingSnapshot) -> Text {
        if let interval = snapshot.activeInterval {
            if entry.date >= interval.upperBound {
                let elapsed = Text(interval.lowerBound, style: .timer)
                return Text("\(elapsed) · Goal reached")
            }
            let countdown = Text(timerInterval: interval, countsDown: true)
            return Text("\(countdown) left")
        }
        return Text("\(snapshot.completedCount(at: entry.date)) of \(snapshot.weeklyGoal) fasts")
    }
}
