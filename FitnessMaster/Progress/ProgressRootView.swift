import SwiftUI

struct ProgressRootView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DesignTokens.spaceMD) {
                    ComingSoonCard(
                        symbol: "chart.line.uptrend.xyaxis",
                        title: "Trends",
                        detail: "Benchmarks, streaks and personal records will chart here."
                    )
                }
                .padding(DesignTokens.spaceMD)
            }
            .background(DesignTokens.groupedBackground.ignoresSafeArea())
            .navigationTitle("Progress")
        }
    }
}
