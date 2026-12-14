import SwiftUI

struct TrainView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ComingSoonCard(
                        symbol: "calendar",
                        title: "Your program",
                        detail: "Your Foundations plan will appear here after the benchmark."
                    )
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                Section("Library") {
                    NavigationLink {
                        ExerciseLibraryView(library: .bundled)
                    } label: {
                        Label("Exercises", systemImage: "list.bullet.rectangle")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Train")
        }
    }
}
