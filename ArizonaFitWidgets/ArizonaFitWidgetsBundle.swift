import SwiftUI
import WidgetKit

@main
struct ArizonaFitWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivityWidget()
        TodayWidget()
    }
}
