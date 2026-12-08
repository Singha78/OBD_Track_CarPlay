import SwiftUI
import UniformTypeIdentifiers

struct TracksView: View {
    @EnvironmentObject var appState: AppState
    @State private var showFileImporter = false
    @State private var showTrackCreator = false
    @State private var alertMessage: String?
    @State private var searchText = ""

    private var filteredTracks: [Track] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return appState.tracks }
        return appState.tracks.filter {
            $0.name.lowercased().contains(q) || $0.country.lowercased().contains(q)
        }
    }

    private var customTracks: [Track] { filteredTracks.filter { !$0.isBuiltIn } }
    private var builtInTracks: [Track] { filteredTracks.filter { $0.isBuiltIn } }

    private var allowedImportTypes: [UTType] {
        var types: [UTType] = [.json, .xml]
        if let gpx = UTType(filenameExtension: "gpx") { types.append(gpx) }
        if let kml = UTType(filenameExtension: "kml") { types.append(kml) }
        return types
    }

    var body: some View {
        NavigationStack {
            List {
                // Quick Actions Section
                Section {
                    HStack(spacing: 10) {
                        Button {
                            showTrackCreator = true
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title2)
                                Text("Créer un circuit")
                                    .font(.caption.bold())
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(TrackTheme.accentRed.opacity(0.18))
                            .foregroundStyle(TrackTheme.accentRed)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)

                        Button {
                            showFileImporter = true
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: "square.and.arrow.down.fill")
                                    .font(.title2)
                                Text("Importer GPX/KML/JSON")
                                    .font(.caption.bold())
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(TrackTheme.coldBlue.opacity(0.18))
                            .foregroundStyle(TrackTheme.coldBlue)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))

                    Button {
                        if let nearest = appState.autoDetectNearestTrack() {
                            alertMessage = "Circuit le plus proche sélectionné : \(nearest.name)."
                        } else {
                            alertMessage = "Signal GPS en cours d'acquisition. Réessayez dans quelques secondes."
                        }
                    } label: {
                        Label("Auto-détecter le circuit le plus proche (GPS)", systemImage: "location.magnifyingglass")
                            .foregroundStyle(TrackTheme.deltaGreen)
                    }
                }

                // Custom / Imported Tracks
                if !customTracks.isEmpty {
                    Section("Mes circuits créés & importés (\(customTracks.count))") {
                        ForEach(customTracks) { track in
                            NavigationLink(destination: TrackDetailView(track: track)) {
                                TrackRowView(
                                    track: track,
                                    isSelected: track.id == appState.selectedTrack.id,
                                    bestLap: appState.historicalBestLap(for: track.id)
                                )
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    appState.deleteTrack(track)
                                } label: {
                                    Label("Supprimer", systemImage: "trash")
                                }
                            }
                        }
                    }
                }

                // Built-in Tracks
                Section("Circuits pré-chargés (\(builtInTracks.count))") {
                    ForEach(builtInTracks) { track in
                        NavigationLink(destination: TrackDetailView(track: track)) {
                            TrackRowView(
                                track: track,
                                isSelected: track.id == appState.selectedTrack.id,
                                bestLap: appState.historicalBestLap(for: track.id)
                            )
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Rechercher un circuit")
            .navigationTitle("Circuits")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showTrackCreator = true
                        } label: {
                            Label("Créer un circuit de toute pièce", systemImage: "pencil.and.outline")
                        }
                        Button {
                            showFileImporter = true
                        } label: {
                            Label("Importer (.gpx, .kml, .json)", systemImage: "folder")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: allowedImportTypes,
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    do {
                        let track = try appState.importTrack(from: url)
                        alertMessage = "Circuit « \(track.name) » importé avec succès (\(track.lengthKilometersFormatted))."
                    } catch {
                        alertMessage = error.localizedDescription
                    }
                case .failure(let error):
                    alertMessage = error.localizedDescription
                }
            }
            .sheet(isPresented: $showTrackCreator) {
                TrackCreatorView()
                    .environmentObject(appState)
            }
            .alert("Circuits", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }
}

private struct TrackRowView: View {
    let track: Track
    let isSelected: Bool
    let bestLap: LapRecord?

    var body: some View {
        HStack(spacing: 12) {
            TrackMiniMapView(track: track, lineWidth: 2.0)
                .frame(width: 58, height: 48)
                .background(TrackTheme.background)
                .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(track.name)
                        .font(.headline)
                        .lineLimit(1)
                    if isSelected {
                        Text("ACTIF")
                            .font(.system(size: 9, weight: .black))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(TrackTheme.deltaGreen)
                            .foregroundStyle(.black)
                            .clipShape(Capsule())
                    }
                }
                Text("\(track.country) • \(track.lengthKilometersFormatted) • \(track.sectorLines.count + 1) secteurs")
                    .font(.caption)
                    .foregroundStyle(TrackTheme.textSecondary)

                if let bestLap {
                    Text("Record : \(TrackTheme.formatLapTime(bestLap.lapTime))")
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(TrackTheme.bestPurple)
                }
            }
        }
        .padding(.vertical, 3)
    }
}
