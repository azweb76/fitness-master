import SwiftUI

struct TodayProgressHeader: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let log: TrainingLog
    let now: Date
    let goal: Int

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DesignTokens.spaceSM))
            : AnyLayout(HStackLayout(alignment: .top, spacing: DesignTokens.spaceMD))
        let fasting = training.allowsOwnerServices && app.fasting.state.isEnabled
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            layout {
                workoutProgress
                if training.allowsOwnerServices {
                    TodayHydrationProgress(now: now, compact: fasting && !dynamicTypeSize.isAccessibilitySize)
                }
                if fasting { TodayFastingProgress(store: app.fasting) }
            }
            if fasting {
                Divider()
                FastingTimerButton(store: app.fasting)
            }
        }
        .fmCard()
    }

    private var workoutProgress: some View {
        let minutes = log.minutes(on: now)
        let streak = log.streakStatus(now: now)
        return TodayGoalTile(title: "Activity", progress: minutes / Double(max(1, goal)),
                             pastGoalLabel: Int(minutes) > max(1, goal) ? String(localized: "Past your daily goal") : nil) {
            Text("\(Int(minutes).formatted()) of \(goal.formatted()) min today")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            if streak.days > 0 {
                Label("\(streak.days.formatted())-day streak", systemImage: "flame.fill")
                    .font(.caption)
                    .foregroundStyle(DesignTokens.partial)
            }
        }
    }
}

struct TodayGoalTile<Detail: View>: View {
    @ScaledMetric(relativeTo: .subheadline) private var ringSize = 24

    let title: LocalizedStringKey
    let progress: Double?
    var innerProgress: Double? = nil
    var progressColor: Color? = nil
    var innerProgressColor: Color? = nil
    /// Where you should be by now, as a dot on the ring (0 to 1); nil for no dot.
    var marker: Double? = nil
    /// What VoiceOver says for the dot, since the ring itself is hidden from it.
    var markerLabel: String? = nil
    /// What VoiceOver says once you've gone past the goal. The ring shows a plus whenever this is set.
    var pastGoalLabel: String? = nil
    @ViewBuilder let detail: Detail

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
            HStack(spacing: DesignTokens.spaceXS) {
                GoalRing(progress: progress, innerProgress: innerProgress,
                         progressColor: progressColor, innerProgressColor: innerProgressColor, marker: marker,
                         isPastGoal: pastGoalLabel != nil)
                    .frame(width: ringSize, height: ringSize)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            detail
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .modifier(OptionalAccessibilityValue(value: spokenValue))
    }

    private var spokenValue: String? {
        let parts = [pastGoalLabel, markerLabel].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

private struct OptionalAccessibilityValue: ViewModifier {
    let value: String?

    func body(content: Content) -> some View {
        if let value {
            content.accessibilityValue(Text(value))
        } else {
            content
        }
    }
}

/// Where a ring's marker dot sits: on the ring's center line, clockwise from the top.
enum RingMarker {
    static func point(fraction: Double, in size: CGSize) -> CGPoint {
        let clamped = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        let radius = min(size.width, size.height) / 2
        let angle = clamped * 2 * Double.pi - Double.pi / 2
        return CGPoint(x: size.width / 2 + radius * cos(angle), y: size.height / 2 + radius * sin(angle))
    }
}

private struct GoalRing: View {
    let progress: Double?
    let innerProgress: Double?
    let progressColor: Color?
    let innerProgressColor: Color?
    let marker: Double?
    /// A full ring looks the same at the goal and past it, so past it there's a plus in the middle.
    let isPastGoal: Bool

    /// Wider than the ring's line so it shows over the filled arc and the empty track alike.
    private let markerSize: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 4)
            if innerProgressColor != nil {
                Circle()
                    .stroke(Color.secondary.opacity(0.2), lineWidth: 2)
                    .padding(5)
            }
            if let innerProgress, innerProgress > 0 {
                Circle()
                    .trim(from: 0, to: min(innerProgress, 1))
                    .stroke(innerProgressColor ?? Color.gray.opacity(0.4),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(5)
            }
            if let progress, progress > 0 {
                Circle()
                    .trim(from: 0, to: min(progress, 1))
                    .stroke(progressColor ?? (progress >= 1 ? DesignTokens.complete : DesignTokens.accent),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            if isPastGoal {
                GeometryReader { proxy in
                    Image(systemName: "plus")
                        .resizable()
                        .scaledToFit()
                        .fontWeight(.black)
                        .foregroundStyle(progressColor ?? DesignTokens.complete)
                        .frame(width: proxy.size.width * 0.36, height: proxy.size.height * 0.36)
                        .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                }
            }
            if let marker {
                GeometryReader { proxy in
                    Circle()
                        .fill(Color.primary)
                        .overlay(Circle().stroke(DesignTokens.secondaryGroupedBackground, lineWidth: 1.5))
                        .frame(width: markerSize, height: markerSize)
                        .position(RingMarker.point(fraction: marker, in: proxy.size))
                }
            }
        }
    }
}
