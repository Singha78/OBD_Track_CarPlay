import SwiftUI
import MapKit

/// Full-featured studio to create a track from scratch:
/// 1) Interactive satellite map drawing (tap waypoints, place Start/Finish gate & auto sectors)
/// 2) Live GPS reconnaissance lap recording while driving
struct TrackCreatorView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    enum CreationMode: String, CaseIterable, Identifiable {
        case mapDraw = "Tracer sur carte"
        case gpsRecord = "Enregistrer en roulant"
        var id: String { rawValue }
    }

    let editingTrack: Track?

    @State private var mode: CreationMode = .mapDraw
    @State private var trackName: String = ""
    @State private var country: String = "France"
    @State private var trackType: TrackType = .circuit
    @State private var points: [TrackPoint] = []
    @State private var startPointIndex: Int = 0
    @State private var gateWidthMeters: Double = 24.0
    @State private var useSatelliteMap: Bool = true
    @State private var searchQuery: String = ""
    @State private var isSearching = false
    @State private var mapPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 46.86415, longitude: 3.16360),
            latitudinalMeters: 1500,
            longitudinalMeters: 1500
        )
    )

    init(editingTrack: Track? = nil) {
        self.editingTrack = editingTrack
    }

    private var activePoints: [TrackPoint] {
        mode == .gpsRecord && appState.locationService.isRecordingTrack
            ? appState.locationService.recordedPoints
            : points
    }

    private var computedLengthMeters: Double {
        guard activePoints.count >= 2 else { return 0 }
        var total: Double = 0
        for i in 0..<(activePoints.count - 1) {
            total += TrackGeometry.distanceMeters(from: activePoints[i].coordinate, to: activePoints[i + 1].coordinate)
        }
        if trackType == .circuit, let first = activePoints.first, let last = activePoints.last {
            total += TrackGeometry.distanceMeters(from: last.coordinate, to: first.coordinate)
        }
        return total
    }

    private var previewStartLine: TrackLine? {
        guard activePoints.count >= 2 else { return nil }
        let idx = min(startPointIndex, activePoints.count - 1)
        let nextIdx = (idx + 1) % activePoints.count
        let heading = TrackGeometry.bearingDegrees(from: activePoints[idx].coordinate, to: activePoints[nextIdx].coordinate)
        return TrackLine(
            latitude: activePoints[idx].latitude,
            longitude: activePoints[idx].longitude,
            headingDegrees: heading,
            widthMeters: gateWidthMeters
        )
    }

    private var previewSectors: [TrackLine] {
        guard activePoints.count >= 4 else { return [] }
        let rotated = rotatedPointsFromStart(activePoints)
        return TrackGeometry.generateSectorLines(
            for: rotated,
            closedLoop: trackType == .circuit,
            fractions: [1.0 / 3.0, 2.0 / 3.0],
            widthMeters: gateWidthMeters
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Mode Picker
                Picker("Mode de création", selection: $mode) {
                    ForEach(CreationMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                if mode == .mapDraw {
                    // Location Search Bar
                    HStack(spacing: 8) {
                        TextField("Chercher un circuit ou lieu (ex. Circuit Carole...)", text: $searchQuery)
                            .textFieldStyle(.roundedBorder)
                            .submitLabel(.search)
                            .onSubmit { searchLocation() }

                        Button {
                            searchLocation()
                        } label: {
                            Image(systemName: isSearching ? "hourglass" : "magnifyingglass")
                                .padding(8)
                                .background(TrackTheme.surfaceElevated)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }

                        Button {
                            centerOnUserLocation()
                        } label: {
                            Image(systemName: "location.fill")
                                .padding(8)
                                .background(TrackTheme.surfaceElevated)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                }

                // Interactive Map Canvas
                ZStack(alignment: .topTrailing) {
                    MapReader { proxy in
                        Map(position: $mapPosition) {
                            if activePoints.count >= 2 {
                                let coords = trackType == .circuit
                                    ? activePoints.map(\.coordinate) + [activePoints[0].coordinate]
                                    : activePoints.map(\.coordinate)
                                MapPolyline(coordinates: coords)
                                    .stroke(TrackTheme.accentRed, lineWidth: 4)
                            }

                            // Waypoint dots in draw mode
                            if mode == .mapDraw {
                                ForEach(Array(activePoints.enumerated()), id: \.element.id) { idx, pt in
                                    Annotation("", coordinate: pt.coordinate) {
                                        Circle()
                                            .fill(idx == startPointIndex ? TrackTheme.deltaGreen : Color.white)
                                            .frame(width: idx == startPointIndex ? 14 : 9, height: idx == startPointIndex ? 14 : 9)
                                            .overlay(Circle().stroke(.black, lineWidth: 1.5))
                                    }
                                }
                            }

                            // Start/Finish gate preview
                            if let sf = previewStartLine {
                                MapPolyline(coordinates: sf.gateCoordinates)
                                    .stroke(.white, lineWidth: 5)
                            }

                            // Sector gate previews
                            ForEach(Array(previewSectors.enumerated()), id: \.offset) { _, sec in
                                MapPolyline(coordinates: sec.gateCoordinates)
                                    .stroke(TrackTheme.warningAmber, lineWidth: 3.5)
                            }

                            UserAnnotation()
                        }
                        .mapStyle(useSatelliteMap ? .hybrid(elevation: .flat) : .standard)
                        .onTapGesture { screenPoint in
                            guard mode == .mapDraw else { return }
                            if let coord = proxy.convert(screenPoint, from: .local) {
                                points.append(TrackPoint(latitude: coord.latitude, longitude: coord.longitude))
                            }
                        }
                    }

                    // Overlay Map Type Toggle + Live Stats Pill
                    VStack(alignment: .trailing, spacing: 6) {
                        Button {
                            useSatelliteMap.toggle()
                        } label: {
                            Image(systemName: useSatelliteMap ? "globe.europe.africa.fill" : "map")
                                .padding(8)
                                .background(.ultraThinMaterial)
                                .clipShape(Circle())
                        }

                        Text("\(activePoints.count) pts • \(String(format: "%.2f km", computedLengthMeters / 1000.0))")
                            .font(.caption2.bold().monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                    }
                    .padding(10)
                }
                .frame(minHeight: 250, maxHeight: 340)

                // Controls & Metadata Form
                Form {
                    if mode == .mapDraw {
                        Section("Outils de tracé (touchez la carte pour poser des points)") {
                            HStack(spacing: 10) {
                                Button {
                                    if !points.isEmpty {
                                        points.removeLast()
                                        startPointIndex = min(startPointIndex, max(0, points.count - 1))
                                    }
                                } label: {
                                    Label("Annuler", systemImage: "arrow.uturn.backward")
                                }
                                .buttonStyle(.bordered)
                                .disabled(points.isEmpty)

                                Button {
                                    points.reverse()
                                    startPointIndex = 0
                                } label: {
                                    Label("Inverser sens", systemImage: "arrow.left.arrow.right")
                                }
                                .buttonStyle(.bordered)
                                .disabled(points.count < 2)

                                Button(role: .destructive) {
                                    points.removeAll()
                                    startPointIndex = 0
                                } label: {
                                    Label("Vider", systemImage: "trash")
                                }
                                .buttonStyle(.bordered)
                                .disabled(points.isEmpty)
                            }

                            if points.count >= 2 {
                                Stepper("Ligne Départ/Arrivée : Point #\(startPointIndex + 1)",
                                        value: $startPointIndex, in: 0...(points.count - 1))
                            }
                        }
                    } else {
                        Section("Enregistrement GPS en roulant") {
                            let isRec = appState.locationService.isRecordingTrack
                            Button {
                                if isRec {
                                    points = appState.locationService.stopTrackRecording()
                                    startPointIndex = 0
                                } else {
                                    appState.locationService.startTrackRecording()
                                }
                            } label: {
                                HStack {
                                    Image(systemName: isRec ? "stop.circle.fill" : "record.circle.fill")
                                    Text(isRec ? "ARRÊTER L'ENREGISTREMENT" : "DÉMARRER LE TOUR DE RECONNAISSANCE")
                                        .font(.subheadline.bold())
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .foregroundStyle(isRec ? TrackTheme.accentRed : TrackTheme.deltaGreen)
                            }
                            Text("Effectuez un tour complet du circuit : l'application enregistre automatiquement la trace GPS et génère la ligne Départ/Arrivée et les 3 secteurs.")
                                .font(.caption)
                                .foregroundStyle(TrackTheme.textSecondary)
                        }
                    }

                    Section("Informations du circuit") {
                        TextField("Nom du circuit (ex. Circuit Carole)", text: $trackName)
                        TextField("Pays / Région", text: $country)
                        Picker("Type de tracé", selection: $trackType) {
                            ForEach(TrackType.allCases) { t in
                                Text(t.rawValue).tag(t)
                            }
                        }
                        HStack {
                            Text("Largeur ligne : \(Int(gateWidthMeters)) m")
                            Slider(value: $gateWidthMeters, in: 12...45, step: 2)
                        }
                    }
                }
            }
            .navigationTitle(editingTrack == nil ? "Créer un circuit" : "Modifier le circuit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") {
                        if appState.locationService.isRecordingTrack {
                            _ = appState.locationService.stopTrackRecording()
                        }
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        saveTrack()
                    }
                    .bold()
                    .disabled(!canSave)
                }
            }
            .onAppear {
                loadInitialState()
            }
        }
    }

    private var canSave: Bool {
        !trackName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && activePoints.count >= 3
    }

    private func loadInitialState() {
        if let existing = editingTrack {
            trackName = existing.name
            country = existing.country
            trackType = existing.trackType
            points = existing.points
            gateWidthMeters = existing.startFinishLine.widthMeters
            let region = MKCoordinateRegion(
                center: existing.centerCoordinate,
                latitudinalMeters: max(900, existing.lengthMeters * 0.45),
                longitudinalMeters: max(900, existing.lengthMeters * 0.45)
            )
            mapPosition = .region(region)
        } else if let loc = appState.locationService.lastLocation {
            mapPosition = .region(MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: 1200, longitudinalMeters: 1200))
        }
    }

    private func rotatedPointsFromStart(_ source: [TrackPoint]) -> [TrackPoint] {
        guard !source.isEmpty else { return [] }
        let idx = min(startPointIndex, source.count - 1)
        if idx == 0 || trackType == .pointToPoint { return source }
        return Array(source[idx...]) + Array(source[..<idx])
    }

    private func saveTrack() {
        if appState.locationService.isRecordingTrack {
            points = appState.locationService.stopTrackRecording()
        }
        let ordered = rotatedPointsFromStart(activePoints)
        guard ordered.count >= 3 else { return }

        var built = Track.makeFromPoints(
            name: trackName.trimmingCharacters(in: .whitespacesAndNewlines),
            country: country.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Perso" : country,
            trackType: trackType,
            points: ordered,
            gateWidthMeters: gateWidthMeters,
            isBuiltIn: false
        )

        if let existing = editingTrack {
            built.id = existing.id
            built.createdAt = existing.createdAt
            appState.updateTrack(built)
        } else {
            appState.addCustomTrack(built)
        }
        dismiss()
    }

    private func searchLocation() {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        isSearching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        let search = MKLocalSearch(request: request)
        search.start { response, _ in
            isSearching = false
            if let item = response?.mapItems.first {
                let coord = item.placemark.coordinate
                withAnimation {
                    mapPosition = .region(MKCoordinateRegion(
                        center: coord,
                        latitudinalMeters: 1400,
                        longitudinalMeters: 1400
                    ))
                }
            }
        }
    }

    private func centerOnUserLocation() {
        appState.locationService.startUpdating()
        if let loc = appState.locationService.lastLocation {
            withAnimation {
                mapPosition = .region(MKCoordinateRegion(
                    center: loc.coordinate,
                    latitudinalMeters: 1000,
                    longitudinalMeters: 1000
                ))
            }
        }
    }
}
