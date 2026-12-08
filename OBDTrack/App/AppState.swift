import Foundation
import CoreLocation
import Combine

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var tracks: [Track] = []
    @Published var selectedTrack: Track
    @Published var sessions: [TrackSession] = []
    @Published var settings: OBDAlertSettings
    @Published var isCarPlayConnected: Bool = false
    @Published var lastImportMessage: String? = nil

    let obdService = OBDService()
    let locationService = LocationService()
    let lapTimer = LapTimerEngine()
    let simulator = TrackSimulator()
    private let store = PersistenceStore()
    private var cancellables = Set<AnyCancellable>()

    private init() {
        let loadedSettings = store.loadSettings()
        let customTracks = store.loadCustomTracks()
        let allTracks = BuiltInTracks.all + customTracks

        self.settings = loadedSettings
        self.tracks = allTracks
        self.selectedTrack = allTracks.first ?? BuiltInTracks.bugattiLeMans
        self.sessions = store.loadSessions()

        // Default to simulator ready so user can immediately test without hardware
        obdService.connectSimulator()

        wireServices()
    }

    private func wireServices() {
        // Forward nested ObservableObject changes so views observing AppState refresh cleanly
        obdService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        lapTimer.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        locationService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        // Real GPS updates -> LapTimerEngine (when not running in simulator mode)
        locationService.onLocationUpdate = { [weak self] location in
            guard let self else { return }
            if self.lapTimer.liveState.isRunning && self.obdService.connectionType != .simulator {
                let speedKmh = max(0, location.speed * 3.6)
                let heading = location.course >= 0 ? location.course : self.lapTimer.liveState.currentHeading
                self.lapTimer.processTelemetryUpdate(
                    coordinate: location.coordinate,
                    speedKmh: speedKmh,
                    heading: heading,
                    accuracyMeters: location.horizontalAccuracy,
                    timestamp: location.timestamp.timeIntervalSince1970,
                    obd: self.obdService.liveData
                )
            }
        }

        // Simulator ticks -> OBDService + LapTimerEngine
        simulator.onTick = { [weak self] tick in
            guard let self else { return }
            self.obdService.injectSimulatedData(tick.obd)
            self.lapTimer.processTelemetryUpdate(
                coordinate: tick.coordinate,
                speedKmh: tick.speedKmh,
                heading: tick.heading,
                accuracyMeters: 1.2,
                timestamp: tick.timestamp,
                obd: tick.obd
            )
        }
    }

    // MARK: - Session Control

    func toggleSession() {
        if lapTimer.liveState.isRunning {
            stopSession()
        } else {
            startSession()
        }
    }

    func startSession() {
        let useSim = (obdService.connectionType == .simulator)
        let historicalBest = historicalBestLap(for: selectedTrack.id)
        lapTimer.startSession(track: selectedTrack, historicalBestLap: historicalBest, isSimulated: useSim)

        if useSim {
            obdService.connectSimulator()
            simulator.start(track: selectedTrack)
        } else {
            locationService.startUpdating()
        }
    }

    func stopSession() {
        simulator.stop()
        if let completed = lapTimer.stopSession() {
            // Save session if at least 1 lap was completed or session lasted > 15s
            if !completed.laps.isEmpty || completed.duration >= 15.0 {
                sessions.insert(completed, at: 0)
                store.saveSessions(sessions)
            }
        }
    }

    // MARK: - Tracks Management

    func selectTrack(_ track: Track) {
        let wasRunning = lapTimer.liveState.isRunning
        if wasRunning { stopSession() }
        selectedTrack = track
    }

    func autoDetectNearestTrack() -> Track? {
        guard let loc = locationService.lastLocation else {
            locationService.startUpdating()
            return nil
        }
        let nearest = tracks.min(by: {
            $0.distanceToStartMeters(from: loc.coordinate) < $1.distanceToStartMeters(from: loc.coordinate)
        })
        if let nearest {
            selectTrack(nearest)
        }
        return nearest
    }

    func addCustomTrack(_ track: Track) {
        var newTrack = track
        newTrack.isBuiltIn = false
        tracks.append(newTrack)
        selectedTrack = newTrack
        persistCustomTracks()
    }

    func updateTrack(_ updated: Track) {
        guard let idx = tracks.firstIndex(where: { $0.id == updated.id }) else { return }
        tracks[idx] = updated
        if selectedTrack.id == updated.id {
            selectedTrack = updated
        }
        persistCustomTracks()
    }

    func deleteTrack(_ track: Track) {
        guard !track.isBuiltIn else { return }
        tracks.removeAll { $0.id == track.id }
        if selectedTrack.id == track.id {
            selectedTrack = tracks.first ?? BuiltInTracks.bugattiLeMans
        }
        persistCustomTracks()
    }

    func importTrack(from url: URL) throws -> Track {
        let imported = try TrackImporterExporter.importTrack(from: url)
        addCustomTrack(imported)
        lastImportMessage = "Circuit « \(imported.name) » importé (\(imported.points.count) pts)."
        return imported
    }

    private func persistCustomTracks() {
        let custom = tracks.filter { !$0.isBuiltIn }
        store.saveCustomTracks(custom)
    }

    // MARK: - Sessions History

    func historicalBestLap(for trackId: UUID) -> LapRecord? {
        sessions
            .filter { $0.trackId == trackId }
            .compactMap(\.bestLap)
            .min(by: { $0.lapTime < $1.lapTime })
    }

    func sessions(for trackId: UUID?) -> [TrackSession] {
        guard let trackId else { return sessions }
        return sessions.filter { $0.trackId == trackId }
    }

    func deleteSession(_ session: TrackSession) {
        sessions.removeAll { $0.id == session.id }
        store.saveSessions(sessions)
    }

    // MARK: - Settings

    func saveSettings() {
        store.saveSettings(settings)
    }
}
