import Foundation

struct TelemetrySample: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var timestamp: TimeInterval // Seconds since session start
    var lapElapsed: TimeInterval // Seconds since current lap start
    var distanceMeters: Double // Cumulative distance in current lap
    var latitude: Double
    var longitude: Double
    var speedKmh: Double
    var rpm: Double
    var throttlePercent: Double
    var coolantTempC: Double?
    var oilTempC: Double?
    var intakeTempC: Double?
    var boostBar: Double?
}

struct LapRecord: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var lapNumber: Int
    var lapTime: TimeInterval
    var sectorTimes: [TimeInterval] // e.g. [S1, S2, S3]
    var maxSpeedKmh: Double
    var maxRPM: Double
    var maxCoolantTempC: Double?
    var maxOilTempC: Double?
    var completedAt: Date
    var samples: [TelemetrySample]
}

struct TrackSession: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var trackId: UUID
    var trackName: String
    var startedAt: Date
    var endedAt: Date?
    var isSimulated: Bool = false
    var laps: [LapRecord] = []
    var maxSpeedKmh: Double = 0
    var maxRPM: Double = 0
    var maxCoolantTempC: Double? = nil
    var maxOilTempC: Double? = nil
    var maxIntakeTempC: Double? = nil

    var bestLap: LapRecord? {
        laps.min(by: { $0.lapTime < $1.lapTime })
    }

    /// Theoretical best lap calculated from the sum of best individual sector times across the session.
    var theoreticalBestLapTime: TimeInterval? {
        guard !laps.isEmpty else { return nil }
        let sectorCount = laps.map(\.sectorTimes.count).max() ?? 0
        guard sectorCount > 0 else { return bestLap?.lapTime }

        var sum: TimeInterval = 0
        for idx in 0..<sectorCount {
            let bestSector = laps.compactMap { lap -> TimeInterval? in
                guard idx < lap.sectorTimes.count, lap.sectorTimes[idx] > 0 else { return nil }
                return lap.sectorTimes[idx]
            }.min()
            guard let bestSector else { return bestLap?.lapTime }
            sum += bestSector
        }
        return sum
    }

    var duration: TimeInterval {
        (endedAt ?? Date()).timeIntervalSince(startedAt)
    }
}

struct LiveTimingState: Equatable {
    var isRunning: Bool = false
    var isOutLap: Bool = true
    var currentLapNumber: Int = 0
    var currentLapTime: TimeInterval = 0
    var lastLapTime: TimeInterval? = nil
    var bestLapTime: TimeInterval? = nil
    var currentDelta: TimeInterval? = nil // Negative = faster (green), Positive = slower (red)
    var predictiveLapTime: TimeInterval? = nil
    var currentSectorIndex: Int = 0 // 0 = S1, 1 = S2, 2 = S3
    var lastCompletedSectorTime: TimeInterval? = nil
    var lastCompletedSectorDelta: TimeInterval? = nil
    var currentLapDistanceMeters: Double = 0
    var currentLatitude: Double? = nil
    var currentLongitude: Double? = nil
    var currentHeading: Double = 0
    var gpsSpeedKmh: Double = 0
    var gpsAccuracyMeters: Double = 0
    var completedLapsCount: Int = 0
}
