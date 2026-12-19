import Foundation
import Combine
import CoreLocation

/// Where the phone is: a single reading for the heat check.
/// Asks for "while using the app" permission the first time it's needed, never before.
@MainActor
final class LocationService: NSObject, ObservableObject {
    @Published private(set) var authorization: CLAuthorizationStatus

    private let manager: CLLocationManager
    private var waitingForPermission: [CheckedContinuation<CLAuthorizationStatus, Never>] = []
    private var waitingForLocation: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        let manager = CLLocationManager()
        self.manager = manager
        self.authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
    }

    var isAuthorized: Bool { authorization == .authorizedWhenInUse || authorization == .authorizedAlways }
    var isDenied: Bool { authorization == .denied || authorization == .restricted }

    /// Shows the system permission prompt if it hasn't been shown yet, and returns the answer.
    func requestPermission() async -> CLAuthorizationStatus {
        guard authorization == .notDetermined else { return authorization }
        return await withCheckedContinuation { continuation in
            waitingForPermission.append(continuation)
            if waitingForPermission.count == 1 { manager.requestWhenInUseAuthorization() }
        }
    }

    /// One reading, good to about a kilometre (enough for the weather). Nil when denied or unavailable.
    func currentLocation() async -> CLLocation? {
        let status = await requestPermission()
        guard status == .authorizedWhenInUse || status == .authorizedAlways else { return nil }
        if let recent = manager.location, recent.timestamp.timeIntervalSinceNow > -600 { return recent }
        return await withCheckedContinuation { continuation in
            waitingForLocation.append(continuation)
            if waitingForLocation.count == 1 {
                manager.desiredAccuracy = kCLLocationAccuracyKilometer
                manager.requestLocation()
            }
        }
    }

    fileprivate func authorizationChanged(_ status: CLAuthorizationStatus) {
        authorization = status
        guard status != .notDetermined else { return }
        let waiting = waitingForPermission
        waitingForPermission = []
        waiting.forEach { $0.resume(returning: status) }
    }

    fileprivate func received(_ location: CLLocation?) {
        let waiting = waitingForLocation
        waitingForLocation = []
        waiting.forEach { $0.resume(returning: location) }
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.authorizationChanged(status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let latest = locations.last
        Task { @MainActor in self.received(latest) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let text = error.localizedDescription
        Task { @MainActor in
            DiagnosticLog.shared.record("location: \(text)")
            self.received(nil)
        }
    }
}
