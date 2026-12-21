import SwiftUI

struct TodayProgressHeader: View {
    let log: TrainingLog
    let now: Date
    let goal: Int

    var body: some View {
        workoutProgress.fmCard()
    }

    private var workoutProgress: some View {
        let minutes = log.minutes(on: now)
        let streak = log.streakStatus(now: now)
        return TodayGoalTile(title: "Daily activity goal", progress: minutes / Double(max(1, goal))) {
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
    @ViewBuilder let detail: Detail

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
            HStack(spacing: DesignTokens.spaceXS) {
                GoalRing(progress: progress)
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
    }
}

private struct GoalRing: View {
    let progress: Double?

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 4)
            if let progress, progress > 0 {
                Circle()
                    .trim(from: 0, to: min(progress, 1))
                    .stroke(progress >= 1 ? DesignTokens.complete : DesignTokens.accent,
                            style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
    }
}
