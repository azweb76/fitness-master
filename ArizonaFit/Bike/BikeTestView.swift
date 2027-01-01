import SwiftUI
import UIKit

/// Connects to the smart trainer and the Zwift handlebar, and lets the shifters change the trainer's resistance.
/// When something doesn't connect it says which one, and what was found.
struct BikeTestView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var household: HouseholdStore
    @EnvironmentObject private var training: TrainingStore
    @EnvironmentObject private var insights: InsightsLoader
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var drive = BikeDrive()

    /// A gentle climb, so that every gear feels different.
    static let testRoad = 0.02

    private var profileID: UUID { household.active.id }
    private var kilograms: Double? { training.allowsOwnerServices ? insights.latestWeightKg : nil }

    var body: some View {
        List {
            TrainerSection(trainer: drive.trainer) {
                drive.trainer.searchAgain(BikePairing(profileID: profileID, role: .trainer), riderKilograms: drive.riderKilograms)
            }
            ShifterSection(shifters: drive.shifters) {
                drive.shifters.searchAgain(BikePairing(profileID: profileID, role: .shifters))
            }
            GearSection(drive: drive, trainer: drive.trainer)
            if training.allowsOwnerServices { ZoneSection(drive: drive, heartRate: app.heartRate, health: app.health) }
            CalibrationSection(drive: drive)
        }
        .navigationTitle("Bike test")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { CopyResults(drive: drive) }
        }
        .onAppear {
            drive.road = Self.testRoad
            drive.heartRate = { [heartRate = app.heartRate] in heartRate.latestWorkoutSample }
            UIApplication.shared.isIdleTimerDisabled = true
            drive.connect(profileID: profileID, riderKilograms: kilograms)
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            drive.disconnect()
            if drive.heldZone != nil, app.activeWorkout == nil { app.heartRate.stop() }
            drive.hold(nil)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: drive.connect(profileID: profileID, riderKilograms: kilograms)
            case .inactive: drive.rest()
            case .background: drive.disconnect()
            @unknown default: break
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while (try? await Task.sleep(for: .milliseconds(100))) != nil { drive.update(0.1) }
        }
    }
}

/// How one device is doing, in a line.
struct DeviceStatus: View {
    let title: LocalizedStringKey
    let name: String?
    let isConnected: Bool
    let isWorking: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Very large text gets a line of its own for the status.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        HStack(spacing: DesignTokens.spaceSM) {
            if isWorking {
                ProgressView()
            } else {
                Image(systemName: isConnected ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(isConnected ? DesignTokens.complete : DesignTokens.partial)
            }
            layout {
                VStack(alignment: .leading, spacing: DesignTokens.spaceXXS) {
                    Text(title).font(.headline)
                    if let name { Text(name).font(.caption).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(isConnected ? "Connected" : isWorking ? "Connecting…" : "Not connected").foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct TrainerSection: View {
    @ObservedObject var trainer: SmartTrainer
    let searchAgain: () -> Void

    var body: some View {
        Section {
            DeviceStatus(title: "Trainer", name: trainer.name, isConnected: trainer.state == .connected,
                         isWorking: trainer.state == .scanning || trainer.state == .connecting)
            switch trainer.state {
            case .connected:
                LabeledContent("Resistance signal", value: trainer.signal?.name ?? String(localized: "None"))
                if trainer.signals.count > 1 {
                    Button("Try the other signal") {
                        if let other = trainer.signals.first(where: { $0 != trainer.signal }) { trainer.use(other) }
                    }
                }
                if let firmware = trainer.firmware { LabeledContent("Firmware", value: firmware) }
                if trainer.signal == nil {
                    Text("This trainer sends its numbers, but offers no way to change its resistance.").foregroundStyle(DesignTokens.partial)
                }
            case .scanning, .connecting:
                Text("Pedal to wake the trainer. Close Zwift and the Tacx app on every device, because it talks to one app at a time.")
                    .font(.footnote).foregroundStyle(.secondary)
            case .failed(let message):
                Text(message)
            case .idle:
                EmptyView()
            }
            if trainer.state != .connected {
                ForEach(trainer.devices) { device in
                    Button(device.name) { trainer.pick(device) }
                }
            }
            if trainer.state != .scanning { Button("Look for another trainer", action: searchAgain) }
        }
    }
}

private struct ShifterSection: View {
    @ObservedObject var shifters: RideShifters
    let searchAgain: () -> Void

    var body: some View {
        Section {
            DeviceStatus(title: "Zwift handlebar", name: shifters.name, isConnected: shifters.state == .connected,
                         isWorking: shifters.state == .scanning || shifters.state == .connecting)
            switch shifters.state {
            case .connected:
                if shifters.side == .right {
                    Text("Only the right side was found, so only its buttons work. Press a button on the left side, then look again.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                LabeledContent("Last button", value: shifters.lastButtons.map(Self.describe) ?? String(localized: "None yet"))
            case .scanning, .connecting:
                Text("Press any button on both sides of the handlebar to wake it.").font(.footnote).foregroundStyle(.secondary)
            case .failed(let message):
                Text(message)
            case .idle:
                EmptyView()
            }
            if shifters.state != .scanning { Button("Look for another handlebar", action: searchAgain) }
        }
    }

    /// What a press was taken for. A button that isn't a shifter shows its number, which tells how to add it.
    static func describe(_ buttons: UInt32) -> String {
        if buttons & RideShifterReader.easier != 0 { return String(localized: "Left shifter: easier") }
        if buttons & RideShifterReader.harder != 0 { return String(localized: "Right shifter: harder") }
        if let button = RideButton.allCases.first(where: { buttons & $0.rawValue != 0 }) { return button.name }
        return String(localized: "Button \(String(buttons, radix: 16)), not a shifter")
    }
}

private struct GearSection: View {
    @ObservedObject var drive: BikeDrive
    @ObservedObject var trainer: SmartTrainer
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let numbers = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: DesignTokens.spaceSM)) : AnyLayout(HStackLayout(alignment: .top))
        TimelineView(.periodic(from: .now, by: 0.5)) { timeline in
            let now = trainer.reading.current(at: timeline.date)
            VStack(spacing: DesignTokens.spaceMD) {
                HStack {
                    shiftButton(.easier, "minus", "Easier gear")
                    VStack(spacing: 0) {
                        Text("Gear").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text("\(drive.gears.number)")
                            .font(.system(size: 76, weight: .black, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .animation(.snappy, value: drive.gears.number)
                        Text("of \(VirtualGears.count)").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    shiftButton(.harder, "plus", "Harder gear")
                }
                numbers {
                    number("Power", "\(Int(now.watts.rounded())) W")
                    number("Cadence", "\(Int(now.cadence.rounded()))")
                    // How hard the trainer really pushes back, from its own numbers.
                    number("Resistance", now.speed > 1 ? "\(Int((now.watts / now.speed).rounded())) N" : "–")
                }
                Text(answer).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DesignTokens.spaceXS)
        }
    }

    private var answer: LocalizedStringKey {
        guard trainer.state == .connected, trainer.signal != nil else { return "Connect the trainer, then shift to feel the resistance change." }
        let slope = "\((trainer.grade * 100).formatted(.number.precision(.fractionLength(1))))%"
        switch trainer.reply {
        case .accepted: return "The trainer took the last change. Slope sent: \(slope)"
        case .refused: return "The trainer refused the last change. Slope sent: \(slope)"
        case .none: return "Slope sent: \(slope)"
        }
    }

    private func shiftButton(_ shift: Shift, _ symbol: String, _ title: LocalizedStringKey) -> some View {
        Button { drive.shift(shift) } label: {
            Image(systemName: symbol).font(.title2.weight(.bold)).frame(width: 56, height: 56)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .accessibilityLabel(title)
    }

    private func number(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.title2.weight(.bold)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Lets the bike shift by itself, to keep a heart rate in Zone 2.
private struct ZoneSection: View {
    @ObservedObject var drive: BikeDrive
    @ObservedObject var heartRate: LiveHeartRate
    @ObservedObject var health: HealthService
    @EnvironmentObject private var app: AppModel
    @State private var settingUp = false

    private var zone: HeartRateRange? { HeartRateRange(zone: ZoneTwo.zone, maxHeartRate: health.maxHeartRate) }

    var body: some View {
        Section {
            Toggle("Hold Zone 2 for me", isOn: Binding(get: { drive.heldZone != nil }, set: { $0 ? begin() : end() })).disabled(zone == nil)
            if drive.heldZone != nil {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    if let shifter = drive.zoneShifter {
                        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                            if heartRate.source == .off { Text("Choose your watch or a heart-rate sensor first.") } else { LiveHeartRateBadge(heartRate: heartRate) }
                            Text(advice(shifter)).foregroundStyle(.secondary)
                            if let share = shifter.share { LabeledContent("Time in Zone 2", value: share.formatted(.percent.precision(.fractionLength(0)))) }
                        }
                    }
                }
            }
            if let zone { LabeledContent("Your Zone 2", value: "\(zone.low)–\(zone.high) bpm") }
            Button("Heart rate settings") { settingUp = true }
                .sheet(isPresented: $settingUp, onDismiss: restart) { settings }
        } footer: {
            if zone == nil {
                Text("Add your birthday in Apple Health, or your max heart rate in Settings > Heart rate, to see your Zone 2.")
            } else {
                Text("It shifts one gear at a time and then waits, because your heart takes most of a minute to follow your legs. Your own shifts still work: after you go easier, it won’t go back up until you do.")
            }
        }
    }

    private var settings: some View {
        NavigationStack {
            List {
                HeartRateSettingsSection(heartRate: heartRate, health: health)
                MaxHeartRateSection(health: health)
            }
            .navigationTitle("Heart rate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { settingUp = false } } }
        }
    }

    private func advice(_ shifter: ZoneShifter) -> LocalizedStringKey {
        switch shifter.status {
        case .noHeartRate: "Not shifting until your heart rate comes in."
        case .notPedaling: "Start pedaling, at a pace you can keep up."
        case .slowPedals: "Pedal a little faster, so it can use a harder gear."
        case .below: shifter.ceiling == drive.gears.number ? "Below Zone 2. Shift up yourself to let it go harder." : "On the way up to Zone 2."
        case .inZone: "In Zone 2. Keep this cadence."
        case .above: "Above Zone 2, going easier."
        }
    }

    private func begin() {
        drive.hold(zone)
        if heartRate.source == .off { settingUp = true } else { listen() }
    }

    private func end() {
        drive.hold(nil)
        if app.activeWorkout == nil { heartRate.stop() }
    }

    /// The same indoor mode as a HIIT class.
    private func listen() {
        if app.activeWorkout == nil, !heartRate.isRunning { heartRate.start(kind: .hiit) }
    }

    /// The source or the zone may be another one now.
    private func restart() {
        guard let held = drive.heldZone else { return }
        // Without a max heart rate there's no zone left to hold.
        guard let zone else { return end() }
        if held != zone { drive.hold(zone) }
        if app.activeWorkout == nil { heartRate.stop() }
        listen()
    }
}

extension RideButton {
    var name: String {
        switch self {
        case .left: String(localized: "D-pad left: steer")
        case .right: String(localized: "D-pad right: steer")
        case .up: String(localized: "D-pad up: Zone 2 auto shift")
        case .down: String(localized: "D-pad down: pacer")
        case .a: String(localized: "A: sprint")
        case .b: String(localized: "B: lap")
        case .y: String(localized: "Y: pause")
        }
    }
}

/// Everything that sets how the gears feel. It works while you pedal, so you can feel each change.
private struct CalibrationSection: View {
    @ObservedObject var drive: BikeDrive
    private static let cadence = 80.0

    var body: some View {
        let usual = BikeCalibration(road: drive.calibration.road)
        Section {
            percent("Resistance level", \.level, BikeCalibration.levels, step: 5)
            percent("Gear 1", \.gearOne, BikeCalibration.gearOnes, step: 10)
            percent("Shift size", \.shiftSize, BikeCalibration.shiftSizes, step: 10)
            Picker("Push when you shift", selection: $drive.calibration.push) {
                Text("Off").tag(0)
                Text("Light").tag(1)
                Text("Medium").tag(2)
                Text("Strong").tag(3)
            }
            if drive.calibration != usual { Button("Back to the usual") { drive.calibration = usual } }
        } header: {
            Text("Calibration")
        } footer: {
            let least = drive.watts(gear: 1, cadence: Self.cadence), most = drive.watts(gear: VirtualGears.count, cadence: Self.cadence)
            let step = (most - least) / Double(VirtualGears.count - 1)
            Text("At \(Int(Self.cadence)) turns a minute, gear 1 takes about \(watts(least)) and every shift up adds about \(watts(step)). The level changes every gear. Everything is saved for next time.")
        }
    }

    private func watts(_ watts: Double) -> String { "\(Int(watts.rounded())) W" }

    private func percent(_ title: LocalizedStringKey, _ path: WritableKeyPath<BikeCalibration, Int>, _ range: ClosedRange<Int>, step: Int) -> some View {
        Stepper(value: Binding(get: { drive.calibration[keyPath: path] }, set: { drive.calibration[keyPath: path] = $0 }), in: range, step: step) {
            LabeledContent(title, value: "\(drive.calibration[keyPath: path])%")
        }
    }
}

/// The findings as text, to paste into a chat. Holds no names or addresses of devices.
private struct CopyResults: View {
    let drive: BikeDrive
    @State private var isCopied = false

    var body: some View {
        Button(isCopied ? "Copied" : "Copy results", systemImage: isCopied ? "checkmark" : "doc.on.doc") {
            UIPasteboard.general.string = report
            isCopied = true
        }
    }

    private var report: String {
        let trainer = drive.trainer, shifters = drive.shifters, now = trainer.reading.current(at: Date()), set = drive.calibration
        return """
        Bike test
        Trainer: \(trainer.state), model \(trainer.model ?? "unknown"), firmware \(trainer.firmware ?? "unknown")
        Services: \(trainer.services.map(\.uuidString).joined(separator: ", "))
        Signal: \(trainer.signal?.rawValue ?? "none") of \(trainer.signals.map(\.rawValue).joined(separator: ", ")), answer \(trainer.reply), devices heard \(trainer.seenCount)
        Handlebar: \(shifters.state), side \(shifters.side.map { "\($0)" } ?? "remembered"), last button \(shifters.lastButtons.map { String($0, radix: 16) } ?? "none")
        Level \(set.level)% of \(set.road)% road, gear 1 \(set.gearOne)%, shift size \(set.shiftSize)%, push \(set.push)
        Zone: \(drive.zoneShifter.map { "\($0.zone.low)-\($0.zone.high) bpm, \($0.status), \($0.shifts) shifts, share \($0.share ?? 0)" } ?? "off"), heart rate \(drive.heartRate().map { "\(Int($0.bpm)), \(Int(Date().timeIntervalSince($0.date))) s old" } ?? "none")
        Gear \(drive.gears.number), shifts \(drive.shiftCount), slope \(trainer.grade), \(Int(now.watts)) W, \(Int(now.cadence)) rpm, \(now.speed) m/s
        """
    }
}

private extension TrainerSignal {
    var name: String {
        switch self {
        case .tacx: String(localized: "Tacx (FE-C)")
        case .fitnessMachine: String(localized: "Standard (FTMS)")
        }
    }
}
