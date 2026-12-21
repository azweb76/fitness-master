import Foundation

/// Editable metadata keyed by the workout that recorded the route.
struct SavedRoute: Codable, Hashable, Sendable {
    var name: String
    var isFavorite: Bool
    var updatedAt: Date
    var revision = UUID()

    static func newest(_ lhs: Self, _ rhs: Self) -> Self {
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt ? lhs : rhs }
        return lhs.revision.uuidString >= rhs.revision.uuidString ? lhs : rhs
    }
}

/// Weather observed near a recorded route's starting point, with source attribution.
struct RouteWeather: Codable, Hashable, Sendable {
    var observedAt: Date
    var temperatureCelsius: Double
    var apparentCelsius: Double
    var lightMark: URL
    var darkMark: URL
    var legalPage: URL
}
