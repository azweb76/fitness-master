import SwiftUI

struct TrainView: View {
    var body: some View {
        NavigationStack {
            WorkoutBrowserView(showsTrainingLinks: true)
        }
    }
}
