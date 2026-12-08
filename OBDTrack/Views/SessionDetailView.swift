import SwiftUI
import Charts

struct SessionDetailView: View {
    @EnvironmentObject var appState: AppState
    let session: TrackSession
    @State private var selectedLapId: UUID?

    private var activeLap: LapRecord? {
        if let id = selectedLapId, let found = session.laps.first(where: { $0.id == id }) {
            return found
        }
        return session.bestLap ?? session.laps.first
    }

    private var matchingTrack: Track? {
        appState.tracks.first(where: { $0.id == session.trackId })
    }

    private var useImperial: Bool { appState.settings.useImperialUnits }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                summaryGrid

                if let track = matchingTrack {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("TRACE & VITESSE (\(activeLap.map { "TOUR \($0.lapNumber)" } ?? "CIRCUIT"))")
                                .font(.caption.bold())
                                .foregroundStyle(TrackTheme.textSecondary)
                            Spacer()
                            Text("Rouge = lent • Vert = rapide")
                                .font(.caption2)
                                .foregroundStyle(TrackTheme.textSecondary)
                        }
                        TrackMiniMapView(
                            track: track,
                            heatmapSamples: activeLap?.samples,
                            lineWidth: 3.5
                        )
                        .frame(height: 190)
                        .background(TrackTheme.background)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .padding(14)
                    .background(TrackTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }

                if !session.laps.isEmpty {
                    lapTimesChartCard
                }

                if let lap = activeLap, lap.samples.count >= 2 {
                    speedAndThermalChartCard(lap: lap)
                }

                lapsTableCard

                if let csvURL = try? TrackImporterExporter.exportSessionCSV(session) {
                    ShareLink(item: csvURL) {
                        Label("Exporter la télémétrie complète (CSV)", systemImage: "square.and.arrow.up")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(TrackTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
            .padding()
        }
        .background(TrackTheme.background.ignoresSafeArea())
        .navigationTitle(session.trackName)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var summaryGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            summaryCard(title: "MEILLEUR", value: TrackTheme.formatLapTime(session.bestLap?.lapTime), accent: TrackTheme.bestPurple)
            summaryCard(title: "IDÉAL THÉO.", value: TrackTheme.formatLapTime(session.theoreticalBestLapTime), accent: TrackTheme.deltaGreen)
            summaryCard(title: "TOURS", value: "\(session.laps.count)", accent: .white)
            summaryCard(title: "V. MAX", value: "\(TrackTheme.formatSpeed(session.maxSpeedKmh, useImperial: useImperial)) \(TrackTheme.speedUnit(useImperial: useImperial))", accent: .white)
            summaryCard(title: "EAU MAX", value: TrackTheme.formatTemp(session.maxCoolantTempC, useImperial: useImperial), accent: TrackTheme.coolantColor(session.maxCoolantTempC, settings: appState.settings))
            summaryCard(title: "HUILE MAX", value: TrackTheme.formatTemp(session.maxOilTempC, useImperial: useImperial), accent: TrackTheme.oilColor(session.maxOilTempC, settings: appState.settings))
        }
    }

    private var lapTimesChartCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ÉVOLUTION DES CHRONOS AU TOUR")
                .font(.caption.bold())
                .foregroundStyle(TrackTheme.textSecondary)

            Chart(session.laps) { lap in
                let isBest = (lap.id == session.bestLap?.id)
                BarMark(
                    x: .value("Tour", "T\(lap.lapNumber)"),
                    y: .value("Temps (s)", lap.lapTime)
                )
                .foregroundStyle(isBest ? TrackTheme.bestPurple : TrackTheme.accentRed)
                .cornerRadius(4)
            }
            .frame(height: 165)
            .chartYScale(domain: .automatic(includesZero: false))
        }
        .padding(14)
        .background(TrackTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func speedAndThermalChartCard(lap: LapRecord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("VITESSE SUR LE TOUR \(lap.lapNumber)")
                .font(.caption.bold())
                .foregroundStyle(TrackTheme.textSecondary)

            Chart(lap.samples) { sample in
                LineMark(
                    x: .value("Distance (m)", sample.distanceMeters),
                    y: .value("Vitesse", useImperial ? sample.speedKmh * 0.621371 : sample.speedKmh)
                )
                .foregroundStyle(TrackTheme.deltaGreen)
                .interpolationMethod(.catmullRom)
            }
            .frame(height: 140)

            let hasTemps = lap.samples.contains(where: { $0.coolantTempC != nil || $0.oilTempC != nil })
            if hasTemps {
                Text("TEMPÉRATURES EAU & HUILE (TOUR \(lap.lapNumber))")
                    .font(.caption.bold())
                    .foregroundStyle(TrackTheme.textSecondary)

                Chart {
                    ForEach(lap.samples) { sample in
                        if let water = sample.coolantTempC {
                            LineMark(
                                x: .value("Distance", sample.distanceMeters),
                                y: .value("Temp °C", water)
                            )
                            .foregroundStyle(by: .value("Capteur", "Eau"))
                        }
                        if let oil = sample.oilTempC {
                            LineMark(
                                x: .value("Distance", sample.distanceMeters),
                                y: .value("Temp °C", oil)
                            )
                            .foregroundStyle(by: .value("Capteur", "Huile"))
                        }
                    }
                }
                .chartForegroundStyleScale([
                    "Eau": TrackTheme.coldBlue,
                    "Huile": TrackTheme.warningAmber
                ])
                .frame(height: 140)
            }
        }
        .padding(14)
        .background(TrackTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var lapsTableCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("TOURS DE LA SESSION (TOUCHEZ POUR INSPECTER)")
                .font(.caption.bold())
                .foregroundStyle(TrackTheme.textSecondary)

            if session.laps.isEmpty {
                Text("Aucun tour complet enregistré dans cette session.")
                    .font(.caption)
                    .foregroundStyle(TrackTheme.textSecondary)
            } else {
                let bestTime = session.bestLap?.lapTime ?? 0
                ForEach(session.laps) { lap in
                    let isBest = (lap.id == session.bestLap?.id)
                    let isSelected = (lap.id == activeLap?.id)
                    let diff = lap.lapTime - bestTime

                    Button {
                        selectedLapId = lap.id
                    } label: {
                        VStack(spacing: 6) {
                            HStack {
                                Text("T\(lap.lapNumber)")
                                    .font(.subheadline.bold().monospaced())
                                    .frame(width: 34, alignment: .leading)

                                Text(TrackTheme.formatLapTime(lap.lapTime))
                                    .font(.headline.bold().monospacedDigit())
                                    .foregroundStyle(isBest ? TrackTheme.bestPurple : .white)

                                if !isBest {
                                    Text(TrackTheme.formatDelta(diff))
                                        .font(.caption.bold().monospacedDigit())
                                        .foregroundStyle(TrackTheme.deltaRed)
                                } else {
                                    Text("BEST")
                                        .font(.system(size: 9, weight: .black))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(TrackTheme.bestPurple)
                                        .foregroundStyle(.white)
                                        .clipShape(Capsule())
                                }

                                Spacer()

                                Text("\(TrackTheme.formatSpeed(lap.maxSpeedKmh, useImperial: useImperial)) \(TrackTheme.speedUnit(useImperial: useImperial))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(TrackTheme.textSecondary)
                            }

                            if !lap.sectorTimes.isEmpty {
                                HStack(spacing: 10) {
                                    ForEach(Array(lap.sectorTimes.enumerated()), id: \.offset) { idx, sec in
                                        Text("S\(idx + 1): \(TrackTheme.formatSectorTime(sec))s")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(TrackTheme.textSecondary)
                                    }
                                    Spacer()
                                }
                            }
                        }
                        .padding(10)
                        .background(isSelected ? TrackTheme.surfaceElevated : TrackTheme.background.opacity(0.5))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(isSelected ? TrackTheme.accentRed : Color.clear, lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(TrackTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func summaryCard(title: String, value: String, accent: Color) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(TrackTheme.textSecondary)
            Text(value)
                .font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(accent)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background(TrackTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
