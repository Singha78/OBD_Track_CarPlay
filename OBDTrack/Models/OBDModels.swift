import Foundation

enum OBDConnectionType: String, CaseIterable, Codable, Identifiable {
    case simulator = "Simulateur"
    case ble = "Bluetooth BLE"
    case wifi = "Wi-Fi ELM327"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .simulator: return "waveform.path.ecg"
        case .ble: return "dot.radiowaves.left.and.right"
        case .wifi: return "wifi"
        }
    }
}

enum OBDConnectionStatus: Equatable {
    case disconnected
    case scanning
    case connecting
    case initializing
    case connected(String)
    case error(String)

    var label: String {
        switch self {
        case .disconnected: return "Déconnecté"
        case .scanning: return "Recherche BLE..."
        case .connecting: return "Connexion..."
        case .initializing: return "Init ELM327..."
        case .connected(let name): return "Connecté • \(name)"
        case .error(let msg): return "Erreur • \(msg)"
        }
    }

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

enum OBDPID: String, CaseIterable, Identifiable {
    case rpm = "010C"
    case speed = "010D"
    case throttle = "0111"
    case engineLoad = "0104"
    case mapPressure = "010B"
    case coolantTemp = "0105"
    case oilTemp = "015C"
    case intakeTemp = "010F"
    case batteryVoltage = "0142"
    case fuelLevel = "012F"

    var id: String { rawValue }

    var responsePrefix: String {
        "41" + rawValue.dropFirst(2)
    }

    var isHighPriority: Bool {
        switch self {
        case .rpm, .speed, .throttle, .mapPressure:
            return true
        default:
            return false
        }
    }
}

struct OBDData: Codable, Equatable {
    var coolantTempC: Double? = nil
    var oilTempC: Double? = nil
    var intakeTempC: Double? = nil
    var rpm: Double = 0
    var speedKmh: Double = 0
    var throttlePercent: Double = 0
    var engineLoadPercent: Double = 0
    var boostBar: Double? = nil
    var mapKpa: Double? = nil
    var batteryVoltage: Double? = nil
    var fuelLevelPercent: Double? = nil
    var timestamp: Date = Date()

    static let empty = OBDData()
}

struct OBDAlertSettings: Codable, Equatable {
    var coolantWarningC: Double = 102
    var coolantCriticalC: Double = 110
    var oilWarningC: Double = 120
    var oilCriticalC: Double = 132
    var intakeWarningC: Double = 55
    var shiftLightRPM: Double = 6500
    var redlineRPM: Double = 7200
    var useImperialUnits: Bool = false
    var wifiHost: String = "192.168.0.10"
    var wifiPort: UInt16 = 35000
    var autoDetectNearestTrack: Bool = true
}

struct DiscoveredBLEDevice: Identifiable, Equatable {
    let id: UUID
    let name: String
    let rssi: Int
}

struct OBDLogEntry: Identifiable {
    let id = UUID()
    let timestamp: Date
    let direction: String // TX / RX / SYS
    let message: String
}
