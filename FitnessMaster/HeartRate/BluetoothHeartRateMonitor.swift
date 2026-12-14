import Foundation
import Combine
import CoreBluetooth

/// Connects to a Bluetooth LE heart-rate strap (standard Heart Rate Service 0x180D) and reports beats per minute.
/// The chosen sensor is remembered; scanning only happens from Settings.
@MainActor
final class BluetoothHeartRateMonitor: NSObject, ObservableObject {
    struct Sensor: Identifiable, Hashable {
        let id: UUID
        let name: String
    }

    enum State: Equatable {
        case idle, unavailable(String), scanning, connecting, connected
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var found: [Sensor] = []
    @Published private(set) var bpm: Int?
    @Published private(set) var savedSensor: Sensor?

    /// Called with each new reading.
    var onReading: ((Double) -> Void)?

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var wantsConnection = false
    private var wantsScan = false
    private let defaults: UserDefaults
    private static let idKey = "heartRateSensorID"
    private static let nameKey = "heartRateSensorName"
    private let service = CBUUID(string: HeartRateMeasurement.serviceUUID)
    private let measurement = CBUUID(string: HeartRateMeasurement.measurementUUID)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
        if let id = defaults.string(forKey: Self.idKey).flatMap(UUID.init(uuidString:)) {
            savedSensor = Sensor(id: id, name: defaults.string(forKey: Self.nameKey) ?? "Heart rate sensor")
        }
    }

    /// Creating the manager shows the Bluetooth permission prompt, so it waits until it's needed.
    private func ensureCentral() {
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
    }

    func startScan() {
        found = []
        wantsScan = true
        ensureCentral()
        if central?.state == .poweredOn { beginScan() }
    }

    func stopScan() {
        wantsScan = false
        central?.stopScan()
        if state == .scanning { state = .idle }
    }

    func choose(_ sensor: Sensor) {
        stopScan()
        savedSensor = sensor
        defaults.set(sensor.id.uuidString, forKey: Self.idKey)
        defaults.set(sensor.name, forKey: Self.nameKey)
    }

    func forget() {
        disconnect()
        savedSensor = nil
        defaults.removeObject(forKey: Self.idKey)
        defaults.removeObject(forKey: Self.nameKey)
    }

    /// Connects to the saved sensor (at the start of a workout).
    func connect() {
        guard savedSensor != nil else { return }
        wantsConnection = true
        ensureCentral()
        if central?.state == .poweredOn { connectSaved() }
    }

    func disconnect() {
        wantsConnection = false
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        bpm = nil
        if state == .connected || state == .connecting { state = .idle }
    }

    private func beginScan() {
        state = .scanning
        central?.scanForPeripherals(withServices: [service])
    }

    private func connectSaved() {
        guard let central, let id = savedSensor?.id,
              let target = central.retrievePeripherals(withIdentifiers: [id]).first else { return }
        peripheral = target
        target.delegate = self
        state = .connecting
        central.connect(target)
    }

    fileprivate func handle(bytes: [UInt8]) {
        guard let value = HeartRateMeasurement.bpm(from: bytes), value > 0 else { return }
        bpm = value
        onReading?(Double(value))
    }
}

extension BluetoothHeartRateMonitor: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor in
            switch state {
            case .poweredOn:
                if self.wantsScan { self.beginScan() }
                if self.wantsConnection { self.connectSaved() }
            case .unauthorized:
                self.state = .unavailable("Allow Bluetooth for Fitness Master in the Settings app.")
            case .poweredOff:
                self.state = .unavailable("Turn on Bluetooth to use a heart-rate sensor.")
            case .unsupported:
                self.state = .unavailable("This device doesn't support Bluetooth sensors.")
            default:
                break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let sensor = Sensor(id: peripheral.identifier,
                            name: peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Heart rate sensor")
        Task { @MainActor in
            if !self.found.contains(where: { $0.id == sensor.id }) { self.found.append(sensor) }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let service = CBUUID(string: HeartRateMeasurement.serviceUUID)
        peripheral.discoverServices([service])
        Task { @MainActor in self.state = .connected }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            self.bpm = nil
            // Dropped mid-workout (out of range, battery): try again.
            if self.wantsConnection { self.connectSaved() } else { self.state = .idle }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in self.state = .idle }
    }
}

extension BluetoothHeartRateMonitor: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let measurement = CBUUID(string: HeartRateMeasurement.measurementUUID)
        for service in peripheral.services ?? [] where service.uuid == CBUUID(string: HeartRateMeasurement.serviceUUID) {
            peripheral.discoverCharacteristics([measurement], for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for characteristic in service.characteristics ?? []
        where characteristic.uuid == CBUUID(string: HeartRateMeasurement.measurementUUID) {
            peripheral.setNotifyValue(true, for: characteristic)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        let bytes = [UInt8](data)
        Task { @MainActor in self.handle(bytes: bytes) }
    }
}
