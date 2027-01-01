import SwiftUI
import MapKit

/// In a workout's log: the map, distance, pace and splits of its route.
struct WorkoutRouteSection: View {
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var app: AppModel
    let workout: CompletedWorkout
    let route: RouteTrack
    let units: UnitSystem
    @State private var name = ""
    @State private var naming = false
    @State private var saveFailed = false
    @State private var previousBest: Double?

    private var saved: SavedRoute? { training.data.savedRoutes[workout.id] }

    var body: some View {
        Section {
            RouteMap(route: route)
                .frame(height: 220)
                .listRowInsets(EdgeInsets())
            RouteStatsRows(route: route, elapsed: elapsed, units: units)
            if let weather = workout.routeWeather {
                LabeledContent("Temperature at route start", value: temperatureText(weather.temperatureCelsius))
                LabeledContent("Feels like", value: temperatureText(weather.apparentCelsius))
                WeatherCreditView(credit: WeatherCredit(lightMark: weather.lightMark, darkMark: weather.darkMark,
                                                        legalPage: weather.legalPage))
            }
            if let previousBest {
                LabeledContent("Previous best pace", value: units.paceText(secondsPerUnit: previousBest * units.splitMeters))
                if let pace = route.averagePace(unitMeters: units.splitMeters), pace < previousBest * units.splitMeters {
                    Label("Fastest pace on this route so far", systemImage: "trophy")
                }
            }
            Button("Name route", systemImage: "pencil") {
                name = saved?.name ?? ""
                naming = true
            }
            Button {
                saveFailed = !training.editRoute(for: workout.id, isFavorite: saved?.isFavorite != true)
            } label: {
                if saved?.isFavorite == true { Label("Remove route from favorites", systemImage: "star.fill") }
                else { Label("Favorite route", systemImage: "star") }
            }
            if let id = workout.replay?.source?.customID,
               let saved = training.data.customWorkouts.first(where: { $0.id == id }),
               OutdoorCardio.isOutdoor(saved.plan) {
                Button("Preview saved workout", systemImage: "arrow.clockwise") {
                    app.start(quick: saved.plan, source: .custom(saved.id))
                }
            }
            ShareLink(item: shareSummary) {
                Label("Share stats without location", systemImage: "square.and.arrow.up")
            }
        } header: {
            if let name = saved?.name, !name.isEmpty { Text(name) }
            else { Text("Route") }
        }
        .alert("Name route", isPresented: $naming) {
            TextField("Route name", text: $name)
            Button("Save") { saveFailed = !training.editRoute(for: workout.id, name: name) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Couldn't save route changes", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        }
        .task(id: training.data.workouts) {
            let history = training.data.workouts
            let selectedWorkout = workout
            let result = await Task.detached(priority: .utility) {
                RouteComparison.previousBest(for: selectedWorkout, history: history)
            }.value
            guard !Task.isCancelled else { return }
            previousBest = result
        }
    }

    private var elapsed: TimeInterval { workout.summary.endedAt.timeIntervalSince(workout.date) }

    private func temperatureText(_ celsius: Double) -> String {
        let temperature = Measurement(value: celsius, unit: UnitTemperature.celsius)
            .converted(to: units == .imperial ? .fahrenheit : .celsius)
        return temperature.formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                                  numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    // Only aggregate stats enter the share sheet. No name, date, coordinates, or map.
    private var shareSummary: String {
        let distance = units.distanceText(meters: route.distanceMeters)
        let time = ActiveWorkoutView.clock(elapsed)
        var lines = [String(localized: "Outdoor workout · \(distance) in \(time)")]
        if let pace = route.averagePace(unitMeters: units.splitMeters) {
            lines.append(String(localized: "Average pace \(units.paceText(secondsPerUnit: pace))"))
        }
        return lines.joined(separator: "\n")
    }
}

struct RouteStatsRows: View {
    let route: RouteTrack
    let elapsed: TimeInterval
    let units: UnitSystem

    var body: some View {
        LabeledContent("Distance", value: units.distanceText(meters: route.distanceMeters))
        if let pace = route.averagePace(unitMeters: units.splitMeters) {
            LabeledContent("Average pace", value: units.paceText(secondsPerUnit: pace))
        }
        LabeledContent("Elapsed time", value: ActiveWorkoutView.clock(elapsed))
        ForEach(route.splits(unitMeters: units.splitMeters), id: \.number) { split in
            LabeledContent(splitTitle(split), value: splitValue(split))
                .monospacedDigit()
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

struct FavoriteRoutesView: View {
    @EnvironmentObject private var training: TrainingStore

    var body: some View {
        let routes = training.data.workouts.filter {
            training.data.savedRoutes[$0.id]?.isFavorite == true && $0.route?.isEmpty == false
        }.sorted { $0.date > $1.date }
        List(routes) { workout in
            NavigationLink {
                WorkoutLogDetailView(workout: workout, units: training.profile.units)
            } label: {
                let name = training.data.savedRoutes[workout.id]?.name ?? ""
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                    Text(name.isEmpty ? workout.title : name)
                    Text(workout.date, style: .date)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .swipeActions(edge: .trailing) {
                Button("Remove favorite", systemImage: "star.slash") {
                    training.editRoute(for: workout.id, isFavorite: false)
                }
                .tint(.gray)
            }
        }
        .overlay {
            if routes.isEmpty { ContentUnavailableView("No favorite routes", systemImage: "star") }
        }
        .navigationTitle("Favorite routes")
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
