import SwiftUI

struct FuelingChecklist: View {
    enum Timing { case before, after }

    let timing: Timing
    @State private var firstChecked = false
    @State private var secondChecked = false

    var body: some View {
        DisclosureGroup {
            Toggle(timing == .before ? "Have water handy" : "Have a drink after training", isOn: $firstChecked)
            Toggle(timing == .before ? "Plan a meal or snack if needed" : "Plan a meal or snack with protein and carbs",
                   isOn: $secondChecked)
        } label: {
            Label(timing == .before ? "Pre-workout fueling" : "Post-workout fueling", systemImage: "checklist")
        }
    }
}
