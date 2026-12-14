import SwiftUI

/// Settings → Heart rate: where live heart rate comes from during phone workouts.
struct HeartRateSettingsSection: View {
    @ObservedObject var heartRate: LiveHeartRate
    @ObservedObject var bluetooth: BluetoothHeartRateMonitor
    let health: HealthService

    init(heartRate: LiveHeartRate, health: HealthService) {
        self.heartRate = heartRate
        self.bluetooth = heartRate.bluetooth
        self.health = health
    }

    var body: some View {
        Section {
            Picker("Live heart rate", selection: Binding(
                get: { heartRate.source },
                set: { source in
                    heartRate.source = source
                    // Ask again so Health includes writing heart rate with workouts.
                    if source != .off { Task { await health.requestAccess() } }
                })) {
                ForEach(HeartRateSource.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if heartRate.source == .appleWatch {
                Toggle("Count reps with Apple Watch", isOn: $heartRate.countRepsWithWatch)
            }
            if heartRate.source == .bluetooth {
                NavigationLink {
                    HeartRateSensorView(bluetooth: bluetooth)
                } label: {
                    LabeledContent("Sensor", value: bluetooth.savedSensor?.name ?? "Choose…")
                }
            }
        } header: {
            Text("Heart rate")
        } footer: {
            switch heartRate.source {
            case .off:
                Text("Show your heart rate during phone workouts using your Apple Watch or a Bluetooth chest strap or armband.")
            case .appleWatch:
                Text("When a workout starts on your iPhone, Fitness Master opens on your Apple Watch and sends your heart rate to the phone. Keep the watch app open. Rep counting uses the watch's motion sensors for exercises that move your wrist (squats, curls, presses, rows) and push-ups; check the count before you finish each set.")
            case .bluetooth:
                Text("Works with standard Bluetooth heart-rate sensors (chest straps and armbands). Readings are saved with the workout and to Apple Health.")
            }
        }
    }
}

/// Find and choose a Bluetooth heart-rate sensor.
struct HeartRateSensorView: View {
    @ObservedObject var bluetooth: BluetoothHeartRateMonitor

    var body: some View {
        List {
            if let saved = bluetooth.savedSensor {
                Section("Your sensor") {
                    LabeledContent(saved.name) {
                        if let bpm = bluetooth.bpm { Text("\(bpm) bpm").monospacedDigit() }
                    }
                    Button("Test connection") { bluetooth.connect() }
                    Button("Forget sensor", role: .destructive) { bluetooth.forget() }
                }
            }
            Section {
                if case .unavailable(let reason) = bluetooth.state {
                    Text(reason).foregroundStyle(.secondary)
                }
                ForEach(bluetooth.found) { sensor in
                    Button {
                        bluetooth.choose(sensor)
                    } label: {
                        HStack {
                            Label(sensor.name, systemImage: "heart.circle")
                            Spacer()
                            if sensor.id == bluetooth.savedSensor?.id {
                                Image(systemName: "checkmark").foregroundStyle(DesignTokens.accent)
                            }
                        }
                    }
                }
                if bluetooth.state == .scanning {
                    HStack {
                        ProgressView()
                        Text("Looking for sensors…").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Nearby sensors")
            } footer: {
                Text("Put the sensor on (most only switch on when they touch skin) and keep it close to your iPhone.")
            }
        }
        .navigationTitle("Heart-rate sensor")
        .onAppear { bluetooth.startScan() }
        .onDisappear {
            bluetooth.stopScan()
            bluetooth.disconnect()
        }
    }
}
