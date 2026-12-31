import Combine
import CoreBluetooth
import Foundation

/// Listens to the shift buttons on the Zwift Ride's handlebar.
@MainActor
final class RideShifters: NSObject, ObservableObject {
    typealias Device = BluetoothFitnessMachine.Device

    enum State: Equatable {
        case idle, scanning, connecting, connected, failed(String)
    }

    @Published private(set) var state = State.idle
    @Published private(set) var name: String?
    /// The side that's connected. The left one passes on both sides' buttons.
    @Published private(set) var side: RideShifterReader.Side?
    /// The buttons down now, one bit each, and the last ones pressed. Shown when a press doesn't shift.
    @Published private(set) var lastButtons: UInt32?

    var onShift: ((Shift) -> Void)?
    /// One of the other buttons went down.
    var onPress: ((RideButton) -> Void)?
    /// Where the d-pad points now: -1 is left and 1 is right. Read every frame, so it isn't published.
    var steer: Double { state == .connected ? reader.steer : 0 }

    private let buttons = CBUUID(string: RideShifterReader.buttonsUUID)
    private let command = CBUUID(string: RideShifterReader.commandUUID)
    private let answer = CBUUID(string: RideShifterReader.answerUUID)

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var characteristics: [CBUUID: CBCharacteristic] = [:]
    private var servicesLeft = 0
    private var target: Device?
    private var pairing: BikePairing?
    private var keepsConnection = false
    private var reader = RideShifterReader()
    private var rightSide: CBPeripheral?
    private var wait: Task<Void, Never>?

    /// Connects to the handlebar used last, or to the first one found. Keeps trying until `disconnect()`.
    func connect(_ pairing: BikePairing) {
        if state == .connected || state == .connecting || state == .scanning { return }
        self.pairing = pairing
        target = pairing.device()
        name = target?.name
        keepsConnection = true
        state = target == nil ? .scanning : .connecting
        if let central { radioChanged(central) } else { central = CBCentralManager(delegate: self, queue: .main) }
    }

    /// Looks for a handlebar as if none had been used before.
    func searchAgain(_ pairing: BikePairing) {
        disconnect()
        pairing.forget()
        connect(pairing)
    }

    func disconnect() {
        keepsConnection = false
        let peripheral = peripheral
        clear()
        target = nil
        name = nil
        state = .idle
        if central?.isScanning == true { central?.stopScan() }
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
    }

    /// A short vibration in the handlebar, on the side that's connected.
    func buzz() {
        guard state == .connected, let peripheral, let command = characteristics[command] else { return }
        peripheral.writeValue(Data(RideShifterReader.buzz), for: command, type: Self.writeType(command))
    }

    private static func writeType(_ command: CBCharacteristic) -> CBCharacteristicWriteType {
        command.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
    }

    private func clear() {
        wait?.cancel()
        wait = nil
        peripheral?.delegate = nil
        peripheral = nil
        rightSide = nil
        characteristics = [:]
        servicesLeft = 0
        reader = RideShifterReader()
        side = nil
        lastButtons = nil
    }

    private func fail(_ message: String) {
        keepsConnection = false
        let peripheral = peripheral
        if central?.isScanning == true { central?.stopScan() }
        clear()
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        state = .failed(message)
    }

    private func radioChanged(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if state == .connecting, let target {
                if let known = central.retrievePeripherals(withIdentifiers: [target.id]).first { open(known, central) } else { scan(central) }
            } else if state == .scanning {
                scan(central)
            }
        case .unauthorized: fail(String(localized: "Allow Bluetooth for Arizona Fit in the Settings app."))
        case .poweredOff: fail(String(localized: "Turn on Bluetooth to connect to the handlebar."))
        case .unsupported: fail(String(localized: "This device doesn’t support Bluetooth controllers."))
        case .unknown, .resetting: break
        @unknown default: break
        }
    }

    private func scan(_ central: CBCentralManager) {
        state = .scanning
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        wait?.cancel()
        wait = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self, self.state == .scanning else { return }
            // The left side alone passes on every button, so it's worth a few seconds' wait. Then half is better than nothing.
            if let right = self.rightSide { return self.found(right, .right) }
            try? await Task.sleep(for: .seconds(14))
            guard !Task.isCancelled, self.state == .scanning else { return }
            if let right = self.rightSide { return self.found(right, .right) }
            self.fail(String(localized: "No Zwift handlebar found. Press a button on it to wake it, and close Zwift on every device."))
        }
    }

    private func found(_ peripheral: CBPeripheral, _ side: RideShifterReader.Side) {
        guard let central else { return }
        wait?.cancel()
        central.stopScan()
        target = Device(id: peripheral.identifier, name: peripheral.name ?? "Zwift Ride")
        name = target?.name
        state = .connecting
        open(peripheral, central)
        self.side = side
    }

    private func open(_ peripheral: CBPeripheral, _ central: CBCentralManager) {
        self.peripheral = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
    }

    /// Says hello until the handlebar answers.
    private func greet() {
        guard let peripheral, let command = characteristics[command], characteristics[buttons] != nil else {
            fail(String(localized: "The handlebar connected, but its buttons can’t be read."))
            return
        }
        for uuid in [buttons, answer] { if let found = characteristics[uuid] { peripheral.setNotifyValue(true, for: found) } }
        let kind = Self.writeType(command)
        wait?.cancel()
        wait = Task { [weak self] in
            for hello in RideShifterReader.hellos + RideShifterReader.hellos {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self, self.state == .connecting, self.peripheral == peripheral else { return }
                peripheral.writeValue(Data(hello), for: command, type: kind)
                try? await Task.sleep(for: .seconds(2))
            }
            guard !Task.isCancelled, let self, self.state == .connecting else { return }
            self.fail(String(localized: "The handlebar connected but didn’t answer. If it was updated to 1.3 or later, open it in Zwift first, then close Zwift."))
        }
    }

    private func take(_ value: [UInt8], from uuid: CBUUID) {
        // Any message at all means it's talking to this phone.
        if state == .connecting, uuid == buttons || RideShifterReader.isHello(value) {
            wait?.cancel()
            state = .connected
            // Only the left side passes on every button, so the right one isn't what to look for next time.
            if let target, side != .right { pairing?.save(target) }
        }
        guard uuid == buttons else { return }
        let shifts = reader.take(value)
        if reader.held != 0, reader.held != lastButtons { lastButtons = reader.held }
        for shift in shifts { onShift?(shift) }
        for button in reader.pressed { onPress?(button) }
    }
}

// The manager uses the main queue for both central and peripheral callbacks.
extension RideShifters: @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) { radioChanged(central) }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard state == .scanning, let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
              let side = RideShifterReader.side(manufacturerData: Array(data)) else { return }
        if side == .left { found(peripheral, side) } else { rightSide = peripheral }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral == self.peripheral, state == .connecting else { return }
        characteristics = [:]
        peripheral.discoverServices(RideShifterReader.services.map { CBUUID(string: $0) })
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        connectionEnded(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        connectionEnded(peripheral)
    }

    private func connectionEnded(_ peripheral: CBPeripheral) {
        guard peripheral == self.peripheral else { return }
        let side = side
        clear()
        self.side = side
        guard keepsConnection, let central, central.state == .poweredOn else {
            state = .failed(String(localized: "The handlebar’s connection was lost."))
            return
        }
        state = .connecting
        open(peripheral, central)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral == self.peripheral, state == .connecting else { return }
        let found = peripheral.services ?? []
        servicesLeft = found.count
        for service in found { peripheral.discoverCharacteristics(nil, for: service) }
        if found.isEmpty { greet() }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral == self.peripheral, state == .connecting else { return }
        for characteristic in service.characteristics ?? [] { characteristics[characteristic.uuid] = characteristic }
        servicesLeft -= 1
        if servicesLeft == 0 { greet() }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == self.peripheral, error == nil, let value = characteristic.value else { return }
        take(Array(value), from: characteristic.uuid)
    }
}
