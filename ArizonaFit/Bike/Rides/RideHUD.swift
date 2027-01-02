import SwiftUI

/// Live numbers over a ride: watts and heart rate, what to hold, and how far to go.
struct RideHUD: View {
    @ObservedObject var frame: RideFrame
    let heartRate: LiveHeartRate?
    let units: UnitSystem
    let isRunning: Bool
    var showsPacer = true
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let ride = frame.ride, isShort = verticalSizeClass == .compact
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            HStack(alignment: .firstTextBaseline, spacing: DesignTokens.spaceXS) {
                Text("\(Int(frame.watts.rounded()))")
                    .font(.system(size: isShort ? 48 : 72, weight: .black, design: .rounded))
                    .monospacedDigit()
                Text("W").font(.title.weight(.heavy))
                if let heartRate { GameHeartRate(heartRate: heartRate) }
            }
            if isRunning {
                goal(ride).frame(maxWidth: isShort ? 320 : .infinity)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: DesignTokens.spaceMD) { road(ride); legs(ride) }
                    VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                        HStack(spacing: DesignTokens.spaceMD) { road(ride) }
                        HStack(spacing: DesignTokens.spaceMD) { legs(ride) }
                    }
                }
                if let banner = banner(ride) {
                    Text(banner.text)
                        .font(.title2.weight(.heavy))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .foregroundStyle(banner.isUrgent ? Color.white : .black)
                        .padding(.horizontal, DesignTokens.spaceMD)
                        .padding(.vertical, DesignTokens.spaceXS)
                        .background(banner.isUrgent ? Color.red : .yellow, in: Capsule())
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
        .padding(.horizontal, DesignTokens.spaceMD)
        .padding(.top, DesignTokens.spaceXS)
        .padding(.bottom, DesignTokens.spaceXL)
        .background(alignment: .top) {
            LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0), .init(color: .black.opacity(0.42), location: 0.8),
                                   .init(color: .black.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        }
        .accessibilityElement(children: .combine)
    }

    /// A heart rate to stay in on a zone 2 ride, and the watts to hold on an interval ride or one with a target.
    @ViewBuilder
    private func goal(_ ride: BikeRide) -> some View {
        if ride.plan.goal == .zoneTwo {
            if let heartRate, let zone = ride.zone { ZoneBar(heartRate: heartRate, zone: zone) }
        }
        if let target = ride.targetWatts {
            PowerBar(watts: frame.watts, target: target, tolerance: tolerance(ride, target),
                     limit: max(Double(ride.plan.steadyWatts) * 2, target * 1.5))
        }
    }

    /// On a climb more is fine. A steady target counts within a tenth, and easy ground is looser.
    private func tolerance(_ ride: BikeRide, _ target: Double) -> Double? {
        switch ride.section.kind {
        case .work: nil
        case .steady: target * WattTarget.tolerance
        case .warmUp, .coolDown, .rest: 0.15 * Double(ride.plan.steadyWatts)
        }
    }

    @ViewBuilder
    private func road(_ ride: BikeRide) -> some View {
        stat("Speed", units.speedText(ride.speed))
        stat("To go", units.distanceText(meters: max(ride.trail.length - ride.distance, 0)))
        stat("Slope", "\((ride.grade * 100).formatted(.number.precision(.fractionLength(1))))%")
        if showsPacer, let seconds = ride.pacerSeconds {
            stat(seconds > 0 ? "Pacer ahead" : "Pacer behind", ActiveWorkoutView.clock(abs(seconds)))
        }
    }

    @ViewBuilder
    private func legs(_ ride: BikeRide) -> some View {
        stat("Cadence", "\(Int(frame.cadence.rounded()))")
        stat("Time", ActiveWorkoutView.clock(ride.elapsed))
        stat("Now", ride.section.name)
    }

    private func stat(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.caption.weight(.semibold)).opacity(0.85)
            Text(value).font(.title3.weight(.heavy)).monospacedDigit().lineLimit(1)
        }
        .fixedSize()
    }

    private func banner(_ ride: BikeRide) -> (text: String, isUrgent: Bool)? {
        if let note = frame.note { return (note.text, note.isUrgent) }
        if let fork = ride.forkAhead {
            return (fork.high == .left ? String(localized: "Fork: left goes over the hill") : String(localized: "Fork: right goes over the hill"), false)
        }
        guard ride.plan.goal == .intervals else { return nil }
        if ride.section.isWork, let watts = ride.targetWatts {
            let target = Int(watts.rounded())
            guard let left = ride.secondsLeft else { return (String(localized: "Climb: \(target) W"), true) }
            return (String(localized: "Climb: \(target) W, \(ActiveWorkoutView.clock(left)) left"), true)
        }
        if let seconds = ride.secondsToClimb, let next = ride.trail.nextWork(after: ride.distance), let effort = next.effort {
            return (String(localized: "Climb in \(Int(seconds.rounded(.up))) s: \(Int((effort * Double(ride.plan.steadyWatts)).rounded())) W"), false)
        }
        return nil
    }
}

/// Your heart rate against the zone, which is the lighter band.
private struct ZoneBar: View {
    @ObservedObject var heartRate: LiveHeartRate
    let zone: HeartRateRange

    var body: some View {
        let low = Double(zone.low), high = Double(zone.high), from = low - 35, span = high + 35 - from
        let bpm = heartRate.isRunning ? heartRate.bpm : nil
        VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(.black.opacity(0.35)).frame(height: 12)
                    Capsule().fill(.green.opacity(0.75))
                        .frame(width: width * (high - low) / span, height: 12)
                        .offset(x: width * (low - from) / span)
                    if let bpm {
                        Capsule().fill(.white).frame(width: 6, height: 24)
                            .offset(x: (width * (bpm - from) / span - 3).clamped(to: 0...max(width - 6, 0)))
                            .animation(.smooth, value: bpm)
                    }
                }
            }
            .frame(height: 24)
            Text(label(bpm)).font(.subheadline.weight(.bold)).monospacedDigit().fixedSize(horizontal: false, vertical: true)
        }
    }

    private func label(_ bpm: Double?) -> LocalizedStringKey {
        guard let bpm else { return "Zone 2: \(zone.low) to \(zone.high) bpm. Waiting for your heart rate." }
        switch zone.status(bpm, margin: ZoneCoach.margin) {
        case .below: return "Zone 2: \(zone.low) to \(zone.high) bpm. A little harder."
        case .inZone: return "Zone 2: \(zone.low) to \(zone.high) bpm. Right there."
        case .above: return "Zone 2: \(zone.low) to \(zone.high) bpm. Ease off."
        }
    }
}

/// The gear you're in and the hills to come. Without the handlebar you shift here.
struct RideDeck: View {
    @ObservedObject var frame: RideFrame
    @ObservedObject var drive: BikeDrive
    @ObservedObject var shifters: RideShifters
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isShort: Bool { verticalSizeClass == .compact }

    var body: some View {
        HStack(spacing: DesignTokens.spaceMD) {
            HStack(spacing: DesignTokens.spaceXS) {
                if shifters.state != .connected { shiftButton(.easier, "minus", "Easier gear") }
                VStack(spacing: 0) {
                    Text(drive.heldZone == nil ? "Gear" : "Auto gear").font(.caption.weight(.semibold)).opacity(0.85).fixedSize()
                    Text("\(drive.gears.number)")
                        .font(.system(size: 40, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: drive.gears.number)
                }
                .frame(minWidth: 54)
                .accessibilityElement(children: .combine)
                if shifters.state != .connected { shiftButton(.harder, "plus", "Harder gear") }
            }
            Canvas { context, size in
                RideProfile(trail: frame.ride.trail, distance: frame.ride.distance).draw(in: context, size: size)
            }
            .frame(height: 56)
            .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, DesignTokens.spaceMD)
        .padding(.vertical, DesignTokens.spaceXS)
        .background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        // On a phone held sideways it stands to the right, clear of the rider.
        .frame(maxWidth: isShort ? 380 : 520)
        .padding(DesignTokens.spaceSM)
        .frame(maxWidth: .infinity, alignment: isShort ? .trailing : .center)
    }

    private func shiftButton(_ shift: Shift, _ symbol: String, _ title: LocalizedStringKey) -> some View {
        CircleButton(title: title, symbol: symbol) { drive.shift(shift) }
    }
}

/// What the frame's buttons do, on the screen: steering when the d-pad isn't there, a sprint, a lap, and the deck.
struct RideControls: View {
    @ObservedObject var runner: BikeRideRunner
    @ObservedObject var frame: RideFrame
    @ObservedObject var drive: BikeDrive
    @ObservedObject var shifters: RideShifters
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        // The d-pad is on the left half of the handlebar. Without it you steer here.
        let steers = frame.ride.plan.hasObstacles && !(shifters.state == .connected && shifters.side != .right)
        if verticalSizeClass == .compact {
            // The middle stays clear: that's where you ride.
            HStack(alignment: .bottom, spacing: DesignTokens.spaceXS) {
                if steers { steer(-1) }
                sprint
                lap
                Spacer(minLength: 120)
                RideDeck(frame: frame, drive: drive, shifters: shifters).frame(maxWidth: 320)
                if steers { steer(1) }
            }
            .padding(.horizontal, DesignTokens.spaceSM)
            .padding(.bottom, DesignTokens.spaceXS)
        } else {
            VStack(spacing: 0) {
                HStack(spacing: DesignTokens.spaceSM) {
                    if steers { steer(-1) }
                    Spacer()
                    sprint
                    lap
                    Spacer()
                    if steers { steer(1) }
                }
                .padding(.horizontal, DesignTokens.spaceMD)
                RideDeck(frame: frame, drive: drive, shifters: shifters)
            }
        }
    }

    /// Steers for as long as it's held.
    private func steer(_ way: Double) -> some View {
        Image(systemName: way < 0 ? "arrowtriangle.left.fill" : "arrowtriangle.right.fill")
            .font(.title2.weight(.bold))
            .foregroundStyle(.white)
            .frame(width: 64, height: 64)
            .background(.black.opacity(0.4), in: Circle())
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in runner.touchSteer = way }.onEnded { _ in runner.touchSteer = 0 })
            .accessibilityLabel(way < 0 ? Text("Steer left") : Text("Steer right"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { runner.nudge(way) }
    }

    /// Fills up as the sprint gets ready.
    private var sprint: some View {
        let boost = frame.ride.boost
        return Button { runner.sprint() } label: {
            Image(systemName: "bolt.fill")
                .font(.title3.weight(.bold))
                .foregroundStyle(boost.isOn ? .black : .white)
                .frame(width: 52, height: 52)
                .background(boost.isOn ? Color.yellow : .black.opacity(0.35), in: Circle())
                .overlay { Circle().trim(from: 0, to: boost.isOn ? boost.left / BikeRide.Boost.seconds : boost.charge).stroke(.yellow, lineWidth: 4).rotationEffect(.degrees(-90)).padding(2) }
                .opacity(boost.isReady || boost.isOn ? 1 : 0.6)
        }
        .accessibilityLabel("Sprint")
        .accessibilityValue(boost.isOn ? Text("On") : boost.isReady ? Text("Ready") : Text("\(Int((boost.charge * 100).rounded()))%"))
    }

    private var lap: some View {
        CircleButton(title: "Lap", symbol: "flag.checkered") { runner.lap() }
    }
}

extension RideSection {
    var name: String {
        switch kind {
        case .warmUp: String(localized: "Warm-up")
        case .coolDown: String(localized: "Cool-down")
        case .work(let number): String(localized: "Climb \(number)")
        case .rest: String(localized: "Easy")
        case .steady: String(localized: "Steady")
        }
    }
}

extension UnitSystem {
    /// "14.2 mph" or "22.9 km/h".
    func speedText(_ metresPerSecond: Double) -> String {
        let speed = displayDistance(meters: metresPerSecond * 3600).formatted(.number.precision(.fractionLength(1)))
        return self == .imperial ? String(localized: "\(speed) mph") : String(localized: "\(speed) km/h")
    }

    /// "420 ft" or "128 m".
    func climbText(_ metres: Double) -> String {
        self == .imperial ? String(localized: "\(Int((metres / 0.3048).rounded())) ft") : String(localized: "\(Int(metres.rounded())) m")
    }
}
