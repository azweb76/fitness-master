/// Metrics from active fitness machine intervals in a guided workout.
struct FitnessMachineSummary: Codable, Hashable, Sendable {
    var distanceMeters: Int?
    var energyKilocalories: Int?
    var peakPowerWatts: Int?
}
