import SwiftUI

struct FitnessMachineConnectionView: View {
    @ObservedObject var bike: BluetoothFitnessMachine
    let machine: RogueEchoMachine
    let pairing: RogueEchoPairing?
    var disconnectOnDismiss = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    switch bike.state {
                    case .connecting:
                        ProgressView("Connecting to monitor…")
                        Button("Cancel connection") { bike.disconnect() }
                    case .connected:
                        Label(bike.connectedName ?? String(localized: "Monitor connected"), systemImage: "checkmark.circle")
                        Button("Disconnect", role: .destructive) { bike.disconnect() }
                    case .idle, .scanning, .failed:
                        if case .failed(let message) = bike.state {
                            Text(message).foregroundStyle(.secondary)
                        }
                        ForEach(bike.devices) { device in
                            Button(device.name) { bike.connect(device, remembering: pairing) }
                        }
                        if bike.state == .scanning {
                            ProgressView("Looking for monitors…")
                        } else {
                            if let pairing, pairing.device() != nil {
                                Button("Reconnect saved monitor") { bike.reconnect(pairing) }
                            }
                            Button("Scan for monitors") { bike.scan(for: machine) }
                        }
                    }
                    if let pairing, pairing.device() != nil, bike.state != .connecting, bike.state != .scanning {
                        Button("Forget monitor", role: .destructive) {
                            pairing.forget()
                            bike.disconnect()
                        }
                    }
                } footer: {
                    if bike.state != .connected {
                        Text("On the Rogue M2, open Connect, then choose Connect App. If the Rogue App is connected, disconnect it first.")
                    }
                }
            }
            .navigationTitle(pairing == nil ? Text("Bluetooth bike") : Text(LocalizedStringKey(machine.equipment.displayName)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onAppear {
                if bike.state == .idle { bike.scan(for: machine) }
            }
            .onDisappear {
                if disconnectOnDismiss { bike.disconnect() }
                else { bike.stopManualScan() }
            }
        }
    }
}

struct RogueEchoPairingSettings: View {
    let pairing: RogueEchoPairing
    @StateObject private var monitor = BluetoothFitnessMachine()

    var body: some View {
        FitnessMachineConnectionView(bike: monitor, machine: pairing.machine, pairing: pairing,
                                     disconnectOnDismiss: true)
    }
}

struct FitnessMachineMetricsView: View {
    let data: FitnessMachineData
    let units: UnitSystem
    /// Side by side with the number above its name, for a phone turned sideways.
    var isCompact = false

    var body: some View {
        if isCompact {
            HStack(alignment: .top, spacing: DesignTokens.spaceSM) { rows }
                .labeledContentStyle(NumberAboveName())
                .monospacedDigit()
        } else {
            VStack(spacing: DesignTokens.spaceXS) { rows }
                .monospacedDigit()
        }
    }

    private struct NumberAboveName: LabeledContentStyle {
        func makeBody(configuration: Configuration) -> some View {
            VStack(spacing: 0) {
                configuration.content.font(.headline)
                configuration.label.font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var rows: some View {
        if let watts = data.powerWatts { LabeledContent("Power", value: "\(watts.formatted()) W") }
        if let rpm = data.cadenceRPM {
            LabeledContent("Cadence", value: "\(rpm.formatted(.number.precision(.fractionLength(0...1)))) rpm")
        }
        if let strokes = data.strokesPerMinute {
            LabeledContent("Stroke rate", value: "\(strokes.formatted(.number.precision(.fractionLength(0...1)))) spm")
        }
        if let pace = data.paceSecondsPer500Meters, pace > 0 {
            LabeledContent("Pace", value: "\(ActiveWorkoutView.clock(TimeInterval(pace))) / 500 m")
        }
        if let speed = data.speedKilometersPerHour {
            let display = units.displayDistance(meters: speed * 1000)
            LabeledContent("Speed", value: "\(display.formatted(.number.precision(.fractionLength(1)))) \(units.distanceUnit)/h")
        }
    }
}

struct FitnessMachineSummaryRows: View {
    let summary: FitnessMachineSummary
    let units: UnitSystem

    var body: some View {
        if let meters = summary.distanceMeters {
            let distance = units.displayDistance(meters: Double(meters))
            LabeledContent("Distance", value: "\(distance.formatted(.number.precision(.fractionLength(2)))) \(units.distanceUnit)")
        }
        if let calories = summary.energyKilocalories {
            LabeledContent("Calories", value: "\(calories.formatted()) kcal")
        }
        if let watts = summary.peakPowerWatts {
            LabeledContent("Peak power", value: "\(watts.formatted()) W")
        }
    }
}
