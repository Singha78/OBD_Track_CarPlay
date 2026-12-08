import SwiftUI

struct ChronoDashboardView: View {
    @EnvironmentObject var appState: AppState
    @State private var showTrackPicker = false
    @State private var showCarPlayPreview = false

    private var timing: LiveTimingState { appState.lapTimer.liveState }
    private var obd: OBDData { appState.obdService.liveData }
    private var settings: OBDAlertSettings { appState.settings }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > geo.size.height {
                // Full-screen landscape cockpit mode (ideal for phone mount or CarBridge)
                ZStack(alignment: .topTrailing) {
                    CarPlayTelemetryView(appState: appState)
                    HStack(spacing: 10) {
                        Button {
                            showTrackPicker = true
                        } label: {
                            Label("Circuit", systemImage: "map.fill")
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(TrackTheme.surfaceElevated)
                                .clipShape(Capsule())
                        }
                        Button {
                            appState.toggleSession()
                        } label: {
                            Label(timing.isRunning ? "STOP" : "DÉPART", systemImage: timing.isRunning ? "stop.fill" : "play.fill")
                                .font(.caption.bold())
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(timing.isRunning ? TrackTheme.accentRed : TrackTheme.deltaGreen)
                                .foregroundStyle(.black)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.top, 8)
                    .padding(.trailing, 14)
                }
            } else {
                portraitDashboard
            }
        }
        .sheet(isPresented: $showTrackPicker) {
            TrackQuickPickerSheet()
                .environmentObject(appState)
        }
        .fullScreenCover(isPresented: $showCarPlayPreview) {
            ZStack(alignment: .topTrailing) {
                CarPlayTelemetryView(appState: appState)
                HStack(spacing: 10) {
                    Button {
                        appState.toggleSession()
                    } label: {
                        Text(timing.isRunning ? "STOP" : "DÉPART")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(timing.isRunning ? TrackTheme.accentRed : TrackTheme.deltaGreen)
                            .foregroundStyle(.black)
                            .clipShape(Capsule())
                    }
                    Button {
                        showCarPlayPreview = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding()
            }
        }
    }

    private var portraitDashboard: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    statusHeader
                    trackHeaderCard
                    chronoHeroCard
                    miniMapAndSpeedRow
                    obdSummaryCard
                    actionButtons
                }
                .padding()
            }
            .background(TrackTheme.background.ignoresSafeArea())
            .navigationTitle("OBD Track")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if appState.isCarPlayConnected {
                        Label("CarPlay", systemImage: "car.fill")
                            .font(.caption.bold())
                            .foregroundStyle(TrackTheme.deltaGreen)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showCarPlayPreview = true
                    } label: {
                        Image(systemName: "rectangle.inset.filled.and.person.filled")
                    }
                    .accessibilityLabel("Aperçu HUD CarPlay")
                }
            }
        }
    }

    private var statusHeader: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(appState.obdService.status.isConnected ? TrackTheme.deltaGreen : TrackTheme.warningAmber)
                    .frame(width: 8, height: 8)
                Text(appState.obdService.status.label)
                    .font(.caption.bold())
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(TrackTheme.surface)
            .clipShape(Capsule())

            Spacer()

            HStack(spacing: 5) {
                Image(systemName: "location.fill")
                    .font(.caption2)
                    .foregroundStyle(timing.gpsAccuracyMeters > 0 ? TrackTheme.deltaGreen : TrackTheme.textSecondary)
                Text(appState.obdService.connectionType == .simulator
                     ? "GPS SIMU"
                     : (timing.gpsAccuracyMeters > 0 ? String(format: "±%.0fm", timing.gpsAccuracyMeters) : "GPS"))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(TrackTheme.textSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(TrackTheme.surface)
            .clipShape(Capsule())
        }
    }

    private var trackHeaderCard: some View {
        Button {
            showTrackPicker = true
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("CIRCUIT SÉLECTIONNÉ")
                        .font(.caption2.bold())
                        .foregroundStyle(TrackTheme.textSecondary)
                    Text(appState.selectedTrack.name)
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("\(appState.selectedTrack.country) • \(appState.selectedTrack.lengthKilometersFormatted) • \(appState.selectedTrack.trackType.rawValue)")
                        .font(.caption)
                        .foregroundStyle(TrackTheme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(TrackTheme.textSecondary)
            }
            .padding(14)
            .background(TrackTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(TrackTheme.border, lineWidth: 1))
        }
    }

    private var chronoHeroCard: some View {
        VStack(spacing: 12) {
            HStack {
                Text(timing.isRunning ? (timing.isOutLap ? "TOUR DE SORTIE" : "TOUR \(timing.currentLapNumber)") : "CHRONO PRÊT")
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(timing.isRunning ? TrackTheme.accentRed.opacity(0.25) : TrackTheme.surfaceElevated)
                    .foregroundStyle(timing.isRunning ? TrackTheme.accentRed : .white)
                    .clipShape(Capsule())

                Spacer()

                Text("SECTEUR S\(timing.currentSectorIndex + 1)")
                    .font(.caption.bold().monospaced())
                    .foregroundStyle(TrackTheme.warningAmber)
            }

            Text(timing.isRunning && timing.isOutLap
                 ? "FRANCHIR LA LIGNE"
                 : TrackTheme.formatLapTime(timing.currentLapTime))
                .font(.system(size: timing.isRunning && timing.isOutLap ? 28 : 48, weight: .black, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white)
                .minimumScaleFactor(0.6)
                .lineLimit(1)

            DeltaBarCard(delta: timing.currentDelta)

            HStack(spacing: 10) {
                MetricSubCard(title: "MEILLEUR", value: TrackTheme.formatLapTime(timing.bestLapTime), color: TrackTheme.bestPurple)
                MetricSubCard(title: "DERNIER", value: TrackTheme.formatLapTime(timing.lastLapTime), color: .white)
                MetricSubCard(title: "PRÉDICTIF", value: TrackTheme.formatLapTime(timing.predictiveLapTime), color: TrackTheme.deltaColor(timing.currentDelta))
            }

            if let secTime = timing.lastCompletedSectorTime {
                HStack {
                    Text("Dernier secteur :")
                        .font(.caption)
                        .foregroundStyle(TrackTheme.textSecondary)
                    Text(TrackTheme.formatSectorTime(secTime) + " s")
                        .font(.caption.bold().monospacedDigit())
                    if let secDelta = timing.lastCompletedSectorDelta {
                        Text("(\(TrackTheme.formatDelta(secDelta)) s)")
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(TrackTheme.deltaColor(secDelta))
                    }
                    Spacer()
                    Text("\(timing.completedLapsCount) tour(s)")
                        .font(.caption)
                        .foregroundStyle(TrackTheme.textSecondary)
                }
            }
        }
        .padding(16)
        .background(TrackTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(TrackTheme.border, lineWidth: 1))
    }

    private var miniMapAndSpeedRow: some View {
        HStack(spacing: 12) {
            TrackMiniMapView(
                track: appState.selectedTrack,
                carLatitude: timing.currentLatitude,
                carLongitude: timing.currentLongitude,
                lineWidth: 3.0
            )
            .frame(height: 130)
            .frame(maxWidth: .infinity)
            .background(TrackTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(TrackTheme.border, lineWidth: 1))

            VStack(spacing: 8) {
                Text("VITESSE")
                    .font(.caption2.bold())
                    .foregroundStyle(TrackTheme.textSecondary)
                Text(TrackTheme.formatSpeed(max(timing.gpsSpeedKmh, obd.speedKmh), useImperial: settings.useImperialUnits))
                    .font(.system(size: 40, weight: .black, design: .monospaced))
                    .monospacedDigit()
                Text(TrackTheme.speedUnit(useImperial: settings.useImperialUnits))
                    .font(.caption.bold())
                    .foregroundStyle(TrackTheme.textSecondary)
            }
            .frame(width: 124, height: 130)
            .background(TrackTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(TrackTheme.border, lineWidth: 1))
        }
    }

    private var obdSummaryCard: some View {
        VStack(spacing: 10) {
            HStack {
                Text("TÉLÉMÉTRIE OBD-II")
                    .font(.caption.bold())
                    .foregroundStyle(TrackTheme.textSecondary)
                Spacer()
                Text(String(format: "%.0f RPM", obd.rpm))
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(obd.rpm >= settings.shiftLightRPM ? TrackTheme.accentRed : .white)
            }

            RPMShiftBar(rpm: obd.rpm, shiftRPM: settings.shiftLightRPM, redlineRPM: settings.redlineRPM)
                .frame(height: 10)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                OBDQuickCell(
                    label: "TEMP. EAU",
                    value: TrackTheme.formatTemp(obd.coolantTempC, useImperial: settings.useImperialUnits),
                    color: TrackTheme.coolantColor(obd.coolantTempC, settings: settings)
                )
                OBDQuickCell(
                    label: "TEMP. HUILE",
                    value: TrackTheme.formatTemp(obd.oilTempC, useImperial: settings.useImperialUnits),
                    color: TrackTheme.oilColor(obd.oilTempC, settings: settings)
                )
                OBDQuickCell(
                    label: "ADMISSION",
                    value: TrackTheme.formatTemp(obd.intakeTempC, useImperial: settings.useImperialUnits),
                    color: TrackTheme.intakeColor(obd.intakeTempC, settings: settings)
                )
                OBDQuickCell(
                    label: "BOOST",
                    value: obd.boostBar.map { String(format: "%+.2f b", $0) } ?? "--",
                    color: (obd.boostBar ?? 0) > 0.8 ? TrackTheme.deltaGreen : .white
                )
                OBDQuickCell(
                    label: "GAZ",
                    value: String(format: "%.0f%%", obd.throttlePercent),
                    color: .white
                )
                OBDQuickCell(
                    label: "BATTERIE",
                    value: obd.batteryVoltage.map { String(format: "%.1f V", $0) } ?? "--",
                    color: .white
                )
            }
        }
        .padding(14)
        .background(TrackTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(TrackTheme.border, lineWidth: 1))
    }

    private var actionButtons: some View {
        HStack(spacing: 12) {
            Button {
                appState.toggleSession()
            } label: {
                HStack {
                    Image(systemName: timing.isRunning ? "stop.fill" : "flag.checkered")
                    Text(timing.isRunning ? "ARRÊTER LA SESSION" : "DÉMARRER LA SESSION")
                        .font(.headline.bold())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(timing.isRunning ? TrackTheme.accentRed : TrackTheme.deltaGreen)
                .foregroundStyle(timing.isRunning ? .white : .black)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }
}

private struct MetricSubCard: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption2.bold())
                .foregroundStyle(TrackTheme.textSecondary)
            Text(value)
                .font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(color)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(TrackTheme.surfaceElevated.opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct OBDQuickCell: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(TrackTheme.textSecondary)
            Text(value)
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(color)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(TrackTheme.background.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct TrackQuickPickerSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        _ = appState.autoDetectNearestTrack()
                        dismiss()
                    } label: {
                        Label("Détecter le circuit le plus proche (GPS)", systemImage: "location.magnifyingglass")
                            .foregroundStyle(TrackTheme.deltaGreen)
                    }
                }

                Section("Circuits disponibles") {
                    ForEach(appState.tracks) { track in
                        Button {
                            appState.selectTrack(track)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.name)
                                        .font(.headline)
                                        .foregroundStyle(.white)
                                    Text("\(track.country) • \(track.lengthKilometersFormatted)")
                                        .font(.caption)
                                        .foregroundStyle(TrackTheme.textSecondary)
                                }
                                Spacer()
                                if track.id == appState.selectedTrack.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(TrackTheme.deltaGreen)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Choisir un circuit")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }
}
