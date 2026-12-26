import Combine
import CoreBluetooth
import Foundation

/// Core Bluetooth identifiers are local to the phone and are never synced with training data.
struct RogueEchoPairing: Equatable {
    let profileID: UUID
    let locationID: String
    let machine: RogueEchoMachine

    private var key: String { "rogueEcho.\(profileID).\(locationID).\(machine.rawValue)" }

    func device(in defaults: UserDefaults = .standard) -> BluetoothFitnessMachine.Device? {
        guard let saved = defaults.stringArray(forKey: key), saved.count == 2,
              let id = UUID(uuidString: saved[0]) else { return nil }
        return .init(id: id, name: saved[1])
    }

    func save(_ device: BluetoothFitnessMachine.Device, in defaults: UserDefaults = .standard) {
        defaults.set([device.id.uuidString, device.name], forKey: key)
    }

    func forget(in defaults: UserDefaults = .standard) { defaults.removeObject(forKey: key) }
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
    private var fragments = FitnessMachineData()
    private var fragmentDate: Date?

    func scan(for machine: RogueEchoMachine, matching target: Device? = nil) {
        disconnect()
        self.machine = machine
        self.target = target
        devices = []
        discovered = [:]
        state = .scanning
        if let central { updateRadioState(central) }
        else { central = CBCentralManager(delegate: self, queue: .main) }
    }

    func reconnect(_ pairing: RogueEchoPairing) {
        guard let saved = pairing.device() else { return }
        if machine == pairing.machine, selectedDevice?.id == saved.id, state == .connected || state == .connecting { return }
        scan(for: pairing.machine, matching: saved)
    }

    func stopScan() {
        guard state == .scanning else { return }
        timeout?.cancel()
        central?.stopScan()
        state = .idle
    }

    func stopManualScan() {
        if target == nil { stopScan() }
    }

    func connect(_ device: Device, remembering pairing: RogueEchoPairing?) {
        guard let central, central.state == .poweredOn, let peripheral = discovered[device.id] else { return }
        connect(device, peripheral: peripheral, central: central, remembering: pairing)
    }

    private func connect(_ device: Device, peripheral: CBPeripheral, central: CBCentralManager,
                         remembering pairing: RogueEchoPairing? = nil) {
        disconnect()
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
            self?.fail(String(localized: "Couldn’t connect. Wake the monitor and try again."))
        }
    }

    func disconnect() {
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

    private func fail(_ message: String) {
        disconnect()
        state = .failed(message)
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
                if self.target != nil { self.fail(String(localized: "Monitor not found. Wake it and try again.")) }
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
        fail(String(localized: "Monitor connection lost. Reconnect to resume recording metrics."))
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
        pairingToSave = nil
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
