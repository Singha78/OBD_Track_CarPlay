import Foundation

enum ELM327Parser {
    /// Parses a raw ELM327 response string for a requested PID and updates the given `OBDData` struct.
    /// Returns `true` if a valid value was decoded.
    @discardableResult
    static func parse(response: String, for pid: OBDPID, into data: inout OBDData) -> Bool {
        let upper = response.uppercased()
        if upper.contains("NO DATA") || upper.contains("ERROR") || upper.contains("UNABLE") || upper.contains("?") {
            return false
        }

        // Remove whitespace, carriage returns, prompt `>` and keep only hex pairs
        let cleaned = upper
            .replacingOccurrences(of: "SEARCHING...", with: "")
            .replacingOccurrences(of: ">", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: " ", with: "")

        let prefix = pid.responsePrefix
        guard let range = cleaned.range(of: prefix) else {
            return false
        }

        let hexPayload = String(cleaned[range.upperBound...])
        let bytes = extractHexBytes(from: hexPayload)
        guard !bytes.isEmpty else { return false }

        switch pid {
        case .coolantTemp:
            data.coolantTempC = Double(bytes[0]) - 40.0
        case .oilTemp:
            data.oilTempC = Double(bytes[0]) - 40.0
        case .intakeTemp:
            data.intakeTempC = Double(bytes[0]) - 40.0
        case .rpm:
            guard bytes.count >= 2 else { return false }
            data.rpm = Double(bytes[0] * 256 + bytes[1]) / 4.0
        case .speed:
            data.speedKmh = Double(bytes[0])
        case .throttle:
            data.throttlePercent = Double(bytes[0]) * 100.0 / 255.0
        case .engineLoad:
            data.engineLoadPercent = Double(bytes[0]) * 100.0 / 255.0
        case .mapPressure:
            let mapKpa = Double(bytes[0])
            data.mapKpa = mapKpa
            // Atmospheric pressure ~101.3 kPa -> relative boost in bar
            data.boostBar = (mapKpa - 101.3) / 100.0
        case .batteryVoltage:
            guard bytes.count >= 2 else { return false }
            data.batteryVoltage = Double(bytes[0] * 256 + bytes[1]) / 1000.0
        case .fuelLevel:
            data.fuelLevelPercent = Double(bytes[0]) * 100.0 / 255.0
        }

        data.timestamp = Date()
        return true
    }

    private static func extractHexBytes(from hex: String) -> [Int] {
        var bytes: [Int] = []
        var idx = hex.startIndex
        while hex.distance(from: idx, to: hex.endIndex) >= 2 && bytes.count < 4 {
            let nextIdx = hex.index(idx, offsetBy: 2)
            let pair = String(hex[idx..<nextIdx])
            if let value = Int(pair, radix: 16) {
                bytes.append(value)
            } else {
                break
            }
            idx = nextIdx
        }
        return bytes
    }
}
