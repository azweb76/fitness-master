import Combine
import CoreBluetooth
import Foundation
import UIKit

/// What the trainer measured last.
struct TrainerReading: Equatable {
    /// A number older than this no longer counts, so a dropped connection can't keep you riding.
    static let staleAfter: TimeInterval = 3.5

    private(set) var watts: Double?
    private(set) var cadence: Double?
    /// Metres a second at the trainer's own wheel, which isn't the speed of the bike in a ride.
    private(set) var speed: Double?
    /// When the watts came in.
    private(set) var date: Date?
    private var speedDate: Date?

    mutating func take(watts: Double?, cadence: Double?, at date: Date) {
        if let watts {
            self.watts = max(watts, 0)
            self.date = date
        }
        self.cadence = cadence
    }

    mutating func take(speed: Double?, at date: Date) {
        self.speed = speed
        speedDate = date
    }

    func isFresh(at now: Date) -> Bool { date.map { now.timeIntervalSince($0) <= Self.staleAfter } ?? false }

    /// This reading with anything too old set to nothing.
    func current(at now: Date) -> (watts: Double, cadence: Double, speed: Double) {
        let isMoving = speedDate.map { now.timeIntervalSince($0) <= Self.staleAfter } ?? false
        return isFresh(at: now) ? (watts ?? 0, cadence ?? 0, isMoving ? speed ?? 0 : 0) : (0, 0, 0)
    }
}

/// Connects to a smart trainer, reads its watts, cadence and speed, and sets the slope it acts out.
/// The trainer always goes back to the flat before the connection ends.
@MainActor
final class SmartTrainer: NSObject, ObservableObject {
    typealias Device = BluetoothFitnessMachine.Device

    enum State: Equatable {
        case idle, scanning, connecting, connected, failed(String)
    }

    /// The Bluetooth services worth naming.
    enum Service: String, CaseIterable {
        case tacx, fitnessMachine, power, speedAndCadence, tacxPrivate

        var uuid: CBUUID {
            switch self {
            case .tacx: CBUUID(string: FitnessEquipment.serviceUUID)
            case .fitnessMachine: CBUUID(string: FitnessMachineControl.serviceUUID)
            case .power: CBUUID(string: CyclingPower.serviceUUID)
            case .speedAndCadence: CBUUID(string: "1816")
            case .tacxPrivate: CBUUID(string: "669AA305-0C08-969E-E211-86AD5062675F")
            }
        }
    }

    @Published private(set) var state = State.idle
    /// Fitness machines nearby that don't say they're a Tacx, to pick from by hand.
    @Published private(set) var devices: [Device] = []
    /// How many Bluetooth devices of any kind the search has seen, so an empty result can be told from a radio that hears nothing.
    @Published private(set) var seenCount = 0
    @Published private(set) var name: String?
    /// Every service the trainer offers, known here or not.
    @Published private(set) var services: [CBUUID] = []
    @Published private(set) var model: String?
    @Published private(set) var firmware: String?
    @Published private(set) var reading = TrainerReading()
    /// The signal in use. Nil when the trainer only reports numbers.
    @Published private(set) var signal: TrainerSignal?
    /// The signals this trainer has.
    @Published private(set) var signals: [TrainerSignal] = []
    @Published private(set) var reply = TrainerSteering.Reply.none

    /// The slope it's asked to act out right now.
    var grade: Double { steering?.grade ?? 0 }

    private let modelUUID = CBUUID(string: "2A24")
    private let firmwareUUID = CBUUID(string: "2A26")
    private let informationUUID = CBUUID(string: "180A")
    private let tacxReports = CBUUID(string: FitnessEquipment.reportUUID)
    private let tacxCommands = CBUUID(string: FitnessEquipment.commandUUID)
    private let bikeData = CBUUID(string: FitnessMachineControl.bikeDataUUID)
    private let control = CBUUID(string: FitnessMachineControl.controlUUID)
    private let powerData = CBUUID(string: CyclingPower.measurementUUID)

    private var central: CBCentralManager?
    private var discovered: [UUID: CBPeripheral] = [:]
    private var seen: Set<UUID> = []
    private var peripheral: CBPeripheral?
    private var characteristics: [CBUUID: CBCharacteristic] = [:]
    private var servicesLeft = 0
    private var target: Device?
    private var pairing: BikePairing?
    /// Reconnects on its own while this is set.
    private var keepsConnection = false
    private var riderKilograms = TrainerRoad.defaultRiderKilograms
    private var steering: TrainerSteering?
    private var pump: Task<Void, Never>?
    private var scanTimeout: Task<Void, Never>?
    private var quitting: AnyCancellable?

    // MARK: Connecting

    /// Connects to the trainer used last, or to the first Tacx found. Keeps trying until `disconnect()`.
    func connect(_ pairing: BikePairing, riderKilograms: Double) {
        if state == .connected || state == .connecting || state == .scanning { return }
        self.pairing = pairing
        self.riderKilograms = riderKilograms
        target = pairing.device()
        name = target?.name
        keepsConnection = target != nil
        state = target == nil ? .scanning : .connecting
        if let central { radioChanged(central) } else { central = CBCentralManager(delegate: self, queue: .main) }
    }

    /// Looks for a trainer as if none had been used before.
    func searchAgain(_ pairing: BikePairing, riderKilograms: Double) {
        disconnect()
        pairing.forget()
        connect(pairing, riderKilograms: riderKilograms)
    }

    /// Connects to one picked from `devices`.
    func pick(_ device: Device) {
        guard let central, central.state == .poweredOn, let peripheral = discovered[device.id] else { return }
        stopScan()
        target = device
        name = device.name
        keepsConnection = true
        state = .connecting
        open(peripheral, central)
    }

    private func stopScan() {
        scanTimeout?.cancel()
        scanTimeout = nil
        if central?.isScanning == true { central?.stopScan() }
    }

    /// Lets the trainer go: back to the flat first, then the connection ends.
    func disconnect() {
        keepsConnection = false
        stopScan()
        let peripheral = peripheral, central = central, isSteering = steering != nil && state == .connected
        rest()
        clear()
        target = nil
        name = nil
        state = .idle
        guard let peripheral, let central else { return }
        guard isSteering else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        // Ending the connection right away can drop the last message.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            // It may have been picked again in the meantime.
            guard self?.peripheral?.identifier != peripheral.identifier else { return }
            central.cancelPeripheralConnection(peripheral)
        }
    }

    private func open(_ peripheral: CBPeripheral, _ central: CBCentralManager) {
        self.peripheral = peripheral
        peripheral.delegate = self
        // Has no time limit, so a trainer that's asleep connects as soon as it wakes.
        central.connect(peripheral)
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
        case .poweredOff: fail(String(localized: "Turn on Bluetooth to connect to the trainer."))
        case .unsupported: fail(String(localized: "This device doesn’t support Bluetooth trainers."))
        case .unknown, .resetting: break
        @unknown default: break
        }
    }

    private func scan(_ central: CBCentralManager) {
        state = .scanning
        devices = []
        discovered = [:]
        seen = []
        seenCount = 0
        // A Tacx doesn't always list its services while it's waiting, so everything nearby is looked at,
        // and looked at again: a name can come later than the first signal.
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        scanTimeout?.cancel()
        scanTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, let self, self.state == .scanning else { return }
            self.fail(self.seenCount == 0
                ? String(localized: "No Bluetooth devices heard at all. Turn Bluetooth off and on, then try again.")
                : String(localized: "No Tacx found among \(self.seenCount) Bluetooth devices nearby. Pedal to wake it, and close Zwift and the Tacx app on every device."))
        }
    }

    private func fail(_ message: String) {
        guard state != .idle else { return }
        keepsConnection = false
        stopScan()
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        clear()
        state = .failed(message)
    }

    private func clear() {
        pump?.cancel()
        pump = nil
        quitting = nil
        peripheral?.delegate = nil
        peripheral = nil
        characteristics = [:]
        servicesLeft = 0
        steering = nil
        services = []
        model = nil
        firmware = nil
        reading = TrainerReading()
        signal = nil
        signals = []
        reply = .none
    }

    // MARK: Steering

    /// The slope to act out, as rise over run.
    /// - Parameter isUrgent: Sends it right away, for a shift.
    func set(grade: Double, isUrgent: Bool = false) {
        steering?.set(grade: grade, isUrgent: isUrgent)
        if isUrgent { sendNext() }
    }

    private func sendNext() {
        if let message = steering?.next(at: ProcessInfo.processInfo.systemUptime) { write(message) }
    }

    /// Back to the flat, now. Called whenever nobody is riding.
    func rest() {
        guard state == .connected, steering != nil else { return }
        steering?.set(grade: 0)
        if let flat = steering?.flat { write(flat) }
    }

    /// Uses the other signal, for a trainer that has both.
    func use(_ signal: TrainerSignal) {
        guard signals.contains(signal), signal != self.signal, state == .connected else { return }
        rest()
        listen(to: self.signal, false)
        begin(signal)
    }

    private func begin(_ signal: TrainerSignal?) {
        self.signal = signal
        reply = .none
        reading = TrainerReading()
        steering = signal.map { TrainerSteering(signal: $0, riderKilograms: riderKilograms) }
        listen(to: signal, true)
        pump?.cancel()
        pump = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.sendNext()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func listen(to signal: TrainerSignal?, _ isOn: Bool) {
        let wanted: [CBUUID] = switch signal {
        case .tacx: [tacxReports]
        case .fitnessMachine: [bikeData, control]
        case nil: characteristics[bikeData] == nil ? [powerData] : [bikeData]
        }
        for uuid in wanted { if let found = characteristics[uuid] { peripheral?.setNotifyValue(isOn, for: found) } }
    }

    private func write(_ message: [UInt8]) {
        guard let peripheral, let signal, let commands = characteristics[signal == .tacx ? tacxCommands : control] else { return }
        peripheral.writeValue(Data(message), for: commands, type: commands.properties.contains(.write) ? .withResponse : .withoutResponse)
    }

    /// Every service has listed what it has.
    private func ready() {
        guard state == .connecting else { return }
        signals = []
        if characteristics[tacxReports] != nil, characteristics[tacxCommands] != nil { signals.append(.tacx) }
        if characteristics[bikeData] != nil, characteristics[control] != nil { signals.append(.fitnessMachine) }
        guard !signals.isEmpty || characteristics[bikeData] != nil || characteristics[powerData] != nil else {
            let offered = services.map(\.uuidString).joined(separator: ", ")
            fail(String(localized: "The trainer connected, but Arizona Fit can’t read it. It offered: \(offered)."))
            return
        }
        state = .connected
        if let target { pairing?.save(target) }
        // Tacx's own signal first: it takes your weight too, and it's the one the NEO is known to follow.
        begin(signals.first)
        quitting = NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.rest() } }
    }

    private func take(_ value: [UInt8], from uuid: CBUUID) {
        let now = Date()
        switch uuid {
        case tacxReports:
            for report in FitnessEquipment.reports(in: value) {
                switch report {
                case .speed(let speed): reading.take(speed: speed, at: now)
                case .effort(let watts, let cadence): reading.take(watts: watts.map(Double.init), cadence: cadence.map(Double.init), at: now)
                case .answer(let page, let status):
                    steering?.receive(page: page, status: status)
                    reply = steering?.reply ?? .none
                }
            }
        case bikeData:
            guard let metrics = FitnessMachineData.Packet(Data(value), machine: .bike)?.metrics else { return }
            if let speed = metrics.speedKilometersPerHour { reading.take(speed: speed / 3.6, at: now) }
            if let watts = metrics.powerWatts { reading.take(watts: Double(watts), cadence: metrics.cadenceRPM, at: now) }
        case control:
            guard let answer = FitnessMachineControl.Answer(value) else { return }
            steering?.receive(answer)
            reply = steering?.reply ?? .none
            // A shift may have been waiting for this answer.
            sendNext()
        case powerData:
            reading.take(watts: CyclingPower.watts(value).map(Double.init), cadence: nil, at: now)
        case modelUUID: model = String(decoding: value, as: UTF8.self).trimmingCharacters(in: .controlCharacters)
        case firmwareUUID: firmware = String(decoding: value, as: UTF8.self).trimmingCharacters(in: .controlCharacters)
        default: break
        }
    }
}

// The manager uses the main queue for both central and peripheral callbacks.
extension SmartTrainer: @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) { radioChanged(central) }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard state == .scanning else { return }
        if seen.insert(peripheral.identifier).inserted { seenCount = seen.count }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        let offered = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let isTacx = offered.contains(Service.tacx.uuid) || offered.contains(Service.tacxPrivate.uuid)
            || name?.localizedCaseInsensitiveContains("tacx") == true
        guard isTacx || (offered.contains(Service.fitnessMachine.uuid) && discovered[peripheral.identifier] == nil) else { return }
        discovered[peripheral.identifier] = peripheral
        let device = Device(id: peripheral.identifier, name: name ?? String(localized: "Fitness machine"))
        // An Echo Bike is a fitness machine too, so only a Tacx is picked without asking.
        if isTacx { pick(device) } else { devices.append(device) }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral == self.peripheral, state == .connecting else { return }
        characteristics = [:]
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        connectionEnded(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        connectionEnded(peripheral)
    }

    private func connectionEnded(_ peripheral: CBPeripheral) {
        guard peripheral == self.peripheral else { return }
        clear()
        guard keepsConnection, let central, central.state == .poweredOn else {
            state = .failed(String(localized: "The trainer’s connection was lost."))
            return
        }
        state = .connecting
        open(peripheral, central)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral == self.peripheral, state == .connecting else { return }
        let found = peripheral.services ?? []
        services = found.map(\.uuid)
        let useful = found.filter { service in service.uuid == informationUUID || Service.allCases.contains { $0.uuid == service.uuid } }
        servicesLeft = useful.count
        for service in useful { peripheral.discoverCharacteristics(nil, for: service) }
        if useful.isEmpty { ready() }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral == self.peripheral, state == .connecting else { return }
        for characteristic in service.characteristics ?? [] {
            characteristics[characteristic.uuid] = characteristic
            if [modelUUID, firmwareUUID].contains(characteristic.uuid) { peripheral.readValue(for: characteristic) }
        }
        servicesLeft -= 1
        if servicesLeft == 0 { ready() }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == self.peripheral, error == nil, let value = characteristic.value else { return }
        take(Array(value), from: characteristic.uuid)
    }
}
