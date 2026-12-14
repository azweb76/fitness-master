import SwiftUI

struct TrainView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DesignTokens.spaceMD) {
                    ComingSoonCard(
                        symbol: "figure.strengthtraining.traditional",
                        title: "Workouts",
                        detail: "Guided sessions and your plan library live here."
                    )
                }
                .padding(DesignTokens.spaceMD)
            }
            .background(DesignTokens.groupedBackground.ignoresSafeArea())
            .navigationTitle("Train")
        }
    }
}
