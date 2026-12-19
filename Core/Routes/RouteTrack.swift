import Foundation

/// One GPS reading on a walk or run.
struct RoutePoint: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double
    var altitude: Double?
    var timestamp: Date
    /// Metres of uncertainty, as GPS reports it.
    var horizontalAccuracy: Double
    /// Readings after a pause start a new segment: no distance or time is counted across the gap.
    var segment: Int = 0

    // Short keys: a long run has thousands of points, all saved in the training file.
    private enum CodingKeys: String, CodingKey {
        case latitude = "lat", longitude = "lon", altitude = "alt", timestamp = "t", horizontalAccuracy = "acc", segment = "seg"
    }
}

/// One mile or kilometre of a route.
struct RouteSplit: Hashable, Sendable {
    /// 1 for the first mile or km.
    var number: Int
    var meters: Double
    var seconds: TimeInterval
    /// The last split, shorter than a full mile or km.
    var isPartial: Bool

    /// Seconds per full mile or km.
    func pace(unitMeters: Double) -> TimeInterval? {
        meters > 0 ? seconds / (meters / unitMeters) : nil
    }
}

/// The GPS track of an outdoor walk or run, with its distance, pace and splits.
struct RouteTrack: Codable, Hashable, Sendable {
    var points: [RoutePoint] = []

    /// Readings less accurate than this are dropped.
    static let maxAccuracy: Double = 30
    /// Readings closer than this to the last kept one are dropped (standing still adds no distance).
    static let minSpacing: Double = 5
    /// Faster than this between readings is a GPS jump, not running (about 43 km/h).
    static let maxSpeed: Double = 12

    init(points: [RoutePoint] = []) {
        self.points = points
    }

    var isEmpty: Bool { points.count < 2 }

    /// Adds a reading if it's accurate and has moved. Returns true when kept.
    @discardableResult
    mutating func add(_ point: RoutePoint) -> Bool {
        guard point.horizontalAccuracy >= 0, point.horizontalAccuracy <= Self.maxAccuracy else { return false }
        if let last = points.last {
            guard point.timestamp > last.timestamp else { return false }
            if last.segment == point.segment {
                let meters = Self.meters(from: last, to: point)
                guard meters >= Self.minSpacing else { return false }
                let speed = meters / point.timestamp.timeIntervalSince(last.timestamp)
                guard speed <= Self.maxSpeed else { return false }
            }
        }
        points.append(point)
        return true
    }

    /// Distance along the route, not counting gaps between segments.
    var distanceMeters: Double {
        legs.reduce(0) { $0 + $1.meters }
    }

    /// Time spent moving along the route (pauses between segments left out).
    var movingSeconds: TimeInterval {
        legs.reduce(0) { $0 + $1.seconds }
    }

    /// Average pace in seconds per mile or km.
    func averagePace(unitMeters: Double) -> TimeInterval? {
        let meters = distanceMeters
        guard meters >= 50 else { return nil }
        return movingSeconds / (meters / unitMeters)
    }

    /// Pace over roughly the last `window` seconds of the route (for the live display).
    func recentPace(unitMeters: Double, window: TimeInterval = 60) -> TimeInterval? {
        guard let end = points.last?.timestamp else { return nil }
        let recent = legs.filter { $0.end > end.addingTimeInterval(-window) }
        let meters = recent.reduce(0) { $0 + $1.meters }
        let seconds = recent.reduce(0) { $0 + $1.seconds }
        guard meters >= 20 else { return nil }
        return seconds / (meters / unitMeters)
    }

    /// Splits every `unitMeters` (a mile or a km). Times at each boundary are interpolated between readings.
    /// A last part shorter than a tenth of the unit is left out.
    func splits(unitMeters: Double) -> [RouteSplit] {
        var splits: [RouteSplit] = []
        var splitMeters = 0.0
        var splitSeconds = 0.0
        for leg in legs {
            var meters = leg.meters
            var seconds = leg.seconds
            while splitMeters + meters >= unitMeters, meters > 0 {
                let needed = unitMeters - splitMeters
                let fraction = needed / meters
                splitSeconds += seconds * fraction
                splits.append(RouteSplit(number: splits.count + 1, meters: unitMeters, seconds: splitSeconds, isPartial: false))
                meters -= needed
                seconds -= seconds * fraction
                splitMeters = 0
                splitSeconds = 0
            }
            splitMeters += meters
            splitSeconds += seconds
        }
        if splitMeters >= unitMeters / 10 {
            splits.append(RouteSplit(number: splits.count + 1, meters: splitMeters, seconds: splitSeconds, isPartial: true))
        }
        return splits
    }

    /// The route's segments as lists of coordinates, for drawing.
    var segments: [[RoutePoint]] {
        var result: [[RoutePoint]] = []
        for point in points {
            if let last = result.last?.last, last.segment == point.segment {
                result[result.count - 1].append(point)
            } else {
                result.append([point])
            }
        }
        return result
    }

    // MARK: Internals

    private struct Leg {
        var meters: Double
        var seconds: TimeInterval
        var end: Date
    }

    /// Consecutive readings in the same segment.
    private var legs: [Leg] {
        guard points.count > 1 else { return [] }
        return zip(points, points.dropFirst()).compactMap { a, b in
            guard a.segment == b.segment else { return nil }
            return Leg(meters: Self.meters(from: a, to: b), seconds: b.timestamp.timeIntervalSince(a.timestamp), end: b.timestamp)
        }
    }

    /// Great-circle distance (haversine), metres.
    static func meters(from a: RoutePoint, to b: RoutePoint) -> Double {
        let radius = 6_371_000.0
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * radius * asin(min(1, sqrt(h)))
    }
}

extension UnitSystem {
    /// Metres in a mile or a km, for splits and pace.
    var splitMeters: Double { self == .imperial ? Self.metersPerMile : 1000 }

    /// "11:32 /mi" or "7:10 /km".
    func paceText(secondsPerUnit: TimeInterval) -> String {
        let total = Int(secondsPerUnit.rounded())
        return String(format: "%d:%02d /%@", total / 60, total % 60, distanceUnit)
    }

    /// "2.41 mi" or "3.88 km".
    func distanceText(meters: Double) -> String {
        String(format: "%.2f %@", displayDistance(meters: meters), distanceUnit)
    }
}
