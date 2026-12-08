import Foundation
import CoreLocation

/// Physics-inspired real-time track simulator that drives any selected Track
/// with realistic corner speeds, gear shifts, RPM, boost, and thermal buildup.
@MainActor
final class TrackSimulator {
    struct TickOutput {
        let coordinate: CLLocationCoordinate2D
        let speedKmh: Double
        let heading: Double
        let timestamp: TimeInterval
        let obd: OBDData
    }

    private var densePoints: [CLLocationCoordinate2D] = []
    private var cumulativeDistances: [Double] = []
    private var targetSpeedsKmh: [Double] = []
    private var totalLengthMeters: Double = 1000

    private var distanceAlongTrack: Double = 0
    private var currentSpeedKmh: Double = 120
    private var coolantTempC: Double = 87.0
    private var oilTempC: Double = 94.0
    private var intakeTempC: Double = 29.0
    private var fuelPercent: Double = 78.0
    private var lapPaceFactor: Double = 1.0
    private var simTime: TimeInterval = 0
    private var timer: Timer?

    var onTick: ((TickOutput) -> Void)?

    func start(track: Track) {
        stop()
        buildDensePath(from: track)
        // Start slightly before start/finish line so lap 1 begins quickly (~2 seconds after start)
        distanceAlongTrack = max(0, totalLengthMeters - 90.0)
        currentSpeedKmh = 155.0
        coolantTempC = 87.5
        oilTempC = 95.0
        intakeTempC = 29.5
        lapPaceFactor = 1.0
        simTime = Date().timeIntervalSince1970

        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.step(dt: 0.1)
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func step(dt: TimeInterval) {
        guard densePoints.count >= 2 else { return }
        simTime += dt

        let targetSpeed = sampleTargetSpeed(at: distanceAlongTrack) * lapPaceFactor
        let accelRate: Double = targetSpeed > currentSpeedKmh ? 26.0 : 52.0 // Brakes stronger than accel
        let deltaV = targetSpeed - currentSpeedKmh
        let maxStep = accelRate * dt
        currentSpeedKmh += max(-maxStep, min(maxStep, deltaV))
        currentSpeedKmh = max(45.0, min(255.0, currentSpeedKmh))

        let speedMs = currentSpeedKmh / 3.6
        let prevDistance = distanceAlongTrack
        distanceAlongTrack += speedMs * dt

        if distanceAlongTrack >= totalLengthMeters {
            distanceAlongTrack -= totalLengthMeters
            // Slight lap-to-lap pace variation (±2.5%) so the live delta visibly swings green/red
            lapPaceFactor = Double.random(in: 0.975...1.03)
        }
        _ = prevDistance

        let (coord, heading) = samplePositionAndHeading(at: distanceAlongTrack)

        // Realistic 6-speed gearbox RPM & throttle simulation
        let throttle: Double = deltaV > 2 ? min(100, 68 + deltaV * 1.4) : (deltaV < -5 ? 0 : 38)
        let rpm = computeRPM(speedKmh: currentSpeedKmh)
        let boostBar = throttle > 50 ? min(1.45, (throttle / 100.0) * (rpm / 6500.0) * 1.55 - 0.1) : -0.55

        // Gradual motorsport thermal curve
        let loadFactor = throttle / 100.0
        coolantTempC = min(106.0, coolantTempC + (loadFactor * 0.045 - 0.015) * dt)
        oilTempC = min(126.0, oilTempC + (loadFactor * 0.075 - 0.018) * dt)
        intakeTempC = max(25.0, min(52.0, intakeTempC + (loadFactor * 0.18 - (currentSpeedKmh / 220.0) * 0.14) * dt))
        fuelPercent = max(5.0, fuelPercent - (0.008 * (0.4 + loadFactor)) * dt)

        let obd = OBDData(
            coolantTempC: coolantTempC,
            oilTempC: oilTempC,
            intakeTempC: intakeTempC,
            rpm: rpm,
            speedKmh: currentSpeedKmh,
            throttlePercent: throttle,
            engineLoadPercent: min(100, throttle * 0.92 + 8),
            boostBar: boostBar,
            mapKpa: 101.3 + boostBar * 100.0,
            batteryVoltage: 14.1 + sin(simTime * 0.7) * 0.08,
            fuelLevelPercent: fuelPercent,
            timestamp: Date()
        )

        onTick?(TickOutput(
            coordinate: coord,
            speedKmh: currentSpeedKmh,
            heading: heading,
            timestamp: simTime,
            obd: obd
        ))
    }

    private func computeRPM(speedKmh: Double) -> Double {
        // 6-speed sporty gear ratios (km/h per 1000 RPM)
        let gearKmhPer1000: [Double] = [10.5, 16.5, 22.8, 29.5, 36.2, 43.0]
        for ratio in gearKmhPer1000 {
            let rpm = (speedKmh / ratio) * 1000.0
            if rpm <= 6950 {
                return max(2400, rpm)
            }
        }
        return min(7250, (speedKmh / gearKmhPer1000.last!) * 1000.0)
    }

    private func buildDensePath(from track: Track) {
        let base = track.points.map(\.coordinate)
        guard base.count >= 2 else { return }

        var pts: [CLLocationCoordinate2D] = []
        let count = track.trackType == .circuit ? base.count : base.count - 1
        for i in 0..<count {
            let a = base[i]
            let b = base[(i + 1) % base.count]
            let dist = TrackGeometry.distanceMeters(from: a, to: b)
            let steps = max(1, Int(dist / 25.0))
            for s in 0..<steps {
                let f = Double(s) / Double(steps)
                pts.append(CLLocationCoordinate2D(
                    latitude: a.latitude + (b.latitude - a.latitude) * f,
                    longitude: a.longitude + (b.longitude - a.longitude) * f
                ))
            }
        }
        if track.trackType == .circuit, let first = pts.first {
            pts.append(first)
        } else if let last = base.last {
            pts.append(last)
        }

        densePoints = pts
        cumulativeDistances = [0]
        for i in 1..<pts.count {
            let d = TrackGeometry.distanceMeters(from: pts[i - 1], to: pts[i])
            cumulativeDistances.append(cumulativeDistances[i - 1] + d)
        }
        totalLengthMeters = max(100, cumulativeDistances.last ?? 1000)

        // Compute target speed at each dense point based on heading change (corner sharpness)
        targetSpeedsKmh = Array(repeating: 195.0, count: pts.count)
        let lookahead = 3
        for i in 0..<pts.count {
            let prev = pts[(i - lookahead + pts.count) % pts.count]
            let curr = pts[i]
            let next = pts[(i + lookahead) % pts.count]
            let h1 = TrackGeometry.bearingDegrees(from: prev, to: curr)
            let h2 = TrackGeometry.bearingDegrees(from: curr, to: next)
            let turnAngle = TrackGeometry.headingDifferenceDegrees(h1, h2)
            // Straight (~0°) -> 215 km/h, medium corner (~45°) -> 125 km/h, hairpin (>90°) -> 70 km/h
            let speed = max(68.0, 215.0 - turnAngle * 1.75)
            targetSpeedsKmh[i] = speed
        }
    }

    private func samplePositionAndHeading(at distance: Double) -> (CLLocationCoordinate2D, Double) {
        guard densePoints.count >= 2 else {
            return (CLLocationCoordinate2D(latitude: 0, longitude: 0), 0)
        }
        let wrapped = distance.truncatingRemainder(dividingBy: totalLengthMeters)
        guard let nextIdx = cumulativeDistances.firstIndex(where: { $0 >= wrapped }), nextIdx > 0 else {
            let h = TrackGeometry.bearingDegrees(from: densePoints[0], to: densePoints[1])
            return (densePoints[0], h)
        }
        let prevIdx = nextIdx - 1
        let segLen = max(0.01, cumulativeDistances[nextIdx] - cumulativeDistances[prevIdx])
        let ratio = (wrapped - cumulativeDistances[prevIdx]) / segLen
        let p1 = densePoints[prevIdx]
        let p2 = densePoints[nextIdx]
        let coord = CLLocationCoordinate2D(
            latitude: p1.latitude + (p2.latitude - p1.latitude) * ratio,
            longitude: p1.longitude + (p2.longitude - p1.longitude) * ratio
        )
        let heading = TrackGeometry.bearingDegrees(from: p1, to: p2)
        return (coord, heading)
    }

    private func sampleTargetSpeed(at distance: Double) -> Double {
        let wrapped = (distance + 60.0).truncatingRemainder(dividingBy: totalLengthMeters)
        guard let idx = cumulativeDistances.firstIndex(where: { $0 >= wrapped }) else {
            return targetSpeedsKmh.first ?? 150.0
        }
        return targetSpeedsKmh[idx]
    }
}
