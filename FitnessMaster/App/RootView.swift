import SwiftUI

struct RootView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        TabView(selection: $app.selectedTab) {
            TodayView()
                .tabItem { Label("Today", systemImage: "sun.max.fill") }
                .tag(AppTab.today)

            TrainView()
                .tabItem { Label("Train", systemImage: "figure.strengthtraining.traditional") }
                .tag(AppTab.train)

            ProgressRootView()
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(AppTab.progress)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
        }
        .tint(DesignTokens.accent)
    }
}

/// Shared placeholder for screens still in design.
struct ComingSoonCard: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            Label(title, systemImage: symbol)
                .font(DesignTokens.TypeStyle.title)
                .symbolRenderingMode(.hierarchical)
            Text(detail)
                .font(DesignTokens.TypeStyle.body)
                .foregroundStyle(.secondary)
        }
        .fmCard()
    }
}
