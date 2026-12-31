import SwiftUI

/// A short first-run tour of what Arizona Fit does. Shown once after setup, and from Settings.
struct AppTourView: View {
    /// Called when the person finishes or skips; nil when pushed (then Back closes it).
    let onDone: (() -> Void)?
    @State private var page = 0
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private struct Page: Identifiable {
        var symbol: String
        var title: String
        var text: String
        var id: String { title }
    }

    private let pages: [Page] = [
        Page(symbol: "sun.max.fill", title: "Today",
             text: "Your daily goal ring, streak and readiness score, plus the next workout in your plan. Any workout counts, including the Workout app."),
        Page(symbol: "figure.strengthtraining.traditional", title: "Guided workouts",
             text: "One exercise at a time with timers, rest and form tips. Set targets are ready to log, and weight suggestions use your history and readiness."),
        Page(symbol: "applewatch", title: "Apple Watch",
             text: "Train from your wrist with rest timers and taps, or stream heart rate to your iPhone."),
        Page(symbol: "chart.line.uptrend.xyaxis", title: "Insights",
             text: "Strength trends, a muscle balance map, heart-rate zones, cardio fitness and a weekly report. Turn on sample data in Progress to look around before you have your own."),
        Page(symbol: "lock.shield", title: "Your data stays yours",
             text: "Everything is stored on your iPhone and in your own iCloud. Export it any time in Settings, and shake your phone to send feedback."),
    ]

    var body: some View {
        VStack(spacing: isShort ? DesignTokens.spaceXS : DesignTokens.spaceLG) {
            TabView(selection: $page) {
                ForEach(Array(pages.enumerated()), id: \.offset) { index, item in
                    // Centered when it fits; scrolls when the phone is turned sideways and it doesn't.
                    let content = VStack(spacing: isShort ? DesignTokens.spaceSM : DesignTokens.spaceLG) {
                        Image(systemName: item.symbol)
                            .font(.system(size: isShort ? 40 : 72))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(DesignTokens.accent)
                            .accessibilityHidden(true)
                        Text(LocalizedStringKey(item.title)).font(DesignTokens.TypeStyle.hero).multilineTextAlignment(.center)
                        Text(LocalizedStringKey(item.text))
                            .font(isShort ? .body : .title3)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 520)
                    }
                    .padding(.horizontal, DesignTokens.spaceLG)
                    .padding(.bottom, DesignTokens.spaceXL)
                    ViewThatFits(in: .vertical) {
                        content.frame(maxHeight: .infinity)
                        ScrollView { content }
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            if let onDone {
                Button {
                    if page < pages.count - 1 { withAnimation { page += 1 } } else { onDone() }
                } label: {
                    Text(page < pages.count - 1 ? "Next" : "Get started").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, DesignTokens.spaceLG)
                .frame(maxWidth: 520)
                Button("Skip") { onDone() }
                    .padding(.bottom, isShort ? DesignTokens.spaceXS : DesignTokens.spaceMD)
                    .opacity(page < pages.count - 1 ? 1 : 0)
            }
        }
        .background(DesignTokens.groupedBackground.ignoresSafeArea())
    }

    /// A phone held sideways.
    private var isShort: Bool { verticalSizeClass == .compact }
}
