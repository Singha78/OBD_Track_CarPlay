import Foundation

enum TrackImportError: LocalizedError {
    case unreadableFile
    case unsupportedFormat
    case insufficientPoints

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            return "Impossible de lire le fichier sélectionné."
        case .unsupportedFormat:
            return "Format non supporté. Utilisez un fichier .gpx, .kml ou .json."
        case .insufficientPoints:
            return "Le fichier ne contient pas assez de points GPS (minimum 3 points requis)."
        }
    }
}

enum TrackImporterExporter {
    static func importTrack(from url: URL) throws -> Track {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }

        guard let data = try? Data(contentsOf: url) else {
            throw TrackImportError.unreadableFile
        }

        let ext = url.pathExtension.lowercased()
        let fallbackName = url.deletingPathExtension().lastPathComponent

        switch ext {
        case "json":
            return try decodeTrackJSON(data: data, fallbackName: fallbackName)
        case "gpx":
            return try parseGPX(data: data, fallbackName: fallbackName)
        case "kml":
            return try parseKML(data: data, fallbackName: fallbackName)
        default:
            // Try auto-detection if extension is missing
            if let text = String(data: data, encoding: .utf8) {
                if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
                    return try decodeTrackJSON(data: data, fallbackName: fallbackName)
                } else if text.contains("<gpx") {
                    return try parseGPX(data: data, fallbackName: fallbackName)
                } else if text.contains("<kml") {
                    return try parseKML(data: data, fallbackName: fallbackName)
                }
            }
            throw TrackImportError.unsupportedFormat
        }
    }

    static func exportTrackJSON(_ track: Track) throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(track)
        let safeName = sanitizedFileName(track.name)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).json")
        try data.write(to: url, options: .atomic)
        return url
    }

    static func exportTrackGPX(_ track: Track) throws -> URL {
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="OBD Track iOS" xmlns="http://www.topografix.com/GPX/1/1">
          <trk>
            <name>\(escapeXML(track.name))</name>
            <trkseg>
        """
        for pt in track.points {
            xml += "\n      <trkpt lat=\"\(pt.latitude)\" lon=\"\(pt.longitude)\">"
            if let ele = pt.elevation {
                xml += "<ele>\(ele)</ele>"
            }
            xml += "</trkpt>"
        }
        xml += "\n    </trkseg>\n  </trk>\n</gpx>\n"
        let safeName = sanitizedFileName(track.name)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).gpx")
        try xml.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func exportSessionCSV(_ session: TrackSession) throws -> URL {
        var csv = "Lap,Timestamp_s,LapElapsed_s,Distance_m,Latitude,Longitude,Speed_kmh,RPM,Throttle_pct,Coolant_C,Oil_C,Intake_C,Boost_bar\n"
        for lap in session.laps {
            for s in lap.samples {
                let coolant = s.coolantTempC.map { String(format: "%.1f", $0) } ?? ""
                let oil = s.oilTempC.map { String(format: "%.1f", $0) } ?? ""
                let intake = s.intakeTempC.map { String(format: "%.1f", $0) } ?? ""
                let boost = s.boostBar.map { String(format: "%.2f", $0) } ?? ""
                csv += "\(lap.lapNumber),\(String(format: "%.2f", s.timestamp)),\(String(format: "%.2f", s.lapElapsed)),\(String(format: "%.1f", s.distanceMeters)),\(s.latitude),\(s.longitude),\(String(format: "%.1f", s.speedKmh)),\(String(format: "%.0f", s.rpm)),\(String(format: "%.1f", s.throttlePercent)),\(coolant),\(oil),\(intake),\(boost)\n"
            }
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmm"
        let fileName = "OBDTrack_\(sanitizedFileName(session.trackName))_\(formatter.string(from: session.startedAt)).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try csv.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private static func decodeTrackJSON(data: Data, fallbackName: String) throws -> Track {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if var decoded = try? decoder.decode(Track.self, from: data) {
            decoded.id = UUID()
            decoded.isBuiltIn = false
            return decoded
        }

        // Fallback: simple JSON structure { "name": "...", "points": [{"latitude": ..., "longitude": ...}] }
        struct SimpleTrackJSON: Decodable {
            let name: String?
            let country: String?
            let points: [TrackPoint]
        }
        let simple = try decoder.decode(SimpleTrackJSON.self, from: data)
        guard simple.points.count >= 3 else { throw TrackImportError.insufficientPoints }
        return Track.makeFromPoints(
            name: simple.name ?? fallbackName,
            country: simple.country ?? "Importé",
            trackType: .circuit,
            points: simple.points,
            isBuiltIn: false
        )
    }

    private static func parseGPX(data: Data, fallbackName: String) throws -> Track {
        let parser = GPXParserDelegate()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()

        let points = downsampleIfNeeded(parser.points, maxPoints: 350)
        guard points.count >= 3 else { throw TrackImportError.insufficientPoints }

        let name = parser.trackName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = (name?.isEmpty == false) ? name! : fallbackName
        let isClosed = detectClosedLoop(points)

        return Track.makeFromPoints(
            name: finalName,
            country: "GPX Importé",
            trackType: isClosed ? .circuit : .pointToPoint,
            points: points,
            isBuiltIn: false
        )
    }

    private static func parseKML(data: Data, fallbackName: String) throws -> Track {
        let parser = KMLParserDelegate()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()

        let points = downsampleIfNeeded(parser.points, maxPoints: 350)
        guard points.count >= 3 else { throw TrackImportError.insufficientPoints }

        let name = parser.trackName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = (name?.isEmpty == false) ? name! : fallbackName
        let isClosed = detectClosedLoop(points)

        return Track.makeFromPoints(
            name: finalName,
            country: "KML Importé",
            trackType: isClosed ? .circuit : .pointToPoint,
            points: points,
            isBuiltIn: false
        )
    }

    private static func detectClosedLoop(_ points: [TrackPoint]) -> Bool {
        guard let first = points.first, let last = points.last else { return true }
        let gap = TrackGeometry.distanceMeters(from: first.coordinate, to: last.coordinate)
        return gap < 250.0
    }

    private static func downsampleIfNeeded(_ points: [TrackPoint], maxPoints: Int) -> [TrackPoint] {
        guard points.count > maxPoints else { return points }
        let step = Double(points.count) / Double(maxPoints)
        var result: [TrackPoint] = []
        var idx = 0.0
        while Int(idx) < points.count {
            result.append(points[Int(idx)])
            idx += step
        }
        return result
    }

    private static func sanitizedFileName(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }.map(String.init).joined()
    }

    private static func escapeXML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

private final class GPXParserDelegate: NSObject, XMLParserDelegate {
    var points: [TrackPoint] = []
    var trackName: String?

    private var currentElement = ""
    private var currentNameBuffer = ""
    private var currentEleBuffer = ""
    private var currentLat: Double?
    private var currentLon: Double?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName.lowercased()
        if currentElement == "trkpt" || currentElement == "rtept" {
            currentLat = attributeDict["lat"].flatMap(Double.init)
            currentLon = attributeDict["lon"].flatMap(Double.init)
            currentEleBuffer = ""
        } else if currentElement == "name" {
            currentNameBuffer = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if currentElement == "name" {
            currentNameBuffer += string
        } else if currentElement == "ele" {
            currentEleBuffer += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let elem = elementName.lowercased()
        if elem == "trkpt" || elem == "rtept" {
            if let lat = currentLat, let lon = currentLon {
                let ele = Double(currentEleBuffer.trimmingCharacters(in: .whitespacesAndNewlines))
                points.append(TrackPoint(latitude: lat, longitude: lon, elevation: ele))
            }
            currentLat = nil
            currentLon = nil
        } else if elem == "name" && trackName == nil {
            let trimmed = currentNameBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { trackName = trimmed }
        }
        currentElement = ""
    }
}

private final class KMLParserDelegate: NSObject, XMLParserDelegate {
    var points: [TrackPoint] = []
    var trackName: String?

    private var currentElement = ""
    private var buffer = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName.lowercased()
        if currentElement == "coordinates" || currentElement == "name" {
            buffer = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if currentElement == "coordinates" || currentElement == "name" {
            buffer += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let elem = elementName.lowercased()
        if elem == "name" && trackName == nil {
            let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { trackName = trimmed }
        } else if elem == "coordinates" {
            let tokens = buffer
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: .whitespacesAndNewlines)
            for token in tokens where !token.isEmpty {
                let parts = token.split(separator: ",")
                if parts.count >= 2,
                   let lon = Double(parts[0]),
                   let lat = Double(parts[1]) {
                    let ele = parts.count >= 3 ? Double(parts[2]) : nil
                    points.append(TrackPoint(latitude: lat, longitude: lon, elevation: ele))
                }
            }
        }
        currentElement = ""
    }
}
