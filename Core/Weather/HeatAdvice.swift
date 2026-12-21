import Foundation

/// One forecast hour, as read from the weather service.
struct HourlyWeather: Codable, Hashable, Sendable {
    var date: Date
    /// Feels-like temperature in °C (the heat index when it's hot and humid).
    var apparentCelsius: Double
    var uvIndex: Int
}

/// The weather where the person is, plus the hours ahead.
struct WeatherSnapshot: Codable, Hashable, Sendable {
    var date: Date
    var temperatureCelsius: Double
    /// Feels-like temperature in °C.
    var apparentCelsius: Double
    var uvIndex: Int
    /// Upcoming hours, oldest first.
    var hourly: [HourlyWeather]
}

/// How risky the heat is for outdoor cardio, from the feels-like temperature.
/// Bands follow the US National Weather Service heat index: caution from 80 °F, extreme caution from 90 °F, danger from 103 °F.
enum HeatLevel: Int, Codable, Comparable, CaseIterable, Hashable, Sendable {
    case comfortable, caution, extremeCaution, danger

    static func < (lhs: HeatLevel, rhs: HeatLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    static func level(apparentCelsius: Double) -> HeatLevel {
        let fahrenheit = HeatAdvice.fahrenheit(apparentCelsius)
        switch fahrenheit {
        case ..<80: return .comfortable
        case ..<90: return .caution
        case ..<103: return .extremeCaution
        default: return .danger
        }
    }

    var title: String {
        switch self {
        case .comfortable: return "Good weather for it"
        case .caution: return "Warm out"
        case .extremeCaution: return "Hot out"
        case .danger: return "Dangerous heat"
        }
    }

    var symbol: String {
        switch self {
        case .comfortable: return "sun.max"
        case .caution: return "thermometer.sun"
        case .extremeCaution: return "thermometer.sun.fill"
        case .danger: return "exclamationmark.triangle.fill"
        }
    }

    /// Minutes between water reminders during an outdoor workout (nil when it's comfortable).
    var waterReminderMinutes: Int? {
        switch self {
        case .comfortable: return nil
        case .caution: return 20
        case .extremeCaution, .danger: return 15
        }
    }
}

/// A stretch of cooler hours for going outside.
struct CoolerWindow: Codable, Hashable, Sendable {
    var start: Date
    var end: Date
    var level: HeatLevel
    /// The lowest feels-like temperature in the window, °C.
    var apparentCelsius: Double
}

/// What to do about the heat before an outdoor walk or run.
struct HeatAdvice: Codable, Hashable, Sendable {
    enum Suggestion: String, Codable, Hashable, Sendable {
        /// Fine to go now; take water if it's warm.
        case goNow
        /// Go in the cooler hours, or move it indoors.
        case goCoolerOrIndoors
        /// Too hot outside now: move it indoors, or wait for the cooler hours.
        case moveIndoors
    }

    var level: HeatLevel
    var apparentCelsius: Double
    var uvIndex: Int
    var suggestion: Suggestion
    /// Cooler hours later (within the next day), when they're better than now.
    var coolerWindow: CoolerWindow?
    var waterReminderMinutes: Int? { level.waterReminderMinutes }

    /// True when the card is worth showing before an outdoor session.
    var isWorthShowing: Bool { level > .comfortable || uvIndex >= Self.highUV }

    static let highUV = 8
    /// Outdoor hours considered for the cooler window (local time): 5 AM to 10 PM.
    static let earliestHour = 5
    static let latestHour = 22

    static func make(weather: WeatherSnapshot, now: Date, calendar: Calendar = .current) -> HeatAdvice {
        let level = HeatLevel.level(apparentCelsius: weather.apparentCelsius)
        let window = level > .comfortable
            ? coolerWindow(after: now, hourly: weather.hourly, than: level, calendar: calendar)
            : nil
        let suggestion: Suggestion
        switch level {
        case .comfortable, .caution: suggestion = .goNow
        case .extremeCaution: suggestion = .goCoolerOrIndoors
        case .danger: suggestion = .moveIndoors
        }
        return HeatAdvice(level: level, apparentCelsius: weather.apparentCelsius, uvIndex: weather.uvIndex,
                          suggestion: suggestion, coolerWindow: window)
    }

    /// The first run of upcoming outdoor hours (5 AM–10 PM, next 24 h) cooler than `current`:
    /// comfortable hours if there are any, else the coolest band found.
    static func coolerWindow(after now: Date, hourly: [HourlyWeather], than current: HeatLevel,
                             calendar: Calendar = .current) -> CoolerWindow? {
        let horizon = now.addingTimeInterval(24 * 3600)
        let hours = hourly
            .filter { $0.date >= now.addingTimeInterval(-1800) && $0.date < horizon }
            .filter {
                let hour = calendar.component(.hour, from: $0.date)
                return hour >= earliestHour && hour < latestHour
            }
            .sorted { $0.date < $1.date }
        let levels = hours.map { HeatLevel.level(apparentCelsius: $0.apparentCelsius) }
        guard let best = levels.min(), best < current else { return nil }
        guard let first = levels.firstIndex(of: best) else { return nil }
        var last = first
        // Extend through following hours at the same level or better, one hour apart.
        while last + 1 < hours.count,
              levels[last + 1] <= best,
              hours[last + 1].date.timeIntervalSince(hours[last].date) <= 3600 + 60 {
            last += 1
        }
        let slice = hours[first...last]
        return CoolerWindow(start: max(hours[first].date, now),
                            end: hours[last].date.addingTimeInterval(3600),
                            level: best,
                            apparentCelsius: slice.map(\.apparentCelsius).min() ?? hours[first].apparentCelsius)
    }

    // MARK: Units

    static func fahrenheit(_ celsius: Double) -> Double { celsius * 9 / 5 + 32 }

    /// "104°F" or "40°C".
    static func temperature(_ celsius: Double, units: UnitSystem) -> String {
        units == .imperial ? "\(Int(fahrenheit(celsius).rounded()))°F" : "\(Int(celsius.rounded()))°C"
    }
}

/// Outdoor walks and runs, and their indoor stand-ins.
enum OutdoorCardio {
    /// Exercises done outside (walks, runs, hikes, rides).
    static let outdoorIDs: Set<String> = [
        ExerciseLibrary.ID.briskWalk, ExerciseLibrary.ID.easyRun, ExerciseLibrary.ID.runWalkTest, "hike", "bike-ride",
    ]

    static let treadmill = "treadmill" // Legacy mixed treadmill exercise.
    static let treadmillWalk = "treadmill-walk"
    static let treadmillRun = "treadmill-run"
    static let indoorWalk = "indoor-walk"
    static let jogInPlace = "jog-in-place"

    static func isOutdoor(_ plan: WorkoutPlan) -> Bool {
        plan.blocks.contains { outdoorIDs.contains($0.exerciseID) }
    }

    /// The indoor stand-in for an outdoor exercise: a treadmill or stationary bike when available,
    /// otherwise walking or jogging in place.
    static func indoorAlternative(for exerciseID: String, equipment: Set<Equipment>) -> String? {
        let hasTreadmill = equipment.contains(.treadmill)
        switch exerciseID {
        case ExerciseLibrary.ID.briskWalk, "hike": return hasTreadmill ? treadmillWalk : indoorWalk
        case ExerciseLibrary.ID.easyRun, ExerciseLibrary.ID.runWalkTest: return hasTreadmill ? treadmillRun : jogInPlace
        case "bike-ride": return equipment.contains(.spinBike) ? "stationary-bike" : jogInPlace
        default: return nil
        }
    }

    /// The same session with every outdoor exercise swapped for its indoor stand-in. Sets, times and rests stay the same.
    static func indoorPlan(_ plan: WorkoutPlan, equipment: Set<Equipment>) -> WorkoutPlan {
        var indoor = plan
        for index in indoor.blocks.indices {
            if let swap = indoorAlternative(for: indoor.blocks[index].exerciseID, equipment: equipment) {
                indoor.blocks[index].exerciseID = swap
            }
        }
        indoor.id = UUID()
        indoor.title = plan.title + " · indoors"
        return indoor
    }
}
