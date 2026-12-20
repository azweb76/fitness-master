import Foundation
import Combine
import CoreLocation
import WeatherKit

/// Apple Weather's credit, which must show wherever its data does.
struct WeatherCredit: Hashable {
    var lightMark: URL
    var darkMark: URL
    var legalPage: URL
}

/// The heat check before outdoor walks and runs: feels-like temperature where you are (Apple Weather),
/// cooler hours ahead and how often to drink. Off until the person turns it on, so the location prompt
/// only appears when they ask for it.
@MainActor
final class HeatService: ObservableObject {
    enum Status: Equatable {
        case off, loading, ready, noLocation, unavailable
    }

    @Published private(set) var advice: HeatAdvice?
    @Published private(set) var status: Status
    @Published private(set) var credit: WeatherCredit?
    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledKey)
            if !isEnabled {
                advice = nil
                status = .off
            }
        }
    }

    let location: LocationService
    private let defaults: UserDefaults
    private var fetchedAt: Date?
    private static let enabledKey = "heatCheckEnabled"
    /// The weather is looked up again after this long.
    static let refreshInterval: TimeInterval = 30 * 60

    init(location: LocationService, defaults: UserDefaults = .standard) {
        self.location = location
        self.defaults = defaults
        let enabled = defaults.bool(forKey: Self.enabledKey)
        self.isEnabled = enabled
        self.status = enabled ? .loading : .off
    }

    /// Advice that's recent enough to act on (last few hours).
    var currentAdvice: HeatAdvice? {
        guard isEnabled, let expiresAt = adviceExpiresAt, Date() < expiresAt else { return nil }
        return advice
    }

    var adviceExpiresAt: Date? {
        fetchedAt?.addingTimeInterval(3 * 3600)
    }

    func refresh(force: Bool = false) async {
        guard isEnabled else { return }
        if !force, advice != nil, let fetchedAt, Date().timeIntervalSince(fetchedAt) < Self.refreshInterval { return }
        status = .loading
        let here = await location.currentLocation()
        guard isEnabled else { return }
        guard let here else {
            status = .noLocation
            return
        }
        do {
            let (current, hourly) = try await WeatherService.shared.weather(for: here, including: .current, .hourly)
            guard isEnabled else { return }
            let snapshot = WeatherSnapshot(
                date: current.date,
                temperatureCelsius: current.temperature.converted(to: .celsius).value,
                apparentCelsius: current.apparentTemperature.converted(to: .celsius).value,
                uvIndex: current.uvIndex.value,
                hourly: hourly.forecast.map {
                    HourlyWeather(date: $0.date,
                                  apparentCelsius: $0.apparentTemperature.converted(to: .celsius).value,
                                  uvIndex: $0.uvIndex.value)
                })
            let now = Date()
            advice = HeatAdvice.make(weather: snapshot, now: now)
            fetchedAt = now
            status = .ready
        } catch {
            guard isEnabled else { return }
            DiagnosticLog.shared.record("weather: \(error.localizedDescription)")
            status = .unavailable
            return
        }
        await loadCredit()
    }

    private func loadCredit() async {
        guard credit == nil else { return }
        do {
            let attribution = try await WeatherService.shared.attribution
            credit = WeatherCredit(lightMark: attribution.combinedMarkLightURL,
                                   darkMark: attribution.combinedMarkDarkURL,
                                   legalPage: attribution.legalPageURL)
        } catch {
            DiagnosticLog.shared.record("weather credit: \(error.localizedDescription)")
        }
    }
}
