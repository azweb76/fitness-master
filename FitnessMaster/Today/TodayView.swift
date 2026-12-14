import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DesignTokens.spaceMD) {
                    ComingSoonCard(
                        symbol: "target",
                        title: "Today's plan",
                        detail: "Your \(app.dailyGoalMinutes)-minute session will appear here."
                    )
                    ComingSoonCard(
                        symbol: "flame.fill",
                        title: "Streak",
                        detail: "Train on your goal most days to build a streak."
                    )
                }
                .padding(DesignTokens.spaceMD)
            }
            .background(DesignTokens.groupedBackground.ignoresSafeArea())
            .navigationTitle("Today")
        }
    }
}
