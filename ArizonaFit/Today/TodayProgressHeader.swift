import SwiftUI

struct TodayProgressHeader: View {
    @EnvironmentObject private var app: AppModel
    @ScaledMetric(relativeTo: .headline) private var ringSize = 48
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let log: TrainingLog
    let now: Date
    let goal: Int
    let weeklyGoal: Int

    var body: some View {
        let minutes = log.minutes(on: now)
        let streak = log.streakStatus(now: now)
        let week = TodayWeekProgress(log: log, now: now, goal: weeklyGoal)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DesignTokens.spaceXS))
            : AnyLayout(HStackLayout(spacing: DesignTokens.spaceSM))
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            layout {
                GoalRing(progress: minutes / Double(max(1, goal)))
                    .frame(width: ringSize, height: ringSize)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                    Text("\(Int(minutes).formatted()) of \(goal.formatted()) min today").font(.headline).monospacedDigit()
                    ViewThatFits(in: .horizontal) {
                        HStack { streakLabels(streak) }
                        VStack(alignment: .leading) { streakLabels(streak) }
                    }
                    .font(.subheadline)
                }
            }
            Divider()
            Button { app.selectedTab = .progress } label: {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                    HStack {
                        Text("This week").font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    Text("\(week.days.formatted()) of \(week.goal.formatted()) active days").font(.subheadline).foregroundStyle(.secondary)
                    ProgressView(value: Double(min(week.days, week.goal)), total: Double(week.goal))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens Progress")
            }
            .buttonStyle(.plain)
        }
        .fmCard()
    }

    @ViewBuilder
    private func streakLabels(_ streak: StreakStatus) -> some View {
        Label("\(streak.days.formatted())-day streak", systemImage: "flame.fill")
            .foregroundStyle(DesignTokens.partial)
        if streak.shields > 0 {
            Label("\(streak.shields.formatted()) streak shields", systemImage: "shield.fill")
                .foregroundStyle(.secondary)
        }
    }
}

struct GoalRing: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 6)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(progress >= 1 ? DesignTokens.complete : DesignTokens.accent,
                        style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}
