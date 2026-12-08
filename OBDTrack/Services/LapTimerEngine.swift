import Foundation
import CoreLocation
import Combine

@MainActor
final class LapTimerEngine: ObservableObject {
    @Published var liveState = LiveTimingState()
    @Published var activeSession: TrackSession?

    private var track: Track?
    private var previousCoordinate: CLLocationCoordinate2D?
    private var previousTimestamp: TimeInterval?
    private var sessionStartTimestamp: TimeInterval?
    private var currentLapStartTimestamp: TimeInterval?
    private var currentSectorStartTimestamp: TimeInterval?
    private var currentLapSectorTimes: [TimeInterval] = []
    private var currentLapSamples: [TelemetrySample] = []
    private var currentLapMaxSpeed: Double = 0
    private var currentLapMaxRPM: Double = 0
    private var currentLapMaxCoolant: Double?
    private var currentLapMaxOil: Double?

    /// Reference lap curve (distance in meters -> elapsed lap time in seconds) for live delta computation.
    private var referenceSamples: [(distance: Double, time: TimeInterval)] = []
    private var referenceSectorTimes: [TimeInterval] = []
    private var lastSampleRecordedTime: TimeInterval = 0
    private var lastStartCrossingTimestamp: TimeInterval = -999
    private var lastSectorCrossingTimestamp: TimeInterval = -999

    private var displayTimer: Timer?
    private var isSimulatedSession = false

    func startSession(track: Track, historicalBestLap: LapRecord?, isSimulated: Bool) {
        stopDisplayTimer()
        self.track = track
        self.isSimulatedSession = isSimulated

        let now = Date()
        activeSession = TrackSession(
            trackId: track.id,
            trackName: track.name,
            startedAt: now,
            endedAt: nil,
            isSimulated: isSimulated
        )

        previousCoordinate = nil
        previousTimestamp = nil
        sessionStartTimestamp = nil
        currentLapStartTimestamp = nil
        currentSectorStartTimestamp = nil
        currentLapSectorTimes = []
        currentLapSamples = []
        resetLapPeaks()

        lastSampleRecordedTime = 0
        lastStartCrossingTimestamp = -999
        lastSectorCrossingTimestamp = -999

        if let best = historicalBestLap {
            referenceSamples = best.samples.map { ($0.distanceMeters, $0.lapElapsed) }
            referenceSectorTimes = best.sectorTimes
        } else {
            referenceSamples = []
            referenceSectorTimes = []
        }

        liveState = LiveTimingState(
            isRunning: true,
            isOutLap: true,
            currentLapNumber: 0,
            currentLapTime: 0,
            lastLapTime: nil,
            bestLapTime: historicalBestLap?.lapTime,
            currentDelta: nil,
            predictiveLapTime: nil,
            currentSectorIndex: 0,
            lastCompletedSectorTime: nil,
            lastCompletedSectorDelta: nil,
            currentLapDistanceMeters: 0,
            currentLatitude: track.startFinishLine.latitude,
            currentLongitude: track.startFinishLine.longitude,
            currentHeading: track.startFinishLine.headingDegrees,
            gpsSpeedKmh: 0,
            gpsAccuracyMeters: isSimulated ? 1.5 : 0,
            completedLapsCount: 0
        )

        startDisplayTimer()
    }

    func stopSession() -> TrackSession? {
        stopDisplayTimer()
        liveState.isRunning = false
        guard var finished = activeSession else { return nil }
        finished.endedAt = Date()
        activeSession = nil
        return finished
    }

    func processTelemetryUpdate(
        coordinate: CLLocationCoordinate2D,
        speedKmh: Double,
        heading: Double,
        accuracyMeters: Double,
        timestamp: TimeInterval,
        obd: OBDData
    ) {
        guard liveState.isRunning, let track else { return }

        if sessionStartTimestamp == nil {
            sessionStartTimestamp = timestamp
        }

        let effectiveSpeed = speedKmh > 1 ? speedKmh : obd.speedKmh
        liveState.currentLatitude = coordinate.latitude
        liveState.currentLongitude = coordinate.longitude
        liveState.currentHeading = heading
        liveState.gpsSpeedKmh = effectiveSpeed
        liveState.gpsAccuracyMeters = accuracyMeters

        // Track session-wide peaks
        updateSessionPeaks(speedKmh: effectiveSpeed, obd: obd)

        if let prevCoord = previousCoordinate, let prevTime = previousTimestamp {
            let stepDist = TrackGeometry.distanceMeters(from: prevCoord, to: coordinate)
            let dt = max(0.001, timestamp - prevTime)
            let moveHeading = stepDist > 0.5 ? TrackGeometry.bearingDegrees(from: prevCoord, to: coordinate) : heading

            // 1. Check Start/Finish crossing
            let startLine = track.startFinishLine
            if let t = checkLineCrossing(
                from: prevCoord,
                to: coordinate,
                movementHeading: moveHeading,
                line: startLine,
                origin: track.centerCoordinate
            ), (timestamp - lastStartCrossingTimestamp) > 12.0 {
                let crossingTime = prevTime + t * dt
                let distToCross = stepDist * t
                let distAfterCross = stepDist * (1.0 - t)

                handleStartFinishCrossing(
                    crossingTime: crossingTime,
                    distanceBeforeCross: distToCross,
                    distanceAfterCross: distAfterCross,
                    coordinate: coordinate,
                    speedKmh: effectiveSpeed,
                    obd: obd
                )
            } else if track.trackType == .pointToPoint,
                      let finishLine = track.finishLine,
                      !liveState.isOutLap,
                      let t = checkLineCrossing(
                        from: prevCoord,
                        to: coordinate,
                        movementHeading: moveHeading,
                        line: finishLine,
                        origin: track.centerCoordinate
                      ) {
                let crossingTime = prevTime + t * dt
                let distToCross = stepDist * t
                finishCurrentLap(crossingTime: crossingTime, extraDistance: distToCross, restartImmediately: false)
            } else {
                // Normal progress within lap
                if !liveState.isOutLap {
                    liveState.currentLapDistanceMeters += stepDist
                    updateLapPeaks(speedKmh: effectiveSpeed, obd: obd)

                    // 2. Check Sector Line crossings
                    checkSectorCrossings(
                        from: prevCoord,
                        to: coordinate,
                        movementHeading: moveHeading,
                        prevTime: prevTime,
                        dt: dt,
                        track: track
                    )
                }
            }
        }

        // Update live lap elapsed & delta
        if !liveState.isOutLap, let lapStart = currentLapStartTimestamp {
            let elapsed = max(0, timestamp - lapStart)
            liveState.currentLapTime = elapsed

            // Record sample at ~5 Hz for delta reference & post-session charts
            if timestamp - lastSampleRecordedTime >= 0.2 {
                lastSampleRecordedTime = timestamp
                let sample = TelemetrySample(
                    timestamp: timestamp - (sessionStartTimestamp ?? timestamp),
                    lapElapsed: elapsed,
                    distanceMeters: liveState.currentLapDistanceMeters,
                    latitude: coordinate.latitude,
                    longitude: coordinate.longitude,
                    speedKmh: effectiveSpeed,
                    rpm: obd.rpm,
                    throttlePercent: obd.throttlePercent,
                    coolantTempC: obd.coolantTempC,
                    oilTempC: obd.oilTempC,
                    intakeTempC: obd.intakeTempC,
                    boostBar: obd.boostBar
                )
                currentLapSamples.append(sample)
            }

            updateLiveDelta(currentDistance: liveState.currentLapDistanceMeters, currentElapsed: elapsed)
        }

        previousCoordinate = coordinate
        previousTimestamp = timestamp
    }

    private func handleStartFinishCrossing(
        crossingTime: TimeInterval,
        distanceBeforeCross: Double,
        distanceAfterCross: Double,
        coordinate: CLLocationCoordinate2D,
        speedKmh: Double,
        obd: OBDData
    ) {
        lastStartCrossingTimestamp = crossingTime

        if liveState.isOutLap {
            // Start timed lap 1!
            liveState.isOutLap = false
            liveState.currentLapNumber = 1
            liveState.currentLapTime = 0
            liveState.currentLapDistanceMeters = distanceAfterCross
            liveState.currentSectorIndex = 0
            liveState.currentDelta = nil
            liveState.predictiveLapTime = nil
            currentLapStartTimestamp = crossingTime
            currentSectorStartTimestamp = crossingTime
            currentLapSectorTimes = []
            currentLapSamples = []
            resetLapPeaks()
            updateLapPeaks(speedKmh: speedKmh, obd: obd)
        } else {
            // Complete current lap and immediately start next lap (for closed circuits)
            finishCurrentLap(
                crossingTime: crossingTime,
                extraDistance: distanceBeforeCross,
                restartImmediately: (track?.trackType == .circuit)
            )
            if track?.trackType == .circuit {
                liveState.currentLapDistanceMeters = distanceAfterCross
            }
        }
    }

    private func finishCurrentLap(crossingTime: TimeInterval, extraDistance: Double, restartImmediately: Bool) {
        guard let lapStart = currentLapStartTimestamp else { return }
        let lapTime = crossingTime - lapStart
        guard lapTime >= 8.0 else { return }

        // Close final sector
        if let secStart = currentSectorStartTimestamp {
            let finalSector = crossingTime - secStart
            currentLapSectorTimes.append(finalSector)
            liveState.lastCompletedSectorTime = finalSector
            let sectorIdx = currentLapSectorTimes.count - 1
            if sectorIdx < referenceSectorTimes.count {
                liveState.lastCompletedSectorDelta = finalSector - referenceSectorTimes[sectorIdx]
            }
        }

        // Append exact end-of-lap sample
        let endDist = liveState.currentLapDistanceMeters + extraDistance
        if let lastSample = currentLapSamples.last {
            var closingSample = lastSample
            closingSample.id = UUID()
            closingSample.lapElapsed = lapTime
            closingSample.distanceMeters = endDist
            currentLapSamples.append(closingSample)
        }

        let record = LapRecord(
            lapNumber: liveState.currentLapNumber,
            lapTime: lapTime,
            sectorTimes: currentLapSectorTimes,
            maxSpeedKmh: currentLapMaxSpeed,
            maxRPM: currentLapMaxRPM,
            maxCoolantTempC: currentLapMaxCoolant,
            maxOilTempC: currentLapMaxOil,
            completedAt: Date(),
            samples: currentLapSamples
        )

        activeSession?.laps.append(record)
        liveState.completedLapsCount = activeSession?.laps.count ?? 0
        liveState.lastLapTime = lapTime

        // Update best lap & reference delta curve if faster
        if liveState.bestLapTime == nil || lapTime < (liveState.bestLapTime ?? .greatestFiniteMagnitude) {
            liveState.bestLapTime = lapTime
            referenceSamples = currentLapSamples.map { ($0.distanceMeters, $0.lapElapsed) }
            referenceSectorTimes = currentLapSectorTimes
        }

        if restartImmediately {
            liveState.currentLapNumber += 1
            liveState.currentLapTime = 0
            liveState.currentSectorIndex = 0
            liveState.currentDelta = 0
            liveState.predictiveLapTime = liveState.bestLapTime
            currentLapStartTimestamp = crossingTime
            currentSectorStartTimestamp = crossingTime
            currentLapSectorTimes = []
            currentLapSamples = []
            resetLapPeaks()
        } else {
            liveState.isOutLap = true
            liveState.currentLapTime = lapTime
            currentLapStartTimestamp = nil
            currentSectorStartTimestamp = nil
        }
    }

    private func checkSectorCrossings(
        from prevCoord: CLLocationCoordinate2D,
        to coord: CLLocationCoordinate2D,
        movementHeading: Double,
        prevTime: TimeInterval,
        dt: TimeInterval,
        track: Track
    ) {
        let sectorIdx = liveState.currentSectorIndex
        guard sectorIdx < track.sectorLines.count else { return }
        let line = track.sectorLines[sectorIdx]

        if let t = checkLineCrossing(
            from: prevCoord,
            to: coord,
            movementHeading: movementHeading,
            line: line,
            origin: track.centerCoordinate
        ), (prevTime + t * dt - lastSectorCrossingTimestamp) > 4.0 {
            let crossingTime = prevTime + t * dt
            lastSectorCrossingTimestamp = crossingTime
            if let secStart = currentSectorStartTimestamp {
                let sectorTime = crossingTime - secStart
                currentLapSectorTimes.append(sectorTime)
                liveState.lastCompletedSectorTime = sectorTime
                if sectorIdx < referenceSectorTimes.count {
                    liveState.lastCompletedSectorDelta = sectorTime - referenceSectorTimes[sectorIdx]
                } else {
                    liveState.lastCompletedSectorDelta = nil
                }
            }
            currentSectorStartTimestamp = crossingTime
            liveState.currentSectorIndex = sectorIdx + 1
        }
    }

    private func checkLineCrossing(
        from a: CLLocationCoordinate2D,
        to b: CLLocationCoordinate2D,
        movementHeading: Double,
        line: TrackLine,
        origin: CLLocationCoordinate2D
    ) -> Double? {
        // Verify direction alignment within ±85° so opposite direction doesn't trigger
        let headingDiff = TrackGeometry.headingDifferenceDegrees(movementHeading, line.headingDegrees)
        guard headingDiff <= 85.0 else { return nil }

        let (g1, g2) = line.gateEndpoints()
        let p1 = TrackGeometry.projectToMeters(a, origin: origin)
        let p2 = TrackGeometry.projectToMeters(b, origin: origin)
        let q1 = TrackGeometry.projectToMeters(g1, origin: origin)
        let q2 = TrackGeometry.projectToMeters(g2, origin: origin)

        return TrackGeometry.segmentIntersectionFactor(p1: p1, p2: p2, q1: q1, q2: q2)
    }

    private func updateLiveDelta(currentDistance: Double, currentElapsed: TimeInterval) {
        guard referenceSamples.count >= 2, let bestTime = liveState.bestLapTime else {
            liveState.currentDelta = nil
            liveState.predictiveLapTime = nil
            return
        }

        // Binary/linear search in reference lap samples by cumulative distance
        guard let nextIdx = referenceSamples.firstIndex(where: { $0.distance >= currentDistance }) else {
            if let lastRef = referenceSamples.last {
                let delta = currentElapsed - lastRef.time
                liveState.currentDelta = delta
                liveState.predictiveLapTime = max(1, bestTime + delta)
            }
            return
        }

        let refTime: TimeInterval
        if nextIdx == 0 {
            refTime = referenceSamples[0].time
        } else {
            let prev = referenceSamples[nextIdx - 1]
            let next = referenceSamples[nextIdx]
            let seg = max(0.01, next.distance - prev.distance)
            let ratio = max(0, min(1, (currentDistance - prev.distance) / seg))
            refTime = prev.time + (next.time - prev.time) * ratio
        }

        let delta = currentElapsed - refTime
        liveState.currentDelta = delta
        liveState.predictiveLapTime = max(1, bestTime + delta)
    }

    private func resetLapPeaks() {
        currentLapMaxSpeed = 0
        currentLapMaxRPM = 0
        currentLapMaxCoolant = nil
        currentLapMaxOil = nil
    }

    private func updateLapPeaks(speedKmh: Double, obd: OBDData) {
        currentLapMaxSpeed = max(currentLapMaxSpeed, speedKmh)
        currentLapMaxRPM = max(currentLapMaxRPM, obd.rpm)
        if let c = obd.coolantTempC {
            currentLapMaxCoolant = max(currentLapMaxCoolant ?? c, c)
        }
        if let o = obd.oilTempC {
            currentLapMaxOil = max(currentLapMaxOil ?? o, o)
        }
    }

    private func updateSessionPeaks(speedKmh: Double, obd: OBDData) {
        guard activeSession != nil else { return }
        activeSession?.maxSpeedKmh = max(activeSession?.maxSpeedKmh ?? 0, speedKmh)
        activeSession?.maxRPM = max(activeSession?.maxRPM ?? 0, obd.rpm)
        if let c = obd.coolantTempC {
            activeSession?.maxCoolantTempC = max(activeSession?.maxCoolantTempC ?? c, c)
        }
        if let o = obd.oilTempC {
            activeSession?.maxOilTempC = max(activeSession?.maxOilTempC ?? o, o)
        }
        if let i = obd.intakeTempC {
            activeSession?.maxIntakeTempC = max(activeSession?.maxIntakeTempC ?? i, i)
        }
    }

    private func startDisplayTimer() {
        displayTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.liveState.isRunning, !self.liveState.isOutLap,
                      let lapStart = self.currentLapStartTimestamp else { return }
                let now = Date().timeIntervalSince1970
                // Keep live stopwatch ticking smoothly at 20 Hz between GPS fixes
                if !self.isSimulatedSession {
                    self.liveState.currentLapTime = max(self.liveState.currentLapTime, now - lapStart)
                }
            }
        }
    }

    private func stopDisplayTimer() {
        displayTimer?.invalidate()
        displayTimer = nil
    }
}
