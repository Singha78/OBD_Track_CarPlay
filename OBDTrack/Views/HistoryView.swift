import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedTrackFilter: UUID? = nil

    private var filteredSessions: [TrackSession] {
        appState.sessions(for: selectedTrackFilter)
    }

    var body: some View {
        NavigationStack {
            Group {
                if appState.sessions.isEmpty {
                    ContentUnavailableView(
                        "Aucune session enregistrée",
                        systemImage: "flag.checkered.2.crossed",
                        description: Text("Lancez une session depuis l'onglet Chrono (en réel ou avec le Simulateur) pour enregistrer vos chronos, deltas et températures OBD-II.")
                    )
                } else {
                    List {
                        // Track filter pills
                        Section {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    filterChip(title: "Tous (\(appState.sessions.count))", trackId: nil)
                                    ForEach(uniqueTracksInHistory, id: \.0) { pair in
                                        filterChip(title: pair.1, trackId: pair.0)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        }

                        // Sessions list
                        Section("Sessions (\(filteredSessions.count))") {
                            ForEach(filteredSessions) { session in
                                NavigationLink(destination: SessionDetailView(session: session)) {
                                    SessionRowView(session: session, useImperial: appState.settings.useImperialUnits)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        appState.deleteSession(session)
                                    } label: {
                                        Label("Supprimer", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Historique")
        }
    }

    private var uniqueTracksInHistory: [(UUID, String)] {
        var seen = Set<UUID>()
        var result: [(UUID, String)] = []
        for s in appState.sessions where !seen.contains(s.trackId) {
            seen.insert(s.trackId)
            result.append((s.trackId, s.trackName))
        }
        return result
    }

    private func filterChip(title: String, trackId: UUID?) -> some View {
        let isSelected = selectedTrackFilter == trackId
        return Button {
            selectedTrackFilter = trackId
        } label: {
            Text(title)
                .font(.caption.bold())
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? TrackTheme.accentRed : TrackTheme.surfaceElevated)
                .foregroundStyle(.white)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct SessionRowView: View {
    let session: TrackSession
    let useImperial: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(session.trackName)
                    .font(.headline)
                if session.isSimulated {
                    Text("SIMU")
                        .font(.system(size: 9, weight: .black))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(TrackTheme.coldBlue.opacity(0.25))
                        .foregroundStyle(TrackTheme.coldBlue)
                        .clipShape(Capsule())
                }
                Spacer()
                Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(TrackTheme.textSecondary)
            }

            HStack(spacing: 14) {
                Label(TrackTheme.formatLapTime(session.bestLap?.lapTime), systemImage: "stopwatch.fill")
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(TrackTheme.bestPurple)

                Label("\(session.laps.count) tours", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))

                Spacer()

                if let maxWater = session.maxCoolantTempC {
                    Text("Eau \(TrackTheme.formatTemp(maxWater, useImperial: useImperial))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(TrackTheme.textSecondary)
                }
                if let maxOil = session.maxOilTempC {
                    Text("Huile \(TrackTheme.formatTemp(maxOil, useImperial: useImperial))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(TrackTheme.textSecondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
