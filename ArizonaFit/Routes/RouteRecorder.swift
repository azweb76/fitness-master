import Foundation
import Combine
import CoreLocation

/// Records the GPS route of an outdoor walk or run, also with the screen off.
/// The workout screen starts, pauses and finishes it in step with the workout.
@MainActor
final class RouteRecorder: NSObject, ObservableObject {
    static let enabledKey = "recordRoutes"

    @Published private(set) var track = RouteTrack()
    @Published private(set) var isRecording = false
    /// Location is off for the app, so nothing can be recorded.
    @Published private(set) var isDenied = false

    private let manager: CLLocationManager
    private let location: LocationService
    private var isPaused = false
    private var segment = 0
    private var startedAt: Date?

    /// On unless the person turned it off in Settings.
    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    init(location: LocationService) {
        self.location = location
        self.manager = CLLocationManager()
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = RouteTrack.minSpacing
        manager.pausesLocationUpdatesAutomatically = false
    }

    /// Starts recording (asking for location permission the first time).
    func start() {
        guard !isRecording else { return }
        isRecording = true
        isPaused = false
        startedAt = Date()
        Task {
            let status = await location.requestPermission()
            guard isRecording else { return }
            guard status == .authorizedWhenInUse || status == .authorizedAlways else {
                isDenied = true
                DiagnosticLog.shared.record("route: location not allowed")
                return
            }
            isDenied = false
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            manager.startUpdatingLocation()
            DiagnosticLog.shared.record("route: recording")
        }
    }

    /// Follows the workout's pause button: readings while paused are dropped, and the route resumes as a new segment.
    func setPaused(_ paused: Bool) {
        guard isRecording, paused != isPaused else { return }
        isPaused = paused
        if !paused { segment += 1 }
    }

    /// Stops recording and keeps the track for saving.
    func finish() {
        guard isRecording else { return }
        isRecording = false
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        DiagnosticLog.shared.record("route: finished, \(track.points.count) points, \(Int(track.distanceMeters)) m")
    }

    /// The recorded route, or nil when there's too little of it.
    var recordedRoute: RouteTrack? { track.isEmpty ? nil : track }

    /// Keeps the saved track and starts the next point in a separate segment.
    func restore(_ track: RouteTrack) {
        reset()
        self.track = track
        segment = (track.points.last?.segment ?? -1) + 1
    }

    /// Throws the track away (after saving, or when the workout is discarded).
    func reset() {
        finish()
        track = RouteTrack()
        segment = 0
        isPaused = false
        startedAt = nil
    }

    fileprivate func received(_ locations: [CLLocation]) {
        guard isRecording, !isPaused else { return }
        for location in locations {
            // Ignore readings cached from before the workout started.
            if let startedAt, location.timestamp < startedAt.addingTimeInterval(-5) { continue }
            track.add(RoutePoint(latitude: location.coordinate.latitude,
                                 longitude: location.coordinate.longitude,
                                 altitude: location.verticalAccuracy >= 0 ? location.altitude : nil,
                                 timestamp: location.timestamp,
                                 horizontalAccuracy: location.horizontalAccuracy,
                                 segment: segment))
        }
    }
}

extension RouteRecorder: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.received(locations) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let text = error.localizedDescription
        Task { @MainActor in DiagnosticLog.shared.record("route: \(text)") }
    }
}
