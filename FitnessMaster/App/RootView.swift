import SwiftUI

struct RootView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if training.data.hasCompletedOnboarding {
                MainTabView()
            } else {
                OnboardingFlowView()
            }
        }
        .tint(DesignTokens.accent)
        .fullScreenCover(item: $app.activeWorkout) { request in
            ActiveWorkoutView(
                plan: request.plan,
                units: training.profile.units,
                history: { training.log.lastSets(of: $0) },
                onClose: { engine in
                    if let engine {
                        app.finish(engine, programSessionID: request.programSessionID, kind: request.kind,
                                   challengeDay: request.challengeDay)
                    }
                    app.activeWorkout = nil
                })
        }
        .fullScreenCover(item: $app.benchmark) { request in
            BenchmarkFlowView(request: request) { app.benchmark = nil }
                .environmentObject(app)
                .environmentObject(training)
                .environmentObject(health)
        }
        .task(id: scenePhase) {
            if scenePhase == .active {
                await health.refresh()
                await app.refreshReminder()
            }
        }
        .task { await SiriIndexing.indexExercises() }
    }
}

struct MainTabView: View {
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
    }
}

/// Shared empty-state card.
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
