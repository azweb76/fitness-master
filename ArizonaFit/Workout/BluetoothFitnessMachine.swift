import Combine
import CoreBluetooth
import Foundation

/// Core Bluetooth identifiers are local to the phone and are never synced with training data.
/// A monitor is saved for the person, the equipment location and the machine, and the last monitor each person
/// connected for each machine is remembered too, so it's found at any location without being picked again.
struct RogueEchoPairing: Equatable {
    let profileID: UUID
    let locationID: String
    let machine: RogueEchoMachine

    private var key: String { "rogueEcho.\(profileID).\(locationID).\(machine.rawValue)" }
    /// The last monitor this person connected for this machine, wherever it was.
    private var lastKey: String { "rogueEchoLast.\(profileID).\(machine.rawValue)" }

    /// The monitor saved for this location, else the last one this person connected for this machine, else the one
    /// monitor saved for this machine at their other locations. Never a guess between two different monitors.
    func device(in defaults: UserDefaults = .standard) -> BluetoothFitnessMachine.Device? {
        if let here = Self.device(at: key, in: defaults) { return here }
        if let last = Self.device(at: lastKey, in: defaults) { return last }
        let prefix = "rogueEcho.\(profileID).", suffix = ".\(machine.rawValue)"
        let saved = defaults.dictionaryRepresentation().keys
            .filter { $0.hasPrefix(prefix) && $0.hasSuffix(suffix) }
            .sorted()
            .compactMap { Self.device(at: $0, in: defaults) }
        guard let first = saved.first, saved.allSatisfy({ $0.id == first.id }) else { return nil }
        return first
    }

    func save(_ device: BluetoothFitnessMachine.Device, in defaults: UserDefaults = .standard) {
        defaults.set([device.id.uuidString, device.name], forKey: key)
        defaults.set([device.id.uuidString, device.name], forKey: lastKey)
    }

    /// Forgets the monitor shown for this pairing, here and as the last one used, so it isn't found again.
    func forget(in defaults: UserDefaults = .standard) {
        let shown = device(in: defaults)
        defaults.removeObject(forKey: key)
        if let shown, Self.device(at: lastKey, in: defaults)?.id == shown.id { defaults.removeObject(forKey: lastKey) }
        // Copies of the same monitor at other locations would bring it straight back.
        if let shown {
            let prefix = "rogueEcho.\(profileID).", suffix = ".\(machine.rawValue)"
            for other in defaults.dictionaryRepresentation().keys where other.hasPrefix(prefix) && other.hasSuffix(suffix)
                && Self.device(at: other, in: defaults)?.id == shown.id {
                defaults.removeObject(forKey: other)
            }
        }
    }

    /// Earlier versions gave the one person on the device a new ID at every launch, so their monitors are saved
    /// under IDs nobody has any more. Moves them to the ID that person now keeps. Call it only when the household
    /// is first saved, while there's nobody else they could belong to. Where two different monitors were saved for
    /// the same machine and place, neither is moved.
    static func adoptEarlierMonitors(for profileID: UUID, in defaults: UserDefaults = .standard) {
        let prefix = "rogueEcho."
        let earlier = defaults.dictionaryRepresentation().keys.filter { key in
            guard key.hasPrefix(prefix), let id = UUID(uuidString: String(key.dropFirst(prefix.count).prefix(36))) else { return false }
            return id != profileID
        }
        // What follows the ID: ".<location>.<machine>".
        for (place, keys) in Dictionary(grouping: earlier, by: { String($0.dropFirst(prefix.count + 36)) }) {
            let monitors = keys.sorted().compactMap { device(at: $0, in: defaults) }
            guard let monitor = monitors.last, monitors.allSatisfy({ $0.id == monitor.id }) else { continue }
            let key = "\(prefix)\(profileID)\(place)"
            if defaults.object(forKey: key) == nil { defaults.set([monitor.id.uuidString, monitor.name], forKey: key) }
            keys.forEach { defaults.removeObject(forKey: $0) }
        }
    }

    private static func device(at key: String, in defaults: UserDefaults) -> BluetoothFitnessMachine.Device? {
        guard let saved = defaults.stringArray(forKey: key), saved.count == 2,
              let id = UUID(uuidString: saved[0]) else { return nil }
        return .init(id: id, name: saved[1])
    }
}

@MainActor
final class BluetoothFitnessMachine: NSObject, ObservableObject {
    struct Device: Identifiable {
        let id: UUID
        let name: String
    }

    enum State: Equatable {
        case idle, scanning, connecting, connected, failed(String)
    }

    @Published private(set) var state = State.idle
    @Published private(set) var devices: [Device] = []
    @Published private(set) var connectedName: String?
    @Published private(set) var reading: FitnessMachineReading?
    private(set) var machine = RogueEchoMachine.bike
    var connectedDeviceID: UUID? { state == .connected ? selectedDevice?.id : nil }

    private let serviceUUID = CBUUID(string: "1826")
    private var dataUUID: CBUUID { CBUUID(string: machine == .bike ? "2AD2" : "2AD1") }
    private var central: CBCentralManager?
    private var discovered: [UUID: CBPeripheral] = [:]
    private var peripheral: CBPeripheral?
    private var target: Device?
    private var selectedDevice: Device?
    private var pairingToSave: RogueEchoPairing?
    private var timeout: Task<Void, Never>?
    /// The monitor an exercise or game needs: tried again while it's asleep, out of range or drops out,
    /// until it connects or the screen no longer needs it.
    private var keepTrying: RogueEchoPairing?
    /// Set aside while the person scans by hand, and picked up again if they leave without connecting.
    private var setAsideTrying: RogueEchoPairing?
    private var retry: Task<Void, Never>?
    private var attempts = 0
    private var fragments = FitnessMachineData()
    private var fragmentDate: Date?

    /// A scan by hand when `target` is nil: it lists every monitor nearby, and any automatic retry waits.
    func scan(for machine: RogueEchoMachine, matching target: Device? = nil) {
        if target == nil, keepTrying != nil {
            setAsideTrying = keepTrying
            keepTrying = nil
        }
        retry?.cancel()
        startScan(for: machine, matching: target)
    }

    private func startScan(for machine: RogueEchoMachine, matching target: Device?) {
        teardown()
        self.machine = machine
        self.target = target
        devices = []
        discovered = [:]
        state = .scanning
        if let central { updateRadioState(central) }
        else { central = CBCentralManager(delegate: self, queue: .main) }
    }

    /// Connects to the monitor saved for this pairing, with no taps. With `keepTrying` it tries again every few
    /// seconds while the monitor is asleep or out of range, and after the connection drops, until `disconnect()`.
    func reconnect(_ pairing: RogueEchoPairing, keepTrying: Bool = true) {
        guard let saved = pairing.device() else { return }
        if self.keepTrying != pairing { attempts = 0 }
        self.keepTrying = keepTrying ? pairing : nil
        setAsideTrying = nil
        if machine == pairing.machine, selectedDevice?.id == saved.id, state == .connected || state == .connecting { return }
        if machine == pairing.machine, target?.id == saved.id, state == .scanning { return }
        retry?.cancel()
        startScan(for: pairing.machine, matching: saved)
    }

    /// Seconds to wait before the next try: quick at first, while the person wakes the monitor, then every 10 s.
    nonisolated static func retryDelay(afterAttempt attempt: Int) -> Double {
        attempt < 5 ? 3 : 10
    }

    func stopScan() {
        guard state == .scanning else { return }
        timeout?.cancel()
        central?.stopScan()
        state = .idle
    }

    func stopManualScan() {
        if target == nil { stopScan() }
        // Left the connection screen without connecting: go back to trying the saved monitor.
        if let setAside = setAsideTrying, state != .connected, state != .connecting {
            setAsideTrying = nil
            reconnect(setAside)
        }
    }

    func connect(_ device: Device, remembering pairing: RogueEchoPairing?) {
        guard let central, central.state == .poweredOn, let peripheral = discovered[device.id] else { return }
        connect(device, peripheral: peripheral, central: central, remembering: pairing)
    }

    private func connect(_ device: Device, peripheral: CBPeripheral, central: CBCentralManager,
                         remembering pairing: RogueEchoPairing? = nil) {
        teardown()
        self.peripheral = peripheral
        selectedDevice = device
        pairingToSave = pairing
        connectedName = device.name
        peripheral.delegate = self
        state = .connecting
        central.connect(peripheral)
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled else { return }
            self?.fail(String(localized: "Couldn’t connect. Wake the monitor and try again."), canRetry: true)
        }
    }

    /// The exercise that wanted the monitor is over: stops trying to connect. A monitor that's already connected
    /// stays connected, and a scan by hand carries on.
    func stopTrying() {
        let wasTrying = keepTrying != nil
        keepTrying = nil
        setAsideTrying = nil
        retry?.cancel()
        retry = nil
        attempts = 0
        if wasTrying, state != .connected { teardown() }
    }

    /// Ends the connection and stops trying again.
    func disconnect() {
        keepTrying = nil
        setAsideTrying = nil
        retry?.cancel()
        retry = nil
        attempts = 0
        teardown()
    }

    private func teardown() {
        timeout?.cancel()
        timeout = nil
        central?.stopScan()
        if let peripheral {
            peripheral.delegate = nil
            central?.cancelPeripheralConnection(peripheral)
        }
        peripheral = nil
        target = nil
        selectedDevice = nil
        pairingToSave = nil
        connectedName = nil
        reading = nil
        fragments = FitnessMachineData()
        fragmentDate = nil
        state = .idle
    }

    private func fail(_ message: String, canRetry: Bool = false) {
        teardown()
        state = .failed(message)
        guard canRetry, let pairing = keepTrying else { return }
        let delay = Self.retryDelay(afterAttempt: attempts)
        attempts += 1
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, self.keepTrying == pairing, case .failed = self.state,
                  let saved = pairing.device() else { return }
            self.startScan(for: pairing.machine, matching: saved)
        }
    }

    private func updateRadioState(_ central: CBCentralManager) {
        guard state == .scanning || peripheral != nil else { return }
        switch central.state {
        case .poweredOn:
            guard state == .scanning, !central.isScanning else { return }
            if let target, let known = central.retrievePeripherals(withIdentifiers: [target.id]).first {
                connect(target, peripheral: known, central: central)
                return
            }
            central.scanForPeripherals(withServices: [serviceUUID])
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { return }
                guard let self else { return }
                if self.target != nil { self.fail(String(localized: "Monitor not found. Wake it and try again."), canRetry: true) }
                else { self.stopScan() }
            }
        case .unauthorized:
            fail(String(localized: "Allow Bluetooth for Arizona Fit in the Settings app."))
        case .poweredOff:
            fail(String(localized: "Turn on Bluetooth to connect to the monitor."))
        case .unsupported:
            fail(String(localized: "This device doesn’t support Bluetooth fitness machines."))
        case .unknown, .resetting:
            if peripheral != nil { connectionLost() }
        @unknown default:
            connectionLost()
        }
    }

    private func connectionLost() {
        fail(String(localized: "Monitor connection lost. Reconnect to resume recording metrics."), canRetry: true)
    }

    private func incompatibleBike() {
        fail(String(localized: "This monitor doesn’t provide Bluetooth data for the selected machine."))
    }
}

// The manager uses the main queue for both central and peripheral callbacks.
extension BluetoothFitnessMachine: @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) { updateRadioState(central) }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard state == .scanning, discovered[peripheral.identifier] == nil else { return }
        if let target {
            if peripheral.identifier == target.id { connect(target, peripheral: peripheral, central: central) }
            return
        }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        discovered[peripheral.identifier] = peripheral
        devices.append(Device(id: peripheral.identifier, name: name ?? String(localized: "Fitness machine")))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral == self.peripheral, state == .connecting else { return }
        peripheral.discoverServices([serviceUUID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral == self.peripheral, peripheral.state == .disconnected else { return }
        connectionLost()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral == self.peripheral, peripheral.state == .disconnected else { return }
        connectionLost()
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral == self.peripheral, state == .connecting else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
            incompatibleBike()
            return
        }
        peripheral.discoverCharacteristics([dataUUID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral == self.peripheral, state == .connecting else { return }
        guard error == nil, let data = service.characteristics?.first(where: { $0.uuid == dataUUID }),
              data.properties.contains(.notify) else {
            incompatibleBike()
            return
        }
        peripheral.setNotifyValue(true, for: data)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == self.peripheral, characteristic.uuid == dataUUID else { return }
        guard error == nil, characteristic.isNotifying else {
            connectionLost()
            return
        }
        timeout?.cancel()
        if let selectedDevice { pairingToSave?.save(selectedDevice) }
        // A monitor picked by hand for an exercise or game is tried again if it drops out.
        if let picked = pairingToSave ?? setAsideTrying { keepTrying = picked }
        setAsideTrying = nil
        pairingToSave = nil
        attempts = 0
        state = .connected
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == self.peripheral, state == .connected, error == nil, characteristic.uuid == dataUUID,
              let data = characteristic.value, let packet = FitnessMachineData.Packet(data, machine: machine) else { return }
        let now = Date()
        if fragmentDate.map({ now.timeIntervalSince($0) > 0.8 }) ?? true { fragments = FitnessMachineData() }
        fragments.merge(packet.metrics)
        if packet.hasMoreData {
            fragmentDate = now
        } else {
            reading = FitnessMachineReading(metrics: fragments, date: now)
            fragments = FitnessMachineData()
            fragmentDate = nil
        }
    }
}
