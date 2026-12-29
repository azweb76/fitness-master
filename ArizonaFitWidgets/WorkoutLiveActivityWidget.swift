import ActivityKit
import SwiftUI
import WidgetKit

struct WorkoutLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenView(title: context.attributes.workoutTitle, state: context.state, isStale: context.isStale)
                .padding()
                .activityBackgroundTint(Color(.systemBackground).opacity(0.6))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(spacing: 2) {
                        Image(systemName: context.state.symbol)
                            .font(.title2)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.tint)
                        if let bpm = context.state.heartRate {
                            Text("♥ \(bpm)").font(.caption2.monospacedDigit()).foregroundStyle(.red)
                        }
                    }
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
                        if let zone = context.state.targetZone {
                            ZoneStatusLabel(zone: zone, isStale: context.isStale)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        if context.state.openRound == nil {
                            ProgressView(value: Double(context.state.setsDone), total: Double(max(context.state.setsTotal, 1)))
                        }
                        ControlButtons(state: context.state)
                    }
                }
            } compactLeading: {
                if let zone = context.state.targetZone {
                    ZoneStatusLabel(zone: zone, isStale: context.isStale, presentation: .compact)
                } else {
                    Image(systemName: context.state.isResting ? "pause.circle" : context.state.symbol)
                        .symbolRenderingMode(.hierarchical)
                }
            } compactTrailing: {
                TimerText(state: context.state)
                    .monospacedDigit()
                    .frame(maxWidth: 48)
            } minimal: {
                if let zone = context.state.targetZone {
                    ZoneStatusLabel(zone: zone, isStale: context.isStale, presentation: .minimal)
                } else {
                    Image(systemName: context.state.symbol)
                }
            }
        }
    }
}

private struct LockScreenView: View {
    let title: String
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: state.symbol)
                .font(.largeTitle)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    if let bpm = state.heartRate {
                        Label("\(bpm)", systemImage: "heart.fill")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.red)
                    }
                }
                Text(state.exerciseName).font(.headline).lineLimit(1)
                Text(state.isPaused ? "Paused" : state.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                if let zone = state.targetZone { ZoneStatusLabel(zone: zone, isStale: isStale) }
                if state.openRound == nil {
                    ProgressView(value: Double(state.setsDone), total: Double(max(state.setsTotal, 1)))
                }
                ControlButtons(state: state).padding(.top, 4)
            }
            Spacer(minLength: 8)
            TimerText(state: state)
                .font(.title.weight(.semibold).monospacedDigit())
        }
    }
}

private struct ZoneStatusLabel: View {
    enum Presentation { case expanded, compact, minimal }

    let zone: WorkoutActivityAttributes.ContentState.Zone
    let isStale: Bool
    var presentation = Presentation.expanded

    private var level: WorkoutActivityAttributes.ContentState.Zone.Level? { isStale ? nil : zone.level }

    private var title: LocalizedStringKey {
        switch level {
        case .inZone: "In Zone \(zone.number)"
        case .below: "Below Zone \(zone.number)"
        case .above: "Above Zone \(zone.number)"
        case nil: "Zone \(zone.number) · Waiting for heart rate"
        }
    }

    private var icon: String {
        switch level {
        case .inZone: "checkmark.circle.fill"
        case .below: "arrow.down.circle.fill"
        case .above: "arrow.up.circle.fill"
        case nil: "heart"
        }
    }

    private var compactTitle: LocalizedStringKey {
        switch level {
        case .inZone: "In Z\(zone.number)"
        case .below: "Below Z\(zone.number)"
        case .above: "Above Z\(zone.number)"
        case nil: "No HR"
        }
    }

    var body: some View {
        Group {
            switch presentation {
            case .expanded:
                Label(title, systemImage: icon)
            case .compact:
                ViewThatFits(in: .horizontal) {
                    Text(compactTitle)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: icon)
                }
            case .minimal:
                Image(systemName: icon)
            }
        }
        .font(presentation == .minimal ? .body : .caption.weight(.semibold))
        .lineLimit(1)
        .foregroundStyle(level == .inZone ? Color.green : level == nil ? Color.secondary : Color.orange)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
    }
}

/// Skip rest / +30 s while resting; pause or resume otherwise. Each runs in the app without opening it.
private struct ControlButtons: View {
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 8) {
            if state.isPaused {
                Button(intent: WorkoutCommandIntent(.resume)) { Label("Resume", systemImage: "play.fill") }
            } else if state.isResting {
                Button(intent: WorkoutCommandIntent(.skipRest)) { Label("Skip rest", systemImage: "forward.fill") }
                Button(intent: WorkoutCommandIntent(.addRest)) { Label("+30 s", systemImage: "plus") }
            } else {
                Button(intent: WorkoutCommandIntent(.pause)) { Label("Pause", systemImage: "pause.fill") }
            }
        }
        .font(.caption.weight(.semibold))
        .buttonStyle(.bordered)
        .tint(.accentColor)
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
        } else if let round = state.openRound {
            Text("R\(round)")
                .accessibilityLabel(Text("Round \(round)"))
        } else {
            Text("\(state.setsDone)/\(state.setsTotal)")
        }
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
