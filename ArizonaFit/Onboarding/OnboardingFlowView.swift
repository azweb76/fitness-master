import SwiftUI

/// Introduction, equipment, and optional Apple Health setup.
struct OnboardingFlowView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var health: HealthService

    private enum Page: Int, CaseIterable { case welcome, setup, health, ready }

    @State private var page: Page = .welcome
    @State private var profile = TrainingProfile()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TabView(selection: $page) {
                    welcome.tag(Page.welcome)
                    setup.tag(Page.setup)
                    healthPage.tag(Page.health)
                    ready.tag(Page.ready)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
            }
            .background(DesignTokens.groupedBackground.ignoresSafeArea())
        }
    }

    // MARK: Pages

    private var welcome: some View {
        OnboardingPage(symbol: "figure.strengthtraining.traditional", title: "Arizona Fit",
                       detail: "Build workouts, schedule them in your plans, and track your progress.") {
            next(.setup)
        }
    }

    private var setup: some View {
        OnboardingPage(symbol: "dumbbell.fill", title: "Your setup",
                       detail: "Plans use only what you have.") {
            VStack(spacing: DesignTokens.spaceSM) {
                Toggle("I have dumbbells", isOn: Binding(
                    get: { profile.equipment.contains(.dumbbells) },
                    set: { has in
                        if has { profile.equipment.insert(.dumbbells) } else { profile.equipment.remove(.dumbbells) }
                    }))
                Toggle("Low impact", isOn: $profile.lowImpact)
                Toggle("Low spinal load", isOn: $profile.lowSpinalLoad)
                Picker("Units", selection: $profile.units) {
                    Text("lb · mi").tag(UnitSystem.imperial)
                    Text("kg · km").tag(UnitSystem.metric)
                }
                .pickerStyle(.segmented)
            }
            .fmCard()
        } action: {
            next(training.allowsOwnerServices ? .health : .ready)
        }
    }

    private var healthPage: some View {
        OnboardingPage(symbol: "heart.fill", title: "Apple Health",
                       detail: "Optional. Arizona Fit can read steps, resting heart rate and workouts from the Workout app (they count toward your goal), and save your workouts to Health. Nothing leaves your device.",
                       actionTitle: health.isAvailable ? "Connect Health" : "Continue") {
            Button("Not now") { next(.ready) }
                .padding(.top, DesignTokens.spaceXS)
        } action: {
            Task {
                await health.requestAccess()
                next(.ready)
            }
        }
    }

    private var ready: some View {
        OnboardingPage(symbol: "calendar", title: "Ready to train",
                       detail: "Create your first workout and add it to a plan when you’re ready.",
                       actionTitle: "Get started") {
            if training.completeOnboarding(profile: profile) { app.selectedTab = .train }
        }
    }

    private func next(_ page: Page) {
        withAnimation { self.page = page }
    }


}

struct OnboardingPage<Extra: View>: View {
    let symbol: String
    let title: String
    let detail: String
    let actionTitle: String
    let extra: () -> Extra
    let action: () -> Void

    init(symbol: String, title: String, detail: String, actionTitle: String = "Continue",
         @ViewBuilder extra: @escaping () -> Extra, action: @escaping () -> Void) {
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.actionTitle = actionTitle
        self.extra = extra
        self.action = action
    }

    var body: some View {
        ScrollView {
            VStack(spacing: DesignTokens.spaceLG) {
                Spacer(minLength: DesignTokens.spaceXL)
                Image(systemName: symbol)
                    .font(.system(size: 64))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(DesignTokens.accent)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(title))
                    .font(DesignTokens.TypeStyle.hero)
                    .multilineTextAlignment(.center)
                Text(LocalizedStringKey(detail))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                extra()
                Button(action: action) {
                    Text(LocalizedStringKey(actionTitle)).font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Spacer(minLength: DesignTokens.spaceXL * 2)
            }
            .padding(.horizontal, DesignTokens.spaceLG)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
    }
}

extension OnboardingPage where Extra == EmptyView {
    init(symbol: String, title: String, detail: String, actionTitle: String = "Continue", action: @escaping () -> Void) {
        self.init(symbol: symbol, title: title, detail: detail, actionTitle: actionTitle, extra: { EmptyView() }, action: action)
    }
}
