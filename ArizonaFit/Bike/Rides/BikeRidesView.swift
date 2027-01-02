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
                RidePoster(ground: plan.ground, isAhead: plan.isAhead).frame(height: 210).listRowInsets(EdgeInsets())
            }
            Section {
                Picker("Ride", selection: binding(\.goal)) {
                    Text("Zone 2").tag(RideGoal.zoneTwo)
                    Text("Intervals").tag(RideGoal.intervals)
                    Text("Free ride").tag(RideGoal.freeRide)
                }
                .pickerStyle(.segmented)
                if plan.goal == .intervals {
                    Picker("Climbs", selection: binding(\.intervals)) {
                        ForEach(RideIntervals.allCases) { Text($0.title).tag($0) }
                    }
                } else if plan.goal == .zoneTwo, let zone {
                    LabeledContent("Your Zone 2", value: "\(zone.low)–\(zone.high) bpm")
                }
                Picker("Trail", selection: binding(\.ground)) {
                    Text("Mountain bike").tag(RideGround.mountainBike)
                    Text("Road").tag(RideGround.road)
                }
                if training.allowsOwnerServices, plan.goal == .zoneTwo { ZoneTwoHeartRateNote(heartRate: app.heartRate) }
            } footer: {
                Text(plan.goal == .intervals ? "Every climb is hard work, and every way down is a rest."
                     : plan.goal == .freeRide ? "Hills as they come, bigger than on a Zone 2 ride. Ride how you feel, or set a watt target to hold."
                     : zone == nil ? "Add your birthday in Apple Health, or your max heart rate in Settings > Heart rate, to see your Zone 2."
                     : "The hills get easier when your heart rate goes over Zone 2, and come back when it settles.")
            }
            Section {
                NumberField(title: "Distance", value: Binding(get: { distance(units).wrappedValue },
                                                              set: { if let new = $0 { distance(units).wrappedValue = new } }),
                            unit: units.distanceUnit, range: 1...6_000, start: 10, fractionDigits: 1)
                HStack {
                    ForEach([5, 10, 20, 50], id: \.self) { amount in
                        Button {
                            Keyboard.dismiss()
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
                WattTargetFields(target: binding(\.wattTarget), start: startingTarget)
            } footer: {
                Text(plan.goal == .intervals ? "Sets the watts for the climbs, in place of a share of your steady power. With a different end, each climb moves closer to it."
                     : "Watts to hold between the warm-up and the cool-down. With a different end, the target moves there evenly along the way.")
            }
            Section {
                Picker("View", selection: Binding(get: { plan.look ?? .ahead }, set: { look in store.update { $0.ride.look = look } })) {
                    Text("From behind").tag(RideLook.ahead)
                    Text("From the side").tag(RideLook.side)
                }
                if plan.isAhead {
                    Toggle(plan.ground == .mountainBike ? "Rocks and forks" : "Forks",
                           isOn: Binding(get: { plan.obstacles != false }, set: { isOn in store.update { $0.ride.obstacles = isOn } }))
                }
                Toggle("Pacer", isOn: Binding(get: { plan.pacerWatts != nil }, set: { isOn in store.update { $0.ride.pacerWatts = isOn ? $0.ride.steadyWatts : nil } }))
                if let watts = plan.pacerWatts {
                    Stepper(value: Binding(get: { watts }, set: { watts in store.update { $0.ride.pacerWatts = watts } }), in: RidePlan.steadyWattsRange, step: 5) {
                        LabeledContent("Pacer’s power", value: "\(watts) W")
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                    if plan.pacerWatts != nil {
                        Text(plan.goal == .intervals ? "The pacer rides the climbs and the rests at their share of its power, on the same trail."
                             : "The pacer holds its power on the same trail. Stay with it, or leave it behind.")
                    }
                    if plan.hasObstacles {
                        Text("On the Zwift frame the d-pad steers, A sprints, B marks a lap, Y pauses, up turns Zone 2 auto shift on or off, and down hides the pacer. Without it, the same buttons are on the screen.")
                    }
                }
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
                Button("Done") { Keyboard.dismiss() }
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
            BikeRidePlayView(plan: session.plan, zone: zone, profileID: member.id) { ride = nil }
        }
    }

    private func start() {
        Keyboard.dismiss()
        let kilograms = training.allowsOwnerServices ? insights.latestWeightKg : nil
        ride = Session(plan: plan.onTrail(.random(in: .min ... .max), riderKilograms: kilograms))
    }

    /// Where a new target starts: what the climbs ask for now, or an easy steady effort.
    private var startingTarget: Int {
        let effort = plan.goal == .intervals ? plan.intervals.effort : plan.goal == .zoneTwo ? 0.68 : 0.8
        return Int((effort * Double(plan.steadyWatts) / WattTarget.step).rounded() * WattTarget.step)
    }

    private func binding<Value>(_ path: WritableKeyPath<RidePlan, Value>) -> Binding<Value> {
        Binding(get: { plan[keyPath: path] }, set: { value in store.update { $0.ride[keyPath: path] = value } })
    }

    private func distance(_ units: UnitSystem) -> Binding<Double> {
        Binding(get: { units.displayDistance(meters: plan.metres) }, set: { value in
            guard value.isFinite else { return }
            store.update { $0.ride.metres = RidePlan.rideable(units.meters(fromDisplay: value)) }
        })
    }
}

/// A still from a ride like the one you're setting up.
private struct RidePoster: View {
    let ground: RideGround
    let isAhead: Bool

    var body: some View {
        Canvas { context, size in
            guard let still = Self.stills[ground] else { return }
            if isAhead { RoadScene(ride: still).draw(in: context, size: size) } else { RideScene(ride: still).draw(in: context, size: size) }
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
        case (.freeRide, .road): String(localized: "Free road ride")
        case (.freeRide, .mountainBike): String(localized: "Free trail ride")
        }
    }
}
