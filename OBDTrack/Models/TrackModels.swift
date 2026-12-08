import Foundation
import CoreLocation

struct TrackPoint: Codable, Equatable, Hashable, Identifiable {
    var id: UUID = UUID()
    var latitude: Double
    var longitude: Double
    var elevation: Double?

    init(id: UUID = UUID(), latitude: Double, longitude: Double, elevation: Double? = nil) {
        self.id = id
        self.latitude = latitude
        self.longitude = longitude
        self.elevation = elevation
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct TrackLine: Codable, Equatable, Hashable {
    var latitude: Double
    var longitude: Double
    /// Track forward heading in degrees (0 = North, 90 = East).
    /// The gate line itself is drawn perpendicular to this heading.
    var headingDegrees: Double
    /// Full gate width in meters (half on each side of centerline).
    var widthMeters: Double

    init(latitude: Double, longitude: Double, headingDegrees: Double, widthMeters: Double = 24.0) {
        self.latitude = latitude
        self.longitude = longitude
        self.headingDegrees = headingDegrees
        self.widthMeters = widthMeters
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// Returns the two endpoints of the perpendicular crossing gate in geographic coordinates.
    func gateEndpoints() -> (CLLocationCoordinate2D, CLLocationCoordinate2D) {
        let halfWidth = widthMeters / 2.0
        let perpRad = (headingDegrees + 90.0) * .pi / 180.0
        let metersPerDegLat = 111_320.0
        let metersPerDegLon = max(1.0, 111_320.0 * cos(latitude * .pi / 180.0))

        let dNorth = cos(perpRad) * halfWidth
        let dEast = sin(perpRad) * halfWidth

        let dLat = dNorth / metersPerDegLat
        let dLon = dEast / metersPerDegLon

        let p1 = CLLocationCoordinate2D(latitude: latitude + dLat, longitude: longitude + dLon)
        let p2 = CLLocationCoordinate2D(latitude: latitude - dLat, longitude: longitude - dLon)
        return (p1, p2)
    }

    var gateCoordinates: [CLLocationCoordinate2D] {
        let (p1, p2) = gateEndpoints()
        return [p1, p2]
    }
}

enum TrackType: String, Codable, CaseIterable, Identifiable {
    case circuit = "Circuit fermé"
    case pointToPoint = "Spéciale / Côte"

    var id: String { rawValue }
}

struct Track: Codable, Equatable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var country: String
    var trackType: TrackType = .circuit
    var points: [TrackPoint]
    var startFinishLine: TrackLine
    var finishLine: TrackLine? = nil // Used only for point-to-point tracks
    var sectorLines: [TrackLine] = [] // Usually 2 lines -> 3 sectors (S1, S2, S3)
    var isBuiltIn: Bool = false
    var createdAt: Date = Date()

    /// Total track length in meters computed along the polyline.
    var lengthMeters: Double {
        guard points.count >= 2 else { return 0 }
        var total: Double = 0
        for i in 0..<(points.count - 1) {
            total += TrackGeometry.distanceMeters(from: points[i].coordinate, to: points[i + 1].coordinate)
        }
        if trackType == .circuit, let first = points.first, let last = points.last {
            total += TrackGeometry.distanceMeters(from: last.coordinate, to: first.coordinate)
        }
        return total
    }

    var lengthKilometersFormatted: String {
        String(format: "%.2f km", lengthMeters / 1000.0)
    }

    var centerCoordinate: CLLocationCoordinate2D {
        guard !points.isEmpty else {
            return startFinishLine.coordinate
        }
        let avgLat = points.map(\.latitude).reduce(0, +) / Double(points.count)
        let avgLon = points.map(\.longitude).reduce(0, +) / Double(points.count)
        return CLLocationCoordinate2D(latitude: avgLat, longitude: avgLon)
    }

    /// Distance from any GPS coordinate to the track's start/finish line in meters.
    func distanceToStartMeters(from coordinate: CLLocationCoordinate2D) -> Double {
        TrackGeometry.distanceMeters(from: coordinate, to: startFinishLine.coordinate)
    }

    /// Automatically computes reasonable Start/Finish and 2 sector lines (S1/S2) from a list of points.
    static func makeFromPoints(
        name: String,
        country: String,
        trackType: TrackType = .circuit,
        points: [TrackPoint],
        gateWidthMeters: Double = 24.0,
        isBuiltIn: Bool = false
    ) -> Track {
        let validPoints = points.count >= 2 ? points : [
            TrackPoint(latitude: 47.9560, longitude: 0.2077),
            TrackPoint(latitude: 47.9575, longitude: 0.2090)
        ]

        let startHeading = TrackGeometry.bearingDegrees(
            from: validPoints[0].coordinate,
            to: validPoints[min(1, validPoints.count - 1)].coordinate
        )
        let startLine = TrackLine(
            latitude: validPoints[0].latitude,
            longitude: validPoints[0].longitude,
            headingDegrees: startHeading,
            widthMeters: gateWidthMeters
        )

        var finishLine: TrackLine? = nil
        if trackType == .pointToPoint, validPoints.count >= 2 {
            let lastIdx = validPoints.count - 1
            let finishHeading = TrackGeometry.bearingDegrees(
                from: validPoints[lastIdx - 1].coordinate,
                to: validPoints[lastIdx].coordinate
            )
            finishLine = TrackLine(
                latitude: validPoints[lastIdx].latitude,
                longitude: validPoints[lastIdx].longitude,
                headingDegrees: finishHeading,
                widthMeters: gateWidthMeters
            )
        }

        // Compute 2 automatic sector splits at 33% and 66% of total distance
        let sectorLines = TrackGeometry.generateSectorLines(
            for: validPoints,
            closedLoop: trackType == .circuit,
            fractions: [1.0 / 3.0, 2.0 / 3.0],
            widthMeters: gateWidthMeters
        )

        return Track(
            name: name,
            country: country,
            trackType: trackType,
            points: validPoints,
            startFinishLine: startLine,
            finishLine: finishLine,
            sectorLines: sectorLines,
            isBuiltIn: isBuiltIn
        )
    }
}

enum TrackGeometry {
    static func distanceMeters(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let locA = CLLocation(latitude: a.latitude, longitude: a.longitude)
        let locB = CLLocation(latitude: b.latitude, longitude: b.longitude)
        return locA.distance(from: locB)
    }

    static func bearingDegrees(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180.0
        let lon1 = a.longitude * .pi / 180.0
        let lat2 = b.latitude * .pi / 180.0
        let lon2 = b.longitude * .pi / 180.0
        let dLon = lon2 - lon1
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        var deg = atan2(y, x) * 180.0 / .pi
        if deg < 0 { deg += 360.0 }
        return deg
    }

    static func headingDifferenceDegrees(_ a: Double, _ b: Double) -> Double {
        var diff = abs(a - b).truncatingRemainder(dividingBy: 360.0)
        if diff > 180.0 { diff = 360.0 - diff }
        return diff
    }

    /// Projects a geographic coordinate to local 2D metric (East X, North Y) around an origin.
    static func projectToMeters(_ coord: CLLocationCoordinate2D, origin: CLLocationCoordinate2D) -> (x: Double, y: Double) {
        let metersPerDegLat = 111_320.0
        let metersPerDegLon = max(1.0, 111_320.0 * cos(origin.latitude * .pi / 180.0))
        let x = (coord.longitude - origin.longitude) * metersPerDegLon
        let y = (coord.latitude - origin.latitude) * metersPerDegLat
        return (x, y)
    }

    /// Checks if movement segment P1->P2 intersects gate segment Q1->Q2.
    /// Returns the interpolation factor `t` in [0, 1] along P1->P2 if intersected.
    static func segmentIntersectionFactor(
        p1: (x: Double, y: Double),
        p2: (x: Double, y: Double),
        q1: (x: Double, y: Double),
        q2: (x: Double, y: Double)
    ) -> Double? {
        let rx = p2.x - p1.x
        let ry = p2.y - p1.y
        let sx = q2.x - q1.x
        let sy = q2.y - q1.y

        let denom = rx * sy - ry * sx
        if abs(denom) < 1e-9 { return nil }

        let qpx = q1.x - p1.x
        let qpy = q1.y - p1.y

        let t = (qpx * sy - qpy * sx) / denom
        let u = (qpx * ry - qpy * rx) / denom

        if t >= 0.0 && t <= 1.0 && u >= 0.0 && u <= 1.0 {
            return t
        }
        return nil
    }

    static func generateSectorLines(
        for points: [TrackPoint],
        closedLoop: Bool,
        fractions: [Double],
        widthMeters: Double
    ) -> [TrackLine] {
        guard points.count >= 4 else { return [] }
        var cumulative: [Double] = [0]
        for i in 1..<points.count {
            let d = distanceMeters(from: points[i - 1].coordinate, to: points[i].coordinate)
            cumulative.append(cumulative[i - 1] + d)
        }
        var total = cumulative.last ?? 0
        if closedLoop {
            total += distanceMeters(from: points[points.count - 1].coordinate, to: points[0].coordinate)
        }
        guard total > 50 else { return [] }

        var result: [TrackLine] = []
        for frac in fractions {
            let target = total * frac
            if let idx = cumulative.firstIndex(where: { $0 >= target }), idx > 0 {
                let prevIdx = idx - 1
                let segLen = max(0.01, cumulative[idx] - cumulative[prevIdx])
                let ratio = (target - cumulative[prevIdx]) / segLen
                let lat = points[prevIdx].latitude + (points[idx].latitude - points[prevIdx].latitude) * ratio
                let lon = points[prevIdx].longitude + (points[idx].longitude - points[prevIdx].longitude) * ratio
                let heading = bearingDegrees(from: points[prevIdx].coordinate, to: points[idx].coordinate)
                result.append(TrackLine(latitude: lat, longitude: lon, headingDegrees: heading, widthMeters: widthMeters))
            }
        }
        return result
    }
}
