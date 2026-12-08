import Foundation
import CoreBluetooth

protocol OBDTransport: AnyObject {
    var onResponse: ((String) -> Void)? { get set }
    var onStateChange: ((OBDConnectionStatus) -> Void)? { get set }
    var onLog: ((String, String) -> Void)? { get set }

    func sendCommand(_ command: String)
    func disconnect()
}

final class OBDBLETransport: NSObject, OBDTransport {
    var onResponse: ((String) -> Void)?
    var onStateChange: ((OBDConnectionStatus) -> Void)?
    var onLog: ((String, String) -> Void)?
    var onDiscoveredDevicesChanged: (([DiscoveredBLEDevice]) -> Void)?

    // Common ELM327 BLE Service UUIDs (Vgate iCar Pro, Veepeak, OBDLink CX, generic FFF0/FFE0)
    private let knownServiceUUIDs: [CBUUID] = [
        CBUUID(string: "18F0"),
        CBUUID(string: "FFF0"),
        CBUUID(string: "FFE0"),
        CBUUID(string: "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2")
    ]

    private var centralManager: CBCentralManager!
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var discoveredDevices: [DiscoveredBLEDevice] = []
    private var connectedPeripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?
    private var receiveBuffer: String = ""
    private var shouldScanWhenPoweredOn = false
    private var pendingConnectId: UUID?

    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: .main)
    }

    func startScan() {
        discoveredDevices.removeAll()
        peripheralsById.removeAll()
        onDiscoveredDevicesChanged?([])

        if centralManager.state == .poweredOn {
            shouldScanWhenPoweredOn = false
            onStateChange?(.scanning)
            onLog?("SYS", "Scan Bluetooth BLE démarré...")
            // Scan broadly so any OBD-II BLE dongle (even non-standard advertising) is discovered
            centralManager.scanForPeripherals(withServices: nil, options: [
                CBCentralManagerScanOptionAllowDuplicatesKey: false
            ])
        } else if centralManager.state == .poweredOff {
            onStateChange?(.error("Bluetooth désactivé"))
        } else if centralManager.state == .unauthorized {
            onStateChange?(.error("Permission Bluetooth refusée"))
        } else {
            shouldScanWhenPoweredOn = true
            onStateChange?(.scanning)
        }
    }

    func stopScan() {
        shouldScanWhenPoweredOn = false
        if centralManager.isScanning {
            centralManager.stopScan()
        }
    }

    func connect(to deviceId: UUID) {
        stopScan()
        guard let peripheral = peripheralsById[deviceId] else {
            pendingConnectId = deviceId
            onStateChange?(.error("Périphérique introuvable"))
            return
        }
        connectedPeripheral = peripheral
        peripheral.delegate = self
        onStateChange?(.connecting)
        onLog?("SYS", "Connexion à \(peripheral.name ?? deviceId.uuidString)...")
        centralManager.connect(peripheral, options: nil)
    }

    func sendCommand(_ command: String) {
        guard let peripheral = connectedPeripheral,
              let characteristic = writeCharacteristic else { return }
        let raw = command.hasSuffix("\r") ? command : command + "\r"
        guard let data = raw.data(using: .ascii) else { return }
        let writeType: CBCharacteristicWriteType = characteristic.properties.contains(.writeWithoutResponse)
            ? .withoutResponse
            : .withResponse
        onLog?("TX", command)
        peripheral.writeValue(data, for: characteristic, type: writeType)
    }

    func disconnect() {
        stopScan()
        if let peripheral = connectedPeripheral {
            centralManager.cancelPeripheralConnection(peripheral)
        }
        connectedPeripheral = nil
        writeCharacteristic = nil
        notifyCharacteristic = nil
        receiveBuffer = ""
        onStateChange?(.disconnected)
    }
}

extension OBDBLETransport: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if shouldScanWhenPoweredOn {
                startScan()
            }
        case .poweredOff:
            onStateChange?(.error("Bluetooth désactivé"))
        case .unauthorized:
            onStateChange?(.error("Autorisation Bluetooth requise"))
        case .unsupported:
            onStateChange?(.error("BLE non supporté"))
        default:
            break
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        // Filter out unnamed devices unless they advertise a known OBD BLE service
        let advertisedServices = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let hasKnownService = advertisedServices.contains(where: { knownServiceUUIDs.contains($0) })
        guard !name.isEmpty || hasKnownService else { return }

        let displayName = name.isEmpty ? "OBD BLE (\(peripheral.identifier.uuidString.prefix(4)))" : name
        peripheralsById[peripheral.identifier] = peripheral

        let device = DiscoveredBLEDevice(id: peripheral.identifier, name: displayName, rssi: RSSI.intValue)
        if let idx = discoveredDevices.firstIndex(where: { $0.id == device.id }) {
            discoveredDevices[idx] = device
        } else {
            discoveredDevices.append(device)
        }
        // Sort OBD-looking names first, then by signal strength
        discoveredDevices.sort { lhs, rhs in
            let lObd = Self.looksLikeOBD(lhs.name)
            let rObd = Self.looksLikeOBD(rhs.name)
            if lObd != rObd { return lObd }
            return lhs.rssi > rhs.rssi
        }
        onDiscoveredDevicesChanged?(discoveredDevices)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        onStateChange?(.initializing)
        onLog?("SYS", "Connecté BLE, découverte des services GATT...")
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        onStateChange?(.error(error?.localizedDescription ?? "Échec de connexion BLE"))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        writeCharacteristic = nil
        notifyCharacteristic = nil
        receiveBuffer = ""
        onLog?("SYS", "Déconnecté BLE")
        onStateChange?(.disconnected)
    }

    private static func looksLikeOBD(_ name: String) -> Bool {
        let upper = name.uppercased()
        let keywords = ["OBD", "ELM", "VGATE", "ICAR", "VEEPEAK", "CARISTA", "IOS-VLINK", "VLINK", "BT-LINK", "V-LINK"]
        return keywords.contains(where: { upper.contains($0) })
    }
}

extension OBDBLETransport: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else {
            onStateChange?(.error("Services GATT introuvables"))
            return
        }
        // Prioritize known OBD services first
        let preferred = services.filter { knownServiceUUIDs.contains($0.uuid) }
        let targets = preferred.isEmpty ? services : preferred
        for service in targets {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let characteristics = service.characteristics else { return }

        for char in characteristics {
            if char.properties.contains(.notify) || char.properties.contains(.indicate) {
                if notifyCharacteristic == nil {
                    notifyCharacteristic = char
                    peripheral.setNotifyValue(true, for: char)
                }
            }
            if char.properties.contains(.write) || char.properties.contains(.writeWithoutResponse) {
                if writeCharacteristic == nil {
                    writeCharacteristic = char
                }
            }
        }

        if writeCharacteristic != nil && notifyCharacteristic != nil {
            let name = peripheral.name ?? "OBD BLE"
            onLog?("SYS", "Canal ELM327 prêt (\(name))")
            onStateChange?(.connected(name))
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil,
              let data = characteristic.value,
              let chunk = String(data: data, encoding: .ascii) ?? String(data: data, encoding: .utf8) else {
            return
        }
        receiveBuffer += chunk
        while let promptIdx = receiveBuffer.firstIndex(of: ">") {
            let message = String(receiveBuffer[..<promptIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            receiveBuffer = String(receiveBuffer[receiveBuffer.index(after: promptIdx)...])
            if !message.isEmpty {
                onLog?("RX", message.replacingOccurrences(of: "\r", with: " "))
                onResponse?(message)
            }
        }
    }
}
