import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var household: HouseholdStore
    @EnvironmentObject private var health: HealthService
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var intents = IntentRouter.shared
    @State private var showingFeedback = false
    @State private var siriDraftRequest: SiriTrainingDraftRequest?
    @State private var sceneID = UUID()
    @AppStorage("hasSeenTour") private var hasSeenTour = false

    var body: some View {
        Group {
            if training.loadFailed {
                TrainingRecoveryView()
            } else if app.workoutRecovery != .none {
                WorkoutRecoveryView().id(household.active.id)
            } else if training.data.hasCompletedOnboarding {
                MainTabView().id(household.active.id)
            } else {
                OnboardingFlowView().id(household.active.id)
                    // A new household member can switch back before finishing setup.
                    .overlay(alignment: .topTrailing) { PersonSwitcher().padding() }
            }
        }
        .tint(DesignTokens.accent)
        .trainingSaveAlert(training, enabled: app.activeWorkout == nil && app.benchmark == nil)
        .alert("Couldn’t update people", isPresented: Binding(
            get: { household.saveError != nil }, set: { if !$0 { household.saveError = nil } })) {
            Button("OK") { household.saveError = nil }
        } message: {
            if let error = household.saveError { Text(error) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in showingFeedback = true }
        .sheet(isPresented: $showingFeedback) { FeedbackView() }
        .sheet(item: $siriDraftRequest) { request in
            AITrainingDraftView(mode: request.mode, siriRequest: request)
        }
        .fullScreenCover(isPresented: Binding(
            get: { training.data.hasCompletedOnboarding && !hasSeenTour && app.workoutRecovery == .none &&
                   app.activeWorkout == nil && app.benchmark == nil },
            set: { if !$0 { hasSeenTour = true } })) {
            AppTourView { hasSeenTour = true }
        }
        .onChange(of: app.activeWorkout?.id, initial: true) { _, _ in
            if scenePhase == .active { app.claimWorkoutPresentation(for: sceneID) }
        }
        .fullScreenCover(item: Binding(
            get: { app.workoutPresenter == sceneID ? app.activeWorkout : nil },
            set: { _ in })) { request in
            ActiveWorkoutView(
                plan: request.plan,
                initialEngine: app.resumedWorkout?.pausedEngine(),
                units: training.profile.units,
                startImmediately: request.skipPreview,
                heartRate: training.allowsOwnerServices ? app.heartRate : nil,
                watchControls: training.allowsOwnerServices ? .init(connector: app.watch, workoutID: request.id) : nil,
                readiness: app.workoutReadiness,
                history: { training.log.lastSets(of: $0) },
                historyFeedback: { exerciseID in
                    guard let workout = training.log.lastWorkout(containing: exerciseID) else { return nil }
                    return training.data.workoutFeedback[workout.id]?.feedback
                },
                feedbackWorkoutID: request.id,
                sourceWorkoutID: request.workoutSource?.customID ?? request.equipmentSource?.plan.id ?? request.plan.id,
                workingWeights: training.profile.workingWeights,
                prefersSavedInputs: request.prefersSavedInputs ?? false,
                waterEveryMinutes: request.waterEveryMinutes,
                equipmentLocations: training.profile.equipmentLocations,
                equipmentLocationID: request.equipmentLocationID,
                equipmentProfileID: household.active.id,
                equipmentCanStart: request.equipmentCanStart ?? true,
                equipmentChanges: request.equipmentChanges ?? [],
                selectEquipmentLocation: { id in app.selectWorkoutEquipment(id, requestID: request.id) },
                movementFlags: request.equipmentSource.map { training.profile.movementFlags(for: $0.plan) } ?? [],
                previewProfile: training.profile,
                usesOriginalMovements: request.useOriginalMovements ?? false,
                selectOriginalMovements: { enabled in app.selectOriginalMovements(enabled, requestID: request.id) },
                soreSpotChanges: request.soreSpotChanges,
                lowImpactChanges: request.lowImpactChanges,
                spinalLoadChanges: request.spinalLoadChanges ?? [],
                isBenchmark: request.kind == .benchmark,
                zoneRange: request.zoneRange,
                maxHeartRate: app.workoutMaxHeartRate,
                initialUnavailableDuration: request.unavailableDurationMinutes,
                initialDuration: request.durationSelection,
                isChallenge: request.challengeDay != nil,
                selectDuration: { minutes in app.selectWorkoutDuration(minutes, requestID: request.id) },
                checkpoint: { engine, date in
                    let current = app.activeWorkout ?? request
                    guard current.id == request.id else { return nil }
                    return app.checkpointWorkout(engine, request: current, at: date)
                },
                checkpointInBackground: { engine, date in
                    guard let current = app.activeWorkout, current.id == request.id else { return nil }
                    return await app.checkpointWorkoutInBackground(engine, request: current, at: date)
                },
                saveFinished: { engine in
                    let current = app.activeWorkout ?? request
                    guard current.id == request.id else {
                        return .failed(String(localized: "Workout details were unavailable."))
                    }
                    return await app.saveFinishedWorkout(engine, request: current)
                },
                remainingSession: { app.remainingSession(after: request) },
                onClose: { engine in
                    if engine == nil { app.discardWorkout() }
                    else { app.activeWorkout = nil }
                })
            .id(request.id)
            .trainingSaveAlert(training)
            .onDisappear {
                // A window can close while the workout is open. The checkpoint remains available.
                if app.workoutPresenter == sceneID, app.activeWorkout?.id == request.id {
                    app.activeWorkout = nil
                }
            }
        }
        .fullScreenCover(item: $app.benchmark) { request in
            BenchmarkFlowView(request: request) { app.benchmark = nil }
                .environmentObject(app)
                .environmentObject(training)
                .environmentObject(health)
                .trainingSaveAlert(training)
        }
        .onChange(of: training.generation) { _, _ in
            app.refreshWorkoutRecovery()
            advancePlanIfReady()
        }
        .onChange(of: app.workoutRecovery) { _, _ in app.refreshWidgets() }
        .onChange(of: health.maxHeartRate) { _, _ in app.watch.pushContext() }
        .onChange(of: training.profile.exerciseTargetDefaults) { _, _ in app.watch.pushContext() }
        .onChange(of: app.activeWorkout == nil && app.benchmark == nil && app.workoutRecovery == .none) { _, ready in
            if ready { advancePlanIfReady() }
        }
        .task(id: scenePhase) {
            if scenePhase == .active {
                if app.activeWorkout == nil {
                    WorkoutLiveActivity.endOrphanedActivities()
                }
                app.watch.pushContext()
                if app.fasting.state.isEnabled { app.fasting.refreshReminders() }
                app.claimWorkoutPresentation(for: sceneID)
                training.retryWatchWorkouts()
                advancePlanIfReady()
                let generation = training.generation
                if training.allowsOwnerServices {
                    await health.refreshNutrition()
                    await health.refresh()
                    if training.canSync(generation), app.activeWorkout == nil {
                        await health.requestNewTypesIfNeeded()
                    }
                    if training.canSync(generation) { await app.insights.load() }
                }
                app.refreshWidgets()
                await app.refreshReminder()
                await app.cloud.sync()
                advancePlanIfReady()
                app.watch.pushContext()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            advancePlanIfReady()
            app.objectWillChange.send()
            app.refreshWidgets()
            app.watch.pushContext()
            Task {
                if scenePhase == .active, training.allowsOwnerServices { await health.refreshNutrition() }
                await app.refreshReminder()
            }
        }
        .task(id: training.generation) {
            training.startXPDecayIfNeeded()
            await app.saveInterruptedGames()
        }
        .onChange(of: training.data.hasCompletedOnboarding) { _, _ in training.startXPDecayIfNeeded() }
        .task { await SiriIndexing.indexExercises() }
        .onChange(of: intents.pending, initial: true) { _, request in
            guard let request else { return }
            intents.pending = nil
            switch request {
            case .startTodaysWorkout: app.startTodaysWorkout()
            case .openTrainingReminder(let sessionID): app.startTodaysWorkout(matching: sessionID)
            case .showToday: app.selectedTab = .today
            case .draftTraining(let request): siriDraftRequest = request
            }
        }
    }

    private func advancePlanIfReady() {
        guard scenePhase == .active, app.activeWorkout == nil, app.benchmark == nil,
              app.workoutRecovery == .none else { return }
        training.advanceCalendarPlanIfNeeded(goalMinutes: app.dailyGoalMinutes)
    }
}

/// Tab bar on iPhone; sidebar on iPad in regular width.
struct MainTabView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        // Larger iPhones turn regular-width when held sideways. Switching layouts there would rebuild
        // every tab and close an open game, so iPhones keep the tab bar in any orientation.
        if MainTabView.usesSidebar(horizontalSizeClass: horizontalSizeClass, idiom: UIDevice.current.userInterfaceIdiom) {
            NavigationSplitView {
                List(selection: Binding<AppTab?>(
                    get: { app.selectedTab },
                    set: { if let tab = $0 { app.selectedTab = tab } })) {
                    ForEach(AppTab.allCases) { tab in
                        Label(tab.title, systemImage: tab.symbol).tag(tab)
                    }
                }
                .navigationTitle("Arizona Fit")
            } detail: {
                content(for: app.selectedTab)
            }
        } else {
            TabView(selection: $app.selectedTab) {
                ForEach(AppTab.allCases) { tab in
                    content(for: tab)
                        .tabItem { Label(tab.title, systemImage: tab.symbol) }
                        .tag(tab)
                }
            }
        }
    }

    static func usesSidebar(horizontalSizeClass: UserInterfaceSizeClass?, idiom: UIUserInterfaceIdiom) -> Bool {
        horizontalSizeClass == .regular && idiom != .phone
    }

    @ViewBuilder
    private func content(for tab: AppTab) -> some View {
        switch tab {
        case .today: TodayView()
        case .train: TrainView()
        case .progress: ProgressRootView()
        case .settings: SettingsView()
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
            Label(LocalizedStringKey(title), systemImage: symbol)
                .font(DesignTokens.TypeStyle.title)
                .symbolRenderingMode(.hierarchical)
            Text(LocalizedStringKey(detail))
                .font(DesignTokens.TypeStyle.body)
                .foregroundStyle(.secondary)
        }
        .fmCard()
    }
}
