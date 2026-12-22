import Foundation
import CoreBluetooth
import Combine

public struct DiscoveredCube: Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let rssi: Int
    public let macAddress: String?

    public init(id: UUID, name: String, rssi: Int, macAddress: String?) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.macAddress = macAddress
    }
}

public enum CubeConnectionState: Equatable {
    case bluetoothUnavailable(String)
    case disconnected
    case scanning
    case connecting(String)
    case needsMACAddress(String)
    case connected(name: String, generation: GanCubeGeneration)

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    public var statusText: String {
        switch self {
        case .bluetoothUnavailable(let reason): return reason
        case .disconnected: return "Disconnected"
        case .scanning: return "Scanning for Smartcube…"
        case .connecting(let name): return "Connecting to \(name)…"
        case .needsMACAddress(let name): return "MAC Address Needed for \(name)"
        case .connected(let name, let gen): return "Connected: \(name) (\(gen.rawValue))"
        }
    }
}

public enum CalibrationStep: Equatable {
    case waitingForRightTurn
    case waitingForTopTurn
    case calibrated
}

/// Manages CoreBluetooth discovery, connection, MAC-salted encryption, reconnection, and move streaming.
@MainActor
public final class GanCubeBluetoothManager: NSObject, ObservableObject {
    @Published public private(set) var connectionState: CubeConnectionState = .disconnected
    @Published public private(set) var discoveredCubes: [DiscoveredCube] = []
    @Published public private(set) var calibrationStep: CalibrationStep = .waitingForRightTurn
    @Published public private(set) var isCalibrated: Bool = false
    @Published public private(set) var calibrationDescription: String = "Default orientation"
    @Published public private(set) var batteryLevel: Int?
    @Published public private(set) var hardwareName: String?
    @Published public private(set) var lastMoveText: String?
    @Published public private(set) var lastError: String?
    @Published public private(set) var connectionLog: [String] = []
    @Published public var showAllBLEDevices: Bool = false {
        didSet {
            rebuildDiscoveredCubes()
        }
    }
    @Published public var autoReconnect: Bool {
        didSet { UserDefaults.standard.set(autoReconnect, forKey: Keys.autoReconnect) }
    }

    public let movePublisher = PassthroughSubject<GanCubeMove, Never>()

    private enum Keys {
        static let lastPeripheralID = "ganmacro.lastPeripheralUUID"
        static let macByPeripheralID = "ganmacro.macByPeripheralUUID"
        static let autoReconnect = "ganmacro.autoReconnect"
    }

    private var centralManager: CBCentralManager!
    private var peripheralsByID: [UUID: CBPeripheral] = [:]
    private var allDiscoveredByID: [UUID: DiscoveredCube] = [:]
    private var isGanLikelyByID: [UUID: Bool] = [:]
    private var macByID: [UUID: String] = [:]
    private var activePeripheral: CBPeripheral?
    private var commandCharacteristic: CBCharacteristic?
    private var stateCharacteristic: CBCharacteristic?
    private var encrypter: GanCubeEncrypter?
    private var protocolDriver: GanProtocolDriver?
    private var activeGeneration: GanCubeGeneration?
    private var calibrationRawRightFace: Int?
    private var orientationMapper: CubeOrientationMapper = .identity

    private var userInitiatedDisconnect = false
    private var pendingReconnectWorkItem: DispatchWorkItem?
    private var shouldScanWhenPoweredOn = false

    public override init() {
        self.autoReconnect = UserDefaults.standard.object(forKey: Keys.autoReconnect) as? Bool ?? true
        super.init()
        loadSavedMACs()
        self.centralManager = CBCentralManager(delegate: self, queue: nil)
    }

    public func confirmCalibration() {
        orientationMapper = .identity
        calibrationRawRightFace = nil
        calibrationDescription = "Default orientation"
        calibrationStep = .calibrated
        isCalibrated = true
    }

    public func resetCalibration() {
        orientationMapper = .identity
        calibrationRawRightFace = nil
        calibrationDescription = "Not calibrated"
        calibrationStep = .waitingForRightTurn
        isCalibrated = false
    }

    private func handleCalibrationMove(_ move: GanCubeMove) {
        switch calibrationStep {
        case .waitingForRightTurn:
            // Any face turned first becomes the user's Right face
            calibrationRawRightFace = move.face
            calibrationStep = .waitingForTopTurn
        case .waitingForTopTurn:
            // Any orthogonal face turned second becomes the user's Up (Top) face
            if let rawRight = calibrationRawRightFace,
               let mapper = CubeOrientationMapper(rawRight: rawRight, rawUp: move.face) {
                orientationMapper = mapper
                calibrationDescription = mapper.orientationLabel
                calibrationStep = .calibrated
                isCalibrated = true
            }
        case .calibrated:
            break
        }
    }

    private func appendLog(_ message: String) {
        connectionLog.append(message)
        if connectionLog.count > 12 {
            connectionLog.removeFirst(connectionLog.count - 12)
        }
    }

    public func startScanning() {
        userInitiatedDisconnect = false
        lastError = nil
        connectionLog.removeAll()
        allDiscoveredByID.removeAll()
        isGanLikelyByID.removeAll()
        discoveredCubes.removeAll()
        if centralManager.state != .poweredOn {
            shouldScanWhenPoweredOn = true
            updateBluetoothState(centralManager.state)
            return
        }
        shouldScanWhenPoweredOn = false
        if centralManager.isScanning {
            centralManager.stopScan()
        }
        connectionState = .scanning
        appendLog("Scanning for BLE peripherals…")

        // Include any already-connected peripherals for known GAN services
        let serviceUUIDs = GanCubeDefinitions.allServiceUUIDStrings.map { CBUUID(string: $0) }
        for peripheral in centralManager.retrieveConnectedPeripherals(withServices: serviceUUIDs) {
            let id = peripheral.identifier
            peripheralsByID[id] = peripheral
            isGanLikelyByID[id] = true
            allDiscoveredByID[id] = DiscoveredCube(
                id: id,
                name: peripheral.name ?? "GAN Cube (\(id.uuidString.prefix(4)))",
                rssi: 0,
                macAddress: macByID[id]
            )
        }
        rebuildDiscoveredCubes()

        // AllowDuplicatesKey: true ensures we also receive scan-response packets containing Manufacturer Data (MAC)
        centralManager.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    private func rebuildDiscoveredCubes() {
        let filtered = allDiscoveredByID.values.filter { cube in
            showAllBLEDevices || (isGanLikelyByID[cube.id] == true)
        }
        discoveredCubes = filtered.sorted { lhs, rhs in
            let lhsGan = isGanLikelyByID[lhs.id] == true
            let rhsGan = isGanLikelyByID[rhs.id] == true
            if lhsGan != rhsGan { return lhsGan }
            return lhs.rssi > rhs.rssi
        }
    }

    public func stopScanning() {
        shouldScanWhenPoweredOn = false
        if centralManager.isScanning {
            centralManager.stopScan()
        }
        if case .scanning = connectionState {
            connectionState = .disconnected
        }
    }

    public func connect(to cube: DiscoveredCube) {
        guard let peripheral = peripheralsByID[cube.id] else { return }
        connect(peripheral: peripheral)
    }

    public func submitManualMAC(_ mac: String) {
        guard let peripheral = activePeripheral else { return }
        guard GanCubeDefinitions.salt(fromMAC: mac) != nil else { return }
        let normalized = mac.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        macByID[peripheral.identifier] = normalized
        saveMACs()
        connect(peripheral: peripheral)
    }

    public func disconnect() {
        userInitiatedDisconnect = true
        pendingReconnectWorkItem?.cancel()
        pendingReconnectWorkItem = nil
        stopScanning()
        if let peripheral = activePeripheral {
            centralManager.cancelPeripheralConnection(peripheral)
        }
        cleanupActiveConnection()
        connectionState = .disconnected
    }

    public func forgetLastCube() {
        UserDefaults.standard.removeObject(forKey: Keys.lastPeripheralID)
        disconnect()
    }

    public func requestBatteryRefresh() {
        sendCommand(.requestBattery)
    }

    // MARK: - Private Connection Helpers

    private func connect(peripheral: CBPeripheral) {
        stopScanning()
        userInitiatedDisconnect = false
        lastError = nil
        activePeripheral = peripheral
        peripheral.delegate = self

        let name = peripheral.name ?? "Smart Cube"
        appendLog("Connecting to \(name)…")
        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Keys.lastPeripheralID)
        connectionState = .connecting(name)
        centralManager.connect(peripheral, options: nil)
    }

    private func attemptAutoReconnectIfNeeded() {
        guard autoReconnect, !userInitiatedDisconnect, centralManager.state == .poweredOn else { return }
        if let uuidString = UserDefaults.standard.string(forKey: Keys.lastPeripheralID),
           let uuid = UUID(uuidString: uuidString) {
            let known = centralManager.retrievePeripherals(withIdentifiers: [uuid])
            if let peripheral = known.first, macByID[uuid] != nil {
                peripheralsByID[uuid] = peripheral
                connect(peripheral: peripheral)
                return
            }
        }
        // Fallback: scan so when cube wakes from sleep it is discovered & auto-connected
        startScanning()
    }

    private func scheduleReconnect(delay: TimeInterval = 2.0) {
        pendingReconnectWorkItem?.cancel()
        guard autoReconnect, !userInitiatedDisconnect else { return }
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.attemptAutoReconnectIfNeeded()
            }
        }
        pendingReconnectWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cleanupActiveConnection() {
        commandCharacteristic = nil
        stateCharacteristic = nil
        encrypter = nil
        protocolDriver = nil
        activeGeneration = nil
        orientationMapper = .identity
        calibrationRawRightFace = nil
        calibrationStep = .waitingForRightTurn
        isCalibrated = false
        batteryLevel = nil
        hardwareName = nil
        lastMoveText = nil
    }

    private func sendCommand(_ command: GanCubeCommand) {
        guard let driver = protocolDriver,
              let msg = driver.createCommandMessage(command) else { return }
        sendRawCommand(msg)
    }

    private func sendRawCommand(_ rawMessage: Data) {
        guard let commandCharacteristic,
              let peripheral = activePeripheral,
              peripheral.state == .connected else { return }
        do {
            let payload: Data
            if let encrypter = self.encrypter {
                payload = try encrypter.encrypt(rawMessage)
            } else {
                payload = rawMessage
            }
            let writeType: CBCharacteristicWriteType = commandCharacteristic.properties.contains(.write)
                ? .withResponse
                : .withoutResponse
            peripheral.writeValue(payload, for: commandCharacteristic, type: writeType)
        } catch {
            // Ignore transient write errors
        }
    }

    private func updateBluetoothState(_ state: CBManagerState) {
        switch state {
        case .poweredOn:
            if shouldScanWhenPoweredOn {
                startScanning()
            } else if case .bluetoothUnavailable = connectionState {
                connectionState = .disconnected
            }
        case .poweredOff:
            cleanupActiveConnection()
            connectionState = .bluetoothUnavailable("Bluetooth is turned off")
        case .unauthorized:
            cleanupActiveConnection()
            connectionState = .bluetoothUnavailable("Bluetooth permission denied")
        case .unsupported:
            cleanupActiveConnection()
            connectionState = .bluetoothUnavailable("Bluetooth LE unsupported")
        case .resetting:
            connectionState = .bluetoothUnavailable("Bluetooth resetting…")
        case .unknown:
            connectionState = .bluetoothUnavailable("Initializing Bluetooth…")
        @unknown default:
            connectionState = .bluetoothUnavailable("Bluetooth unavailable")
        }
    }

    private func loadSavedMACs() {
        guard let dict = UserDefaults.standard.dictionary(forKey: Keys.macByPeripheralID) as? [String: String] else {
            return
        }
        for (k, v) in dict {
            if let uuid = UUID(uuidString: k) {
                macByID[uuid] = v
            }
        }
    }

    private func saveMACs() {
        var dict: [String: String] = [:]
        for (k, v) in macByID {
            dict[k.uuidString] = v
        }
        UserDefaults.standard.set(dict, forKey: Keys.macByPeripheralID)
    }
}

// MARK: - CBCentralManagerDelegate

extension GanCubeBluetoothManager: CBCentralManagerDelegate {
    nonisolated public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor in
            updateBluetoothState(state)
            if state == .poweredOn, activePeripheral == nil, !userInitiatedDisconnect {
                attemptAutoReconnectIfNeeded()
            }
        }
    }

    nonisolated public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        let serviceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let mfgData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data

        let matchesService = serviceUUIDs.contains { uuid in
            GanCubeDefinitions.allServiceUUIDStrings.contains { CBUUID(string: $0) == uuid }
        }
        let matchesName = GanCubeDefinitions.isLikelyGanCubeName(name)
        let extractedMAC = mfgData.flatMap {
            GanCubeDefinitions.extractMAC(fromManufacturerData: $0, allowAnyCIC: matchesName)
        }

        let peripheralID = peripheral.identifier
        let rssiVal = RSSI.intValue
        let isGanLikely = matchesName || matchesService || extractedMAC != nil
        Task { @MainActor in
            peripheralsByID[peripheralID] = peripheral
            if isGanLikely {
                isGanLikelyByID[peripheralID] = true
            } else if isGanLikelyByID[peripheralID] == nil {
                isGanLikelyByID[peripheralID] = false
            }
            if let extractedMAC {
                if macByID[peripheralID] != extractedMAC {
                    appendLog("Discovered \(name ?? "Cube") MAC: \(extractedMAC)")
                }
                macByID[peripheralID] = extractedMAC
                saveMACs()
            }

            let existing = allDiscoveredByID[peripheralID]
            let fallbackName = (isGanLikelyByID[peripheralID] == true)
                ? "GAN Cube (\(peripheralID.uuidString.prefix(4)))"
                : "BLE Device (\(peripheralID.uuidString.prefix(4)))"
            let displayName = (name?.isEmpty == false ? name! : (existing?.name ?? fallbackName))
            let cube = DiscoveredCube(
                id: peripheralID,
                name: displayName,
                rssi: rssiVal,
                macAddress: macByID[peripheralID]
            )
            if existing != cube {
                allDiscoveredByID[peripheralID] = cube
                rebuildDiscoveredCubes()
            }

            // Auto-connect if this is the last paired cube waking up while scanning
            if autoReconnect,
               !userInitiatedDisconnect,
               activePeripheral == nil,
               let lastID = UserDefaults.standard.string(forKey: Keys.lastPeripheralID),
               lastID == peripheralID.uuidString,
               macByID[peripheralID] != nil {
                connect(peripheral: peripheral)
            }
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            appendLog("GATT connected; discovering services…")
            peripheral.discoverServices(nil)
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let msg = error?.localizedDescription ?? "Unknown CoreBluetooth connection error"
        Task { @MainActor in
            appendLog("Failed to connect: \(msg)")
            lastError = "Failed to connect: \(msg)"
            cleanupActiveConnection()
            activePeripheral = nil
            connectionState = .disconnected
            scheduleReconnect(delay: 2.5)
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let msg = error?.localizedDescription
        Task { @MainActor in
            if let msg {
                appendLog("Disconnected: \(msg)")
                if !userInitiatedDisconnect {
                    lastError = "Disconnected: \(msg)"
                }
            } else {
                appendLog("Disconnected.")
            }
            cleanupActiveConnection()
            activePeripheral = nil
            connectionState = .disconnected
            if !userInitiatedDisconnect {
                scheduleReconnect(delay: 1.5)
            }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension GanCubeBluetoothManager: CBPeripheralDelegate {
    nonisolated public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let services = peripheral.services ?? []
        let errMsg = error?.localizedDescription
        Task { @MainActor in
            if let errMsg {
                appendLog("Service discovery error: \(errMsg)")
                lastError = "Service discovery error: \(errMsg)"
                disconnect()
                return
            }

            let foundUUIDs = services.map { $0.uuid.uuidString }.joined(separator: ", ")
            appendLog("Services found: [\(foundUUIDs)]")

            let gen2Svc = CBUUID(string: GanCubeDefinitions.gen2ServiceUUID)
            let gen3Svc = CBUUID(string: GanCubeDefinitions.gen3ServiceUUID)
            let gen4Svc = CBUUID(string: GanCubeDefinitions.gen4ServiceUUID)
            let giikerSvc = CBUUID(string: GanCubeDefinitions.giikerDataServiceUUID)
            let gocubeSvc = CBUUID(string: GanCubeDefinitions.gocubeServiceUUID)
            let qiyiSvc = CBUUID(string: GanCubeDefinitions.qiyiServiceUUID)
            let moyu32Svc = CBUUID(string: GanCubeDefinitions.moyu32ServiceUUID)

            for service in services {
                if service.uuid == gen2Svc {
                    activeGeneration = .gen2
                    protocolDriver = GanGen2ProtocolDriver()
                    appendLog("Matched GAN Gen2 service")
                    peripheral.discoverCharacteristics([
                        CBUUID(string: GanCubeDefinitions.gen2CommandCharacteristicUUID),
                        CBUUID(string: GanCubeDefinitions.gen2StateCharacteristicUUID)
                    ], for: service)
                    return
                } else if service.uuid == gen3Svc {
                    activeGeneration = .gen3
                    protocolDriver = GanGen3ProtocolDriver()
                    appendLog("Matched GAN Gen3 service")
                    peripheral.discoverCharacteristics([
                        CBUUID(string: GanCubeDefinitions.gen3CommandCharacteristicUUID),
                        CBUUID(string: GanCubeDefinitions.gen3StateCharacteristicUUID)
                    ], for: service)
                    return
                } else if service.uuid == gen4Svc {
                    let is251 = GanCubeDefinitions.isGan251Device(peripheral.name)
                    activeGeneration = is251 ? .gan251 : .gen4
                    protocolDriver = GanGen4ProtocolDriver()
                    appendLog("Matched \(activeGeneration!.rawValue) service")
                    peripheral.discoverCharacteristics([
                        CBUUID(string: GanCubeDefinitions.gen4CommandCharacteristicUUID),
                        CBUUID(string: GanCubeDefinitions.gen4StateCharacteristicUUID),
                        CBUUID(string: GanCubeDefinitions.gan251CommandCharacteristicAltUUID)
                    ], for: service)
                    return
                } else if service.uuid == giikerSvc {
                    activeGeneration = .giiker
                    protocolDriver = GiikerProtocolDriver()
                    appendLog("Matched Giiker service")
                    peripheral.discoverCharacteristics([
                        CBUUID(string: GanCubeDefinitions.giikerDataCharacteristicUUID)
                    ], for: service)
                    return
                } else if service.uuid == gocubeSvc {
                    activeGeneration = .gocube
                    protocolDriver = GoCubeProtocolDriver()
                    appendLog("Matched GoCube / Rubik's service")
                    peripheral.discoverCharacteristics([
                        CBUUID(string: GanCubeDefinitions.gocubeWriteCharacteristicUUID),
                        CBUUID(string: GanCubeDefinitions.gocubeReadCharacteristicUUID)
                    ], for: service)
                    return
                } else if service.uuid == moyu32Svc {
                    activeGeneration = .moyu32
                    appendLog("Matched MoYu32 service")
                    peripheral.discoverCharacteristics([
                        CBUUID(string: GanCubeDefinitions.moyu32ReadCharacteristicUUID),
                        CBUUID(string: GanCubeDefinitions.moyu32WriteCharacteristicUUID)
                    ], for: service)
                    return
                } else if service.uuid == qiyiSvc {
                    activeGeneration = .qiyi
                    appendLog("Matched QiYi service")
                    peripheral.discoverCharacteristics([
                        CBUUID(string: GanCubeDefinitions.qiyiCubeCharacteristicUUID)
                    ], for: service)
                    return
                }
            }
            // No matching smartcube service found
            lastError = "No supported smartcube service found. Found: [\(foundUUIDs)]"
            appendLog(lastError!)
            disconnect()
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let chars = service.characteristics ?? []
        let errMsg = error?.localizedDescription
        Task { @MainActor in
            if let errMsg {
                appendLog("Characteristic discovery error: \(errMsg)")
                lastError = "Characteristic discovery error: \(errMsg)"
                disconnect()
                return
            }

            guard let gen = activeGeneration else {
                lastError = "Missing cube generation during characteristic setup."
                disconnect()
                return
            }

            let needsMAC: Bool
            switch gen {
            case .giiker, .gocube:
                needsMAC = false
            case .gen2, .gen3, .gen4, .gan251, .qiyi, .moyu32:
                needsMAC = true
            }

            let mac = macByID[peripheral.identifier]
            if needsMAC && mac == nil {
                appendLog("MAC address required for \(gen.rawValue); prompting user.")
                connectionState = .needsMACAddress(peripheral.name ?? gen.rawValue)
                return
            }

            switch gen {
            case .gen2:
                let cmdUUID = CBUUID(string: GanCubeDefinitions.gen2CommandCharacteristicUUID)
                let stateUUID = CBUUID(string: GanCubeDefinitions.gen2StateCharacteristicUUID)
                for ch in chars {
                    if ch.uuid == cmdUUID { commandCharacteristic = ch }
                    else if ch.uuid == stateUUID { stateCharacteristic = ch }
                }
            case .gen3:
                let cmdUUID = CBUUID(string: GanCubeDefinitions.gen3CommandCharacteristicUUID)
                let stateUUID = CBUUID(string: GanCubeDefinitions.gen3StateCharacteristicUUID)
                for ch in chars {
                    if ch.uuid == cmdUUID { commandCharacteristic = ch }
                    else if ch.uuid == stateUUID { stateCharacteristic = ch }
                }
            case .gen4, .gan251:
                let cmdUUID = CBUUID(string: GanCubeDefinitions.gen4CommandCharacteristicUUID)
                let altCmdUUID = CBUUID(string: GanCubeDefinitions.gan251CommandCharacteristicAltUUID)
                let stateUUID = CBUUID(string: GanCubeDefinitions.gen4StateCharacteristicUUID)
                for ch in chars {
                    if ch.uuid == cmdUUID || (gen == .gan251 && ch.uuid == altCmdUUID) { commandCharacteristic = ch }
                    else if ch.uuid == stateUUID { stateCharacteristic = ch }
                }
            case .giiker:
                let dataUUID = CBUUID(string: GanCubeDefinitions.giikerDataCharacteristicUUID)
                for ch in chars where ch.uuid == dataUUID {
                    stateCharacteristic = ch
                }
            case .gocube:
                let writeUUID = CBUUID(string: GanCubeDefinitions.gocubeWriteCharacteristicUUID)
                let readUUID = CBUUID(string: GanCubeDefinitions.gocubeReadCharacteristicUUID)
                for ch in chars {
                    if ch.uuid == writeUUID { commandCharacteristic = ch }
                    else if ch.uuid == readUUID { stateCharacteristic = ch }
                }
            case .qiyi:
                let cubeUUID = CBUUID(string: GanCubeDefinitions.qiyiCubeCharacteristicUUID)
                for ch in chars where ch.uuid == cubeUUID {
                    commandCharacteristic = ch
                    stateCharacteristic = ch
                }
                if let mac { protocolDriver = QiYiProtocolDriver(mac: mac) }
            case .moyu32:
                let readUUID = CBUUID(string: GanCubeDefinitions.moyu32ReadCharacteristicUUID)
                let writeUUID = CBUUID(string: GanCubeDefinitions.moyu32WriteCharacteristicUUID)
                for ch in chars {
                    if ch.uuid == writeUUID { commandCharacteristic = ch }
                    else if ch.uuid == readUUID { stateCharacteristic = ch }
                }
                if let mac { protocolDriver = Moyu32ProtocolDriver(mac: mac) }
            }

            guard let stateChar = stateCharacteristic else {
                let found = chars.map { $0.uuid.uuidString }.joined(separator: ", ")
                lastError = "Missing state characteristic for \(gen.rawValue). Found: [\(found)]"
                appendLog(lastError!)
                disconnect()
                return
            }

            if gen == .gen2 || gen == .gen3 || gen == .gen4 || gen == .gan251, let mac {
                do {
                    let keyPair = GanCubeDefinitions.keyPair(forDeviceName: peripheral.name)
                    encrypter = try GanCubeEncrypter(keyPair: keyPair, mac: mac)
                } catch {
                    lastError = "Invalid MAC address (\(mac)): \(error.localizedDescription)"
                    connectionState = .needsMACAddress(peripheral.name ?? "Smart Cube")
                    return
                }
            } else {
                encrypter = nil
            }

            appendLog("Enabling notifications on state characteristic…")
            peripheral.setNotifyValue(true, for: stateChar)
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        let isNotifying = characteristic.isNotifying
        let name = peripheral.name ?? "GAN Cube"
        let errMsg = error?.localizedDescription
        Task { @MainActor in
            if let errMsg {
                appendLog("Notification error: \(errMsg)")
                lastError = "Failed to enable cube notifications: \(errMsg)"
                disconnect()
                return
            }
            guard isNotifying, let gen = activeGeneration else {
                appendLog("Notifications did not become active (isNotifying=false)")
                lastError = "Cube refused BLE notifications."
                disconnect()
                return
            }

            appendLog("Connected (\(gen.rawValue))! Requesting facelets…")
            orientationMapper = .identity
            calibrationRawRightFace = nil
            calibrationStep = .waitingForRightTurn
            isCalibrated = false
            connectionState = .connected(name: name, generation: gen)

            // Critical: request initial facelets state so driver initializes lastSerial
            sendCommand(.requestFacelets)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.sendCommand(.requestHardware)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                self.sendCommand(.requestBattery)
            }
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value, !data.isEmpty else { return }
        let timestamp = Date().timeIntervalSinceReferenceDate
        Task { @MainActor in
            guard let driver = protocolDriver, let gen = activeGeneration else { return }
            do {
                let payload: Data
                if let encrypter {
                    guard data.count >= 16 else { return }
                    let dec = try encrypter.decrypt(data)
                    switch gen {
                    case .gen2: guard GanPacketValidator.isValidGen2(dec) else { return }
                    case .gen3: guard GanPacketValidator.isValidGen3(dec) else { return }
                    case .gen4, .gan251: guard GanPacketValidator.isValidGen4(dec) else { return }
                    default: break
                    }
                    payload = dec
                } else {
                    payload = data
                }
                let events = driver.handleStateEvent(
                    payload,
                    timestamp: timestamp,
                    sendRawCommand: { [weak self] raw in
                        self?.sendRawCommand(raw)
                    },
                    requestDisconnect: { [weak self] in
                        self?.centralManager.cancelPeripheralConnection(peripheral)
                    }
                )
                for event in events {
                    switch event {
                    case .move(let move):
                        if isCalibrated {
                            let remapped = orientationMapper.remap(move)
                            lastMoveText = remapped.move
                            movePublisher.send(remapped)
                        } else {
                            lastMoveText = move.move
                            handleCalibrationMove(move)
                        }
                    case .battery(let level):
                        batteryLevel = level
                    case .hardware(let name, _, _, _):
                        hardwareName = name
                    case .facelets:
                        break
                    case .disconnect:
                        break
                    }
                }
            } catch {
                // Ignore malformed packet
            }
        }
    }
}
