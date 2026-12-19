import SwiftUI
import MapKit

/// During an outdoor walk or run: distance so far and current pace.
struct LiveRouteBadge: View {
    @ObservedObject var routes: RouteRecorder
    let units: UnitSystem

    var body: some View {
        if routes.isDenied {
            Label("Location is off, so this route isn't recorded.", systemImage: "location.slash")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if routes.isRecording {
            HStack(spacing: DesignTokens.spaceMD) {
                Label(units.distanceText(meters: routes.track.distanceMeters), systemImage: "location.fill")
                    .monospacedDigit()
                if let pace = routes.track.recentPace(unitMeters: units.splitMeters) {
                    Label(units.paceText(secondsPerUnit: pace), systemImage: "speedometer")
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(DesignTokens.accent)
            .accessibilityElement(children: .combine)
        }
    }
}

/// In a workout's log: the map, distance, pace and splits of its route.
struct WorkoutRouteSection: View {
    let route: RouteTrack
    let units: UnitSystem

    var body: some View {
        Section {
            RouteMap(route: route)
                .frame(height: 220)
                .listRowInsets(EdgeInsets())
            LabeledContent("Distance", value: units.distanceText(meters: route.distanceMeters))
            if let pace = route.averagePace(unitMeters: units.splitMeters) {
                LabeledContent("Average pace", value: units.paceText(secondsPerUnit: pace))
            }
            ForEach(route.splits(unitMeters: units.splitMeters), id: \.number) { split in
                LabeledContent(splitTitle(split), value: splitValue(split))
                    .monospacedDigit()
            }
        } header: {
            Text("Route")
        }
    }

    private func splitTitle(_ split: RouteSplit) -> String {
        let unit = units == .imperial ? String(localized: "Mile") : String(localized: "Km")
        guard split.isPartial else { return "\(unit) \(split.number)" }
        return String(format: "%@ %d (%.2f)", unit, split.number, units.displayDistance(meters: split.meters))
    }

    private func splitValue(_ split: RouteSplit) -> String {
        let time = ActiveWorkoutView.clock(split.seconds)
        guard let pace = split.pace(unitMeters: units.splitMeters), split.isPartial else { return time }
        return "\(time) · \(units.paceText(secondsPerUnit: pace))"
    }
}

/// The route drawn on a map, one line per stretch between pauses, with start and finish marks.
struct RouteMap: View {
    let route: RouteTrack

    private var segments: [[CLLocationCoordinate2D]] {
        route.segments.map { segment in
            segment.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        }
    }

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: [.pan, .zoom]) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, coordinates in
                MapPolyline(coordinates: coordinates)
                    .stroke(DesignTokens.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            if let first = segments.first?.first {
                Annotation("Route start", coordinate: first) {
                    Circle().fill(DesignTokens.complete).frame(width: 12, height: 12)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                }
            }
            if let last = segments.last?.last {
                Annotation("Route finish", coordinate: last) {
                    Circle().fill(DesignTokens.missed).frame(width: 12, height: 12)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .accessibilityLabel("Map of the route")
    }
}

/// Settings: route recording on or off.
struct RouteSettingsToggle: View {
    @AppStorage(RouteRecorder.enabledKey) private var recordRoutes = true

    var body: some View {
        Toggle("Record walk and run routes", isOn: $recordRoutes)
    }
}
