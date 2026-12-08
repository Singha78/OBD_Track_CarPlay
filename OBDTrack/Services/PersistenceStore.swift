import Foundation

final class PersistenceStore {
    private let baseDirectory: URL
    private let tracksURL: URL
    private let sessionsURL: URL
    private let settingsURL: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        baseDirectory = appSupport.appendingPathComponent("OBDTrack", isDirectory: true)
        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)

        tracksURL = baseDirectory.appendingPathComponent("custom_tracks.json")
        sessionsURL = baseDirectory.appendingPathComponent("sessions_history.json")
        settingsURL = baseDirectory.appendingPathComponent("alert_settings.json")
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    func loadCustomTracks() -> [Track] {
        guard let data = try? Data(contentsOf: tracksURL),
              let tracks = try? makeDecoder().decode([Track].self, from: data) else {
            return []
        }
        return tracks
    }

    func saveCustomTracks(_ tracks: [Track]) {
        guard let data = try? makeEncoder().encode(tracks) else { return }
        try? data.write(to: tracksURL, options: .atomic)
    }

    func loadSessions() -> [TrackSession] {
        guard let data = try? Data(contentsOf: sessionsURL),
              let sessions = try? makeDecoder().decode([TrackSession].self, from: data) else {
            return []
        }
        return sessions.sorted(by: { $0.startedAt > $1.startedAt })
    }

    func saveSessions(_ sessions: [TrackSession]) {
        guard let data = try? makeEncoder().encode(sessions) else { return }
        try? data.write(to: sessionsURL, options: .atomic)
    }

    func loadSettings() -> OBDAlertSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let settings = try? makeDecoder().decode(OBDAlertSettings.self, from: data) else {
            return OBDAlertSettings()
        }
        return settings
    }

    func saveSettings(_ settings: OBDAlertSettings) {
        guard let data = try? makeEncoder().encode(settings) else { return }
        try? data.write(to: settingsURL, options: .atomic)
    }
}
