import SwiftUI

/// A short first-run tour of what Arizona Fit does. Shown once after setup, and from Settings.
struct AppTourView: View {
    /// Called when the person finishes or skips; nil when pushed (then Back closes it).
    let onDone: (() -> Void)?
    @State private var page = 0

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
             text: "One exercise at a time with timers, rest and form tips. Weights and reps are suggested from last time and how recovered you are."),
        Page(symbol: "applewatch", title: "Apple Watch",
             text: "Train from your wrist, stream heart rate to your iPhone and let the watch count reps. Check the count before you finish each set."),
        Page(symbol: "chart.line.uptrend.xyaxis", title: "Insights",
             text: "Strength trends, a muscle balance map, heart-rate zones, cardio fitness and a weekly report. Turn on sample data in Progress to look around before you have your own."),
        Page(symbol: "lock.shield", title: "Your data stays yours",
             text: "Everything is stored on your iPhone and in your own iCloud. Export it any time in Settings, and shake your phone to send feedback."),
    ]

    var body: some View {
        VStack(spacing: DesignTokens.spaceLG) {
            TabView(selection: $page) {
                ForEach(Array(pages.enumerated()), id: \.offset) { index, item in
                    VStack(spacing: DesignTokens.spaceLG) {
                        Spacer()
                        Image(systemName: item.symbol)
                            .font(.system(size: 72))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(DesignTokens.accent)
                            .accessibilityHidden(true)
                        Text(LocalizedStringKey(item.title)).font(DesignTokens.TypeStyle.hero).multilineTextAlignment(.center)
                        Text(LocalizedStringKey(item.text))
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 520)
                        Spacer()
                    }
                    .padding(.horizontal, DesignTokens.spaceLG)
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
                Button("Skip") { onDone() }
                    .padding(.bottom, DesignTokens.spaceMD)
                    .opacity(page < pages.count - 1 ? 1 : 0)
            }
        }
        .background(DesignTokens.groupedBackground.ignoresSafeArea())
    }
}
