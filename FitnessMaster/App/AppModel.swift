import Foundation
import Combine

enum AppTab: Hashable {
    case today, train, progress, settings
}

/// Central app composition root. Feature stores live here so tabs share one source of truth.
@MainActor
final class AppModel: ObservableObject {
    @Published var selectedTab: AppTab = .today
    @Published var dailyGoalMinutes: Int {
        didSet { defaults.set(dailyGoalMinutes, forKey: Keys.dailyGoalMinutes) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.integer(forKey: Keys.dailyGoalMinutes)
        self.dailyGoalMinutes = stored > 0 ? stored : AppModel.defaultDailyGoalMinutes
    }

    static let defaultDailyGoalMinutes = 30

    private enum Keys {
        static let dailyGoalMinutes = "dailyGoalMinutes"
    }
}
