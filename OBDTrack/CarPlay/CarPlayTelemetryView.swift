import SwiftUI

/// High-contrast, glanceable telemetry & lap chrono dashboard rendered directly
/// inside CarPlay's CPWindow (and reusable for full-screen landscape HUD).
struct CarPlayTelemetryView: View {
    @ObservedObject var appState: AppState

    private var timing: LiveTimingState { appState.lapTimer.liveState }
    private var obd: OBDData { appState.obdService.liveData }
    private var settings: OBDAlertSettings { appState.settings }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                TrackTheme.background.ignoresSafeArea()

                VStack(spacing: 8) {
                    // Top safe spacing below CarPlay navigation bar
                    Spacer().frame(height: max(42, geo.safeAreaInsets.top))

                    // MAIN ROW: Chrono & Delta (Left/Center) + Track MiniMap (Right)
                    HStack(spacing: 12) {
                        // Left/Center: Primary Chrono + Live Delta
                        VStack(spacing: 8) {
                            // Track name + status pill
                            HStack {
                                Circle()
                                    .fill(timing.isRunning ? TrackTheme.deltaGreen : TrackTheme.accentRed)
                                    .frame(width: 9, height: 9)
                                Text(appState.selectedTrack.name.uppercased())
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(1)
                                Spacer()
                                Text(lapBadgeText)
                                    .font(.system(size: 13, weight: .heavy, design: .monospaced))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(TrackTheme.surfaceElevated)
                                    .clipShape(Capsule())
                                    .foregroundStyle(.white)
                            }

                            // GIANT LIVE CHRONO
                            Text(timing.isRunning && timing.isOutLap
                                 ? "TOUR SORTIE"
                                 : TrackTheme.formatLapTime(timing.currentLapTime))
                                .font(.system(size: min(56, geo.size.height * 0.14), weight: .black, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(timing.isRunning ? .white : TrackTheme.textSecondary)
                                .minimumScaleFactor(0.6)
                                .lineLimit(1)

                            // LIVE DELTA BAR + NUMERIC DELTA
                            DeltaBarCard(delta: timing.currentDelta)

                            // BEST / LAST / PREDICTIVE ROW
                            HStack(spacing: 8) {
                                CarPlayTimePill(
                                    label: "MEILLEUR",
                                    value: TrackTheme.formatLapTime(timing.bestLapTime),
                                    accent: TrackTheme.bestPurple
                                )
                                CarPlayTimePill(
                                    label: "DERNIER",
                                    value: TrackTheme.formatLapTime(timing.lastLapTime),
                                    accent: .white
                                )
                                CarPlayTimePill(
                                    label: "PRÉDICTIF",
                                    value: TrackTheme.formatLapTime(timing.predictiveLapTime),
                                    accent: TrackTheme.deltaColor(timing.currentDelta)
                                )
                            }
                        }
                        .padding(10)
                        .background(TrackTheme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(TrackTheme.border, lineWidth: 1))

                        // Right: Track Map + Live Speed
                        VStack(spacing: 6) {
                            TrackMiniMapView(
                                track: appState.selectedTrack,
                                carLatitude: timing.currentLatitude,
                                carLongitude: timing.currentLongitude,
                                lineWidth: 3.0
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(TrackTheme.formatSpeed(max(timing.gpsSpeedKmh, obd.speedKmh), useImperial: settings.useImperialUnits))
                                    .font(.system(size: 28, weight: .black, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                Text(TrackTheme.speedUnit(useImperial: settings.useImperialUnits))
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(TrackTheme.textSecondary)
                            }
                        }
                        .frame(width: min(210, geo.size.width * 0.28))
                        .padding(10)
                        .background(TrackTheme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(TrackTheme.border, lineWidth: 1))
                    }

                    // BOTTOM STRIP: RPM Shift Light + Critical OBD Temperatures & Metrics
                    VStack(spacing: 6) {
                        RPMShiftBar(rpm: obd.rpm, shiftRPM: settings.shiftLightRPM, redlineRPM: settings.redlineRPM)
                            .frame(height: 8)

                        HStack(spacing: 8) {
                            OBDCompactTile(
                                title: "EAU",
                                value: TrackTheme.formatTemp(obd.coolantTempC, useImperial: settings.useImperialUnits),
                                valueColor: TrackTheme.coolantColor(obd.coolantTempC, settings: settings)
                            )
                            OBDCompactTile(
                                title: "HUILE",
                                value: TrackTheme.formatTemp(obd.oilTempC, useImperial: settings.useImperialUnits),
                                valueColor: TrackTheme.oilColor(obd.oilTempC, settings: settings)
                            )
                            OBDCompactTile(
                                title: "ADMISSION",
                                value: TrackTheme.formatTemp(obd.intakeTempC, useImperial: settings.useImperialUnits),
                                valueColor: TrackTheme.intakeColor(obd.intakeTempC, settings: settings)
                            )
                            OBDCompactTile(
                                title: "RPM",
                                value: String(format: "%.0f", obd.rpm),
                                valueColor: obd.rpm >= settings.shiftLightRPM ? TrackTheme.accentRed : .white
                            )
                            OBDCompactTile(
                                title: "BOOST",
                                value: obd.boostBar.map { String(format: "%+.2fb", $0) } ?? "--",
                                valueColor: (obd.boostBar ?? 0) > 0.8 ? TrackTheme.deltaGreen : .white
                            )
                            OBDCompactTile(
                                title: "GAZ",
                                value: String(format: "%.0f%%", obd.throttlePercent),
                                valueColor: obd.throttlePercent > 85 ? TrackTheme.deltaGreen : .white
                            )
                        }
                    }
                    .padding(8)
                    .background(TrackTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(TrackTheme.border, lineWidth: 1))
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
        }
    }

    private var lapBadgeText: String {
        if !timing.isRunning { return "PRÊT" }
        if timing.isOutLap { return "OUT LAP" }
        return "TOUR \(timing.currentLapNumber) • S\(timing.currentSectorIndex + 1)"
    }
}

struct DeltaBarCard: View {
    let delta: TimeInterval?

    var body: some View {
        let clamped = max(-2.0, min(2.0, delta ?? 0))
        let fraction = abs(clamped) / 2.0
        let isFaster = (delta ?? 0) <= 0
        let barColor = TrackTheme.deltaColor(delta)

        VStack(spacing: 4) {
            HStack {
                Text("DELTA")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(TrackTheme.textSecondary)
                Spacer()
                Text(TrackTheme.formatDelta(delta) + (delta == nil ? "" : " s"))
                    .font(.system(size: 24, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(barColor)
            }

            GeometryReader { barGeo in
                let mid = barGeo.size.width / 2.0
                let fillWidth = mid * CGFloat(fraction)

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(TrackTheme.surfaceElevated)

                    if delta != nil {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(barColor)
                            .frame(width: max(3, fillWidth))
                            .offset(x: isFaster ? (mid - fillWidth) : mid)
                    }

                    // Center zero marker
                    Rectangle()
                        .fill(Color.white.opacity(0.8))
                        .frame(width: 2)
                        .offset(x: mid - 1)
                }
            }
            .frame(height: 12)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(TrackTheme.background.opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct RPMShiftBar: View {
    let rpm: Double
    let shiftRPM: Double
    let redlineRPM: Double

    var body: some View {
        GeometryReader { geo in
            let segments = 24
            let ratio = max(0, min(1, rpm / max(1000, redlineRPM)))
            let activeSegments = Int((ratio * Double(segments)).rounded())

            HStack(spacing: 2) {
                ForEach(0..<segments, id: \.self) { idx in
                    let frac = Double(idx) / Double(segments)
                    let segColor: Color = {
                        if frac > 0.85 { return TrackTheme.accentRed }
                        if frac > 0.68 { return TrackTheme.warningAmber }
                        return TrackTheme.deltaGreen
                    }()
                    RoundedRectangle(cornerRadius: 2)
                        .fill(idx < activeSegments ? segColor : TrackTheme.surfaceElevated)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

private struct CarPlayTimePill: View {
    let label: String
    let value: String
    let accent: Color

    var body: some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(TrackTheme.textSecondary)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(accent)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(TrackTheme.surfaceElevated.opacity(0.7))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct OBDCompactTile: View {
    let title: String
    let value: String
    let valueColor: Color

    var body: some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(TrackTheme.textSecondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 15, weight: .heavy, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(TrackTheme.background.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
