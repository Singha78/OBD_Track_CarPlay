import SwiftUI
import MapKit

struct TrackDetailView: View {
    @EnvironmentObject var appState: AppState
    let track: Track
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var exportURL: URL?
    @State private var showEditCreator = false

    private var bestLap: LapRecord? {
        appState.historicalBestLap(for: track.id)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Satellite Map Preview
                Map(position: $mapPosition) {
                    if track.points.count >= 2 {
                        let loopCoords = track.trackType == .circuit
                            ? track.points.map(\.coordinate) + [track.points[0].coordinate]
                            : track.points.map(\.coordinate)
                        MapPolyline(coordinates: loopCoords)
                            .stroke(TrackTheme.accentRed, lineWidth: 4)
                    }

                    // Start/Finish gate
                    MapPolyline(coordinates: track.startFinishLine.gateCoordinates)
                        .stroke(.white, lineWidth: 5)

                    Annotation("Départ/Arrivée", coordinate: track.startFinishLine.coordinate) {
                        Image(systemName: "flag.checkered.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.white, TrackTheme.accentRed)
                    }

                    // Sector lines
                    ForEach(Array(track.sectorLines.enumerated()), id: \.offset) { idx, sec in
                        MapPolyline(coordinates: sec.gateCoordinates)
                            .stroke(TrackTheme.warningAmber, lineWidth: 4)
                        Annotation("S\(idx + 1)", coordinate: sec.coordinate) {
                            Text("S\(idx + 1)")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(TrackTheme.warningAmber)
                                .foregroundStyle(.black)
                                .clipShape(Capsule())
                        }
                    }
                }
                .mapStyle(.hybrid(elevation: .realistic))
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                // Key Metrics
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    detailTile(title: "LONGUEUR", value: track.lengthKilometersFormatted)
                    detailTile(title: "TYPE", value: track.trackType.rawValue)
                    detailTile(title: "SECTEURS", value: "\(track.sectorLines.count + 1) secteurs")
                    detailTile(title: "MEILLEUR TOUR", value: TrackTheme.formatLapTime(bestLap?.lapTime))
                }

                // Select for driving
                Button {
                    appState.selectTrack(track)
                } label: {
                    HStack {
                        Image(systemName: appState.selectedTrack.id == track.id ? "checkmark.circle.fill" : "flag.checkered")
                        Text(appState.selectedTrack.id == track.id ? "CIRCUIT ACTIF POUR LE CHRONO" : "SÉLECTIONNER CE CIRCUIT")
                            .font(.headline.bold())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(appState.selectedTrack.id == track.id ? TrackTheme.deltaGreen : TrackTheme.accentRed)
                    .foregroundStyle(appState.selectedTrack.id == track.id ? .black : .white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }

                // Export Buttons
                HStack(spacing: 10) {
                    if let gpxURL = try? TrackImporterExporter.exportTrackGPX(track) {
                        ShareLink(item: gpxURL) {
                            Label("Exporter GPX", systemImage: "square.and.arrow.up")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(TrackTheme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }

                    if let jsonURL = try? TrackImporterExporter.exportTrackJSON(track) {
                        ShareLink(item: jsonURL) {
                            Label("Exporter JSON", systemImage: "doc.text")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(TrackTheme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }

                if !track.isBuiltIn {
                    Button {
                        showEditCreator = true
                    } label: {
                        Label("Modifier le tracé / lignes", systemImage: "pencil")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(TrackTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding()
        }
        .background(TrackTheme.background.ignoresSafeArea())
        .navigationTitle(track.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            centerMap()
        }
        .sheet(isPresented: $showEditCreator) {
            TrackCreatorView(editingTrack: track)
                .environmentObject(appState)
        }
    }

    private func centerMap() {
        let region = MKCoordinateRegion(
            center: track.centerCoordinate,
            latitudinalMeters: max(800, track.lengthMeters * 0.45),
            longitudinalMeters: max(800, track.lengthMeters * 0.45)
        )
        mapPosition = .region(region)
    }

    private func detailTile(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.bold())
                .foregroundStyle(TrackTheme.textSecondary)
            Text(value)
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(TrackTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
