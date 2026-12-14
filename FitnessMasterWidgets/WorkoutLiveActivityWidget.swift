import ActivityKit
import SwiftUI
import WidgetKit

struct WorkoutLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenView(title: context.attributes.workoutTitle, state: context.state)
                .padding()
                .activityBackgroundTint(Color(.systemBackground).opacity(0.6))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.symbol)
                        .font(.title2)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.tint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimerText(state: context.state)
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: 80)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(context.state.exerciseName).font(.headline).lineLimit(1)
                        Text(context.state.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(value: Double(context.state.setsDone), total: Double(max(context.state.setsTotal, 1)))
                }
            } compactLeading: {
                Image(systemName: context.state.isResting ? "pause.circle" : context.state.symbol)
                    .symbolRenderingMode(.hierarchical)
            } compactTrailing: {
                TimerText(state: context.state)
                    .monospacedDigit()
                    .frame(maxWidth: 48)
            } minimal: {
                Image(systemName: context.state.symbol)
            }
        }
    }
}

private struct LockScreenView: View {
    let title: String
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: state.symbol)
                .font(.largeTitle)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(state.exerciseName).font(.headline).lineLimit(1)
                Text(state.isPaused ? "Paused" : state.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                ProgressView(value: Double(state.setsDone), total: Double(max(state.setsTotal, 1)))
            }
            Spacer(minLength: 8)
            TimerText(state: state)
                .font(.title.weight(.semibold).monospacedDigit())
        }
    }
}

/// Live countdown when there's a timer; set count otherwise.
private struct TimerText: View {
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        if state.isPaused, let remaining = state.pausedRemaining {
            Text(Self.clock(remaining))
        } else if let end = state.timerEnd, end > Date() {
            Text(timerInterval: Date()...end, countsDown: true)
                .multilineTextAlignment(.trailing)
        } else {
            Text("\(state.setsDone)/\(state.setsTotal)")
        }
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
