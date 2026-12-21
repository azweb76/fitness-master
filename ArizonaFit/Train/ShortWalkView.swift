import SwiftUI

struct ShortWalkView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore

    private let plan = QuickWorkouts.shortWalk

    var body: some View {
        let eased = app.easedForSoreSpots(plan)
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                Label("15-minute walk", systemImage: "figure.walk").font(.title2.bold())
                let isOutdoor = OutdoorCardio.isOutdoor(eased.plan)
                TodayWorkoutConditions(isOutdoor: isOutdoor, sorenessChanges: eased.changes.count)
                if isOutdoor {
                    Button("Walk indoors", systemImage: "house", action: startIndoors)
                        .buttonStyle(.bordered)
                }
                Button("Start walk") { app.start(quick: plan, source: .builtIn(.shortWalk)) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
            .fmCard()
            .padding()
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .background(DesignTokens.groupedBackground)
        .navigationTitle("Short walk")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func startIndoors() {
        app.start(quick: OutdoorCardio.indoorPlan(plan, equipment: training.profile.equipment), source: .builtIn(.shortWalk))
    }
}
