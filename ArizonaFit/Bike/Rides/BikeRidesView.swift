import SwiftUI

/// Train > Bike rides: a ride on a new trail every time, on a smart trainer.
struct BikeRidesView: View {
    @EnvironmentObject private var household: HouseholdStore

    var body: some View {
        RideSetup(member: household.active).id(household.active.id)
    }
}

private struct RideSetup: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var insights: InsightsLoader
    @StateObject private var store: GameStore
    @State private var ride: Session?
    @FocusState private var isTyping: Bool
    private let member: HouseholdMember

    private struct Session: Identifiable {
        let id = UUID()
        let plan: RidePlan
    }

    init(member: HouseholdMember) {
        self.member = member
        _store = StateObject(wrappedValue: GameStore(member: member))
    }

    private var plan: RidePlan { store.book.ride }
    private var zone: HeartRateRange? { HeartRateRange(zone: ZoneTwo.zone, maxHeartRate: app.workoutMaxHeartRate) }

    var body: some View {
        let units = training.profile.units
        List {
            Section {
                RidePoster(ground: plan.ground).frame(height: 210).listRowInsets(EdgeInsets())
            }
            Section {
                Picker("Ride", selection: binding(\.goal)) {
                    Text("Zone 2").tag(RideGoal.zoneTwo)
                    Text("Intervals").tag(RideGoal.intervals)
                }
                .pickerStyle(.segmented)
                if plan.goal == .intervals {
                    Picker("Climbs", selection: binding(\.intervals)) {
                        ForEach(RideIntervals.allCases) { Text($0.title).tag($0) }
                    }
                } else if let zone {
                    LabeledContent("Your Zone 2", value: "\(zone.low)–\(zone.high) bpm")
                }
                Picker("Trail", selection: binding(\.ground)) {
                    Text("Mountain bike").tag(RideGround.mountainBike)
                    Text("Road").tag(RideGround.road)
                }
                if training.allowsOwnerServices, plan.goal == .zoneTwo { ZoneTwoHeartRateNote(heartRate: app.heartRate) }
            } footer: {
                Text(plan.goal == .intervals ? "Every climb is hard work, and every way down is a rest."
                     : zone == nil ? "Add your birthday in Apple Health, or your max heart rate in Settings > Heart rate, to see your Zone 2."
                     : "The hills get easier when your heart rate goes over Zone 2, and come back when it settles.")
            }
            Section {
                LabeledContent("Distance") {
                    HStack {
                        TextField("Distance", value: distance(units), format: .number.precision(.fractionLength(0...1)))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .focused($isTyping)
                        Text(units.distanceUnit)
                    }
                }
                HStack {
                    ForEach([5, 10, 20, 50], id: \.self) { amount in
                        Button {
                            isTyping = false
                            distance(units).wrappedValue = Double(amount)
                        } label: {
                            Text("\(amount)").lineLimit(1).minimumScaleFactor(0.4)
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                    }
                }
                Stepper(value: binding(\.steadyWatts), in: RidePlan.steadyWattsRange, step: 10) {
                    LabeledContent("Steady power", value: "\(plan.steadyWatts) W")
                }
            } footer: {
                Text("About \(Duration.seconds(plan.estimatedSeconds).formatted(.units(allowed: [.hours, .minutes], width: .wide))) at your power. Any distance works. Steady power is what you can hold for about an hour.")
            }
            Section {
                NavigationLink { BikeTestView() } label: { Label("Bike test", systemImage: "antenna.radiowaves.left.and.right") }
            } footer: {
                if let error = store.saveError { Text(error) }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Bike rides")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { isTyping = false }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: start) { Text("Ride a new trail").font(.headline).frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(DesignTokens.spaceMD)
                .background(.regularMaterial)
        }
        .fullScreenCover(item: $ride) { session in
            BikeRidePlayView(plan: session.plan, zone: session.plan.goal == .zoneTwo ? zone : nil, profileID: member.id) { ride = nil }
        }
    }

    private func start() {
        let wasTyping = isTyping
        isTyping = false
        Task {
            // A distance still being typed counts once its field lets go.
            if wasTyping { try? await Task.sleep(for: .milliseconds(150)) }
            let kilograms = training.allowsOwnerServices ? insights.latestWeightKg : nil
            ride = Session(plan: plan.onTrail(.random(in: .min ... .max), riderKilograms: kilograms))
        }
    }

    private func binding<Value>(_ path: WritableKeyPath<RidePlan, Value>) -> Binding<Value> {
        Binding(get: { plan[keyPath: path] }, set: { value in store.update { $0.ride[keyPath: path] = value } })
    }

    private func distance(_ units: UnitSystem) -> Binding<Double> {
        Binding(get: { units.displayDistance(meters: plan.metres) }, set: { value in
            guard value.isFinite else { return }
            store.update { $0.ride.metres = max(units.meters(fromDisplay: value), RidePlan.leastMetres) }
        })
    }
}

/// A still from a ride like the one you're setting up.
private struct RidePoster: View {
    let ground: RideGround

    var body: some View {
        Canvas { context, size in
            if let still = Self.stills[ground] { RideScene(ride: still).draw(in: context, size: size) }
        }
        .accessibilityHidden(true)
    }

    private static let stills: [RideGround: BikeRide] = Dictionary(uniqueKeysWithValues: RideGround.allCases.map { ground in
        var ride = BikeRide(plan: RidePlan(goal: .intervals, intervals: .punches, ground: ground, metres: 5_000, steadyWatts: 180, seed: ground == .road ? 4 : 7))
        while !ride.isOver, ride.elapsed < 600, ground == .road ? !(ride.section.isWork && ride.grade > 0.04) : ride.lift < 0.6 {
            ride.advance(0.05, input: RideInput(watts: ride.targetWatts ?? 180, cadence: 85))
        }
        return (ground, ride)
    })
}

extension RideIntervals {
    var title: LocalizedStringKey {
        switch self {
        case .punches: "Short and steep"
        case .climbs: "3 minutes"
        case .longClimbs: "8 minutes"
        }
    }
}

extension RidePlan {
    /// The name of its workout.
    var title: String {
        switch (goal, ground) {
        case (.zoneTwo, .road): String(localized: "Zone 2 road ride")
        case (.zoneTwo, .mountainBike): String(localized: "Zone 2 trail ride")
        case (.intervals, .road): String(localized: "Interval road ride")
        case (.intervals, .mountainBike): String(localized: "Interval trail ride")
        }
    }
}
