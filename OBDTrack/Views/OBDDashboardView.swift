import SwiftUI

struct OBDDashboardView: View {
    @EnvironmentObject var appState: AppState
    @State private var wifiHostInput: String = ""
    @State private var wifiPortInput: String = ""
    @State private var showConsoleLogs = false

    private var obd: OBDData { appState.obdService.liveData }
    private var settings: OBDAlertSettings { appState.settings }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    connectionPanel
                    rpmCard
                    telemetryGrid
                    consoleSection
                }
                .padding()
            }
            .background(TrackTheme.background.ignoresSafeArea())
            .navigationTitle("Télémétrie OBD-II")
            .onAppear {
                wifiHostInput = appState.settings.wifiHost
                wifiPortInput = String(appState.settings.wifiPort)
            }
        }
    }

    private var connectionPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle()
                    .fill(appState.obdService.status.isConnected ? TrackTheme.deltaGreen : TrackTheme.warningAmber)
                    .frame(width: 10, height: 10)
                Text(appState.obdService.status.label)
                    .font(.subheadline.bold())
                Spacer()
                if appState.obdService.pollingHz > 0 {
                    Text(String(format: "%.1f Hz", appState.obdService.pollingHz))
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(TrackTheme.surfaceElevated)
                        .clipShape(Capsule())
                }
            }

            Picker("Type de connexion", selection: Binding(
                get: { appState.obdService.connectionType },
                set: { appState.obdService.selectConnectionType($0) }
            )) {
                ForEach(OBDConnectionType.allCases) { type in
                    Text(type.rawValue).tag(type)
                }
            }
            .pickerStyle(.segmented)

            switch appState.obdService.connectionType {
            case .simulator:
                Text("Le mode Simulateur génère des températures moteur, un régime et un passage de rapports réalistes lorsque vous démarrez une session.")
                    .font(.caption)
                    .foregroundStyle(TrackTheme.textSecondary)

            case .ble:
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button {
                            appState.obdService.startBLEScan()
                        } label: {
                            Label("Scanner les dongles BLE", systemImage: "dot.radiowaves.left.and.right")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(TrackTheme.accentRed)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }

                        if appState.obdService.status.isConnected {
                            Button("Déco") {
                                appState.obdService.disconnect()
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    if !appState.obdService.discoveredBLEDevices.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(appState.obdService.discoveredBLEDevices) { device in
                                Button {
                                    appState.obdService.connectBLE(deviceId: device.id)
                                } label: {
                                    HStack {
                                        Image(systemName: "antenna.radiowaves.left.and.right")
                                            .foregroundStyle(TrackTheme.deltaGreen)
                                        Text(device.name)
                                            .font(.subheadline.bold())
                                            .foregroundStyle(.white)
                                        Spacer()
                                        Text("\(device.rssi) dBm")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(TrackTheme.textSecondary)
                                    }
                                    .padding(10)
                                    .background(TrackTheme.surfaceElevated)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    } else {
                        Text("Compatible Vgate iCar Pro BLE, Veepeak BLE, OBDLink CX et dongles ELM327 Bluetooth 4.0+.")
                            .font(.caption)
                            .foregroundStyle(TrackTheme.textSecondary)
                    }
                }

            case .wifi:
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("IP (ex. 192.168.0.10)", text: $wifiHostInput)
                            .textFieldStyle(.roundedBorder)
                            .keyboardType(.decimalPad)
                        TextField("Port", text: $wifiPortInput)
                            .textFieldStyle(.roundedBorder)
                            .keyboardType(.numberPad)
                            .frame(width: 82)
                    }
                    HStack {
                        Button {
                            let port = UInt16(wifiPortInput) ?? 35000
                            appState.settings.wifiHost = wifiHostInput
                            appState.settings.wifiPort = port
                            appState.saveSettings()
                            appState.obdService.connectWiFi(host: wifiHostInput, port: port)
                        } label: {
                            Label("Connecter Wi-Fi ELM327", systemImage: "wifi")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(TrackTheme.accentRed)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }

                        if appState.obdService.status.isConnected {
                            Button("Déco") {
                                appState.obdService.disconnect()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(TrackTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(TrackTheme.border, lineWidth: 1))
    }

    private var rpmCard: some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("RÉGIME MOTEUR")
                    .font(.caption.bold())
                    .foregroundStyle(TrackTheme.textSecondary)
                Spacer()
                Text(String(format: "%.0f", obd.rpm))
                    .font(.system(size: 36, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(obd.rpm >= settings.shiftLightRPM ? TrackTheme.accentRed : .white)
                Text("tr/min")
                    .font(.caption.bold())
                    .foregroundStyle(TrackTheme.textSecondary)
            }
            RPMShiftBar(rpm: obd.rpm, shiftRPM: settings.shiftLightRPM, redlineRPM: settings.redlineRPM)
                .frame(height: 16)
        }
        .padding(14)
        .background(TrackTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(TrackTheme.border, lineWidth: 1))
    }

    private var telemetryGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            OBDGaugeCard(
                title: "Temp. Liquide Refroid.",
                pid: "PID 0105",
                value: TrackTheme.formatTemp(obd.coolantTempC, useImperial: settings.useImperialUnits),
                icon: "thermometer.medium",
                color: TrackTheme.coolantColor(obd.coolantTempC, settings: settings),
                progress: obd.coolantTempC.map { max(0, min(1, ($0 - 40) / 85)) }
            )
            OBDGaugeCard(
                title: "Temp. Huile Moteur",
                pid: "PID 015C",
                value: TrackTheme.formatTemp(obd.oilTempC, useImperial: settings.useImperialUnits),
                icon: "drop.fill",
                color: TrackTheme.oilColor(obd.oilTempC, settings: settings),
                progress: obd.oilTempC.map { max(0, min(1, ($0 - 40) / 105)) }
            )
            OBDGaugeCard(
                title: "Temp. Air Admission",
                pid: "PID 010F",
                value: TrackTheme.formatTemp(obd.intakeTempC, useImperial: settings.useImperialUnits),
                icon: "wind",
                color: TrackTheme.intakeColor(obd.intakeTempC, settings: settings),
                progress: obd.intakeTempC.map { max(0, min(1, $0 / 80)) }
            )
            OBDGaugeCard(
                title: "Vitesse ECU",
                pid: "PID 010D",
                value: "\(TrackTheme.formatSpeed(obd.speedKmh, useImperial: settings.useImperialUnits)) \(TrackTheme.speedUnit(useImperial: settings.useImperialUnits))",
                icon: "speedometer",
                color: .white,
                progress: min(1, obd.speedKmh / 260.0)
            )
            OBDGaugeCard(
                title: "Pression Boost / MAP",
                pid: "PID 010B",
                value: obd.boostBar.map { String(format: "%+.2f bar", $0) } ?? "--",
                icon: "tornado",
                color: (obd.boostBar ?? 0) > 0.8 ? TrackTheme.deltaGreen : .white,
                progress: obd.boostBar.map { max(0, min(1, ($0 + 0.8) / 2.6)) }
            )
            OBDGaugeCard(
                title: "Position Accélérateur",
                pid: "PID 0111",
                value: String(format: "%.0f %%", obd.throttlePercent),
                icon: "pedal.accelerator.fill",
                color: obd.throttlePercent > 85 ? TrackTheme.deltaGreen : .white,
                progress: obd.throttlePercent / 100.0
            )
            OBDGaugeCard(
                title: "Charge Moteur",
                pid: "PID 0104",
                value: String(format: "%.0f %%", obd.engineLoadPercent),
                icon: "bolt.fill",
                color: .white,
                progress: obd.engineLoadPercent / 100.0
            )
            OBDGaugeCard(
                title: "Tension Batterie",
                pid: "PID 0142",
                value: obd.batteryVoltage.map { String(format: "%.1f V", $0) } ?? "--",
                icon: "battery.100",
                color: (obd.batteryVoltage ?? 14) < 12.2 ? TrackTheme.warningAmber : TrackTheme.deltaGreen,
                progress: obd.batteryVoltage.map { max(0, min(1, ($0 - 11.0) / 4.0)) }
            )
            OBDGaugeCard(
                title: "Niveau Carburant",
                pid: "PID 012F",
                value: obd.fuelLevelPercent.map { String(format: "%.0f %%", $0) } ?? "--",
                icon: "fuelpump.fill",
                color: (obd.fuelLevelPercent ?? 50) < 15 ? TrackTheme.accentRed : .white,
                progress: obd.fuelLevelPercent.map { $0 / 100.0 }
            )
        }
    }

    private var consoleSection: some View {
        DisclosureGroup("Journal ELM327 (\(appState.obdService.logs.count))", isExpanded: $showConsoleLogs) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(appState.obdService.logs.suffix(25).reversed()) { entry in
                    HStack(alignment: .top, spacing: 6) {
                        Text(entry.direction)
                            .font(.caption2.bold().monospaced())
                            .foregroundStyle(entry.direction == "TX" ? TrackTheme.coldBlue : (entry.direction == "RX" ? TrackTheme.deltaGreen : TrackTheme.warningAmber))
                            .frame(width: 28, alignment: .leading)
                        Text(entry.message)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.white.opacity(0.85))
                        Spacer()
                    }
                }
            }
            .padding(.top, 6)
        }
        .padding(14)
        .background(TrackTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(TrackTheme.border, lineWidth: 1))
    }
}

private struct OBDGaugeCard: View {
    let title: String
    let pid: String
    let value: String
    let icon: String
    let color: Color
    let progress: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(color)
                Spacer()
                Text(pid)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(TrackTheme.textSecondary)
            }

            Text(value)
                .font(.title2.bold().monospacedDigit())
                .foregroundStyle(color)
                .minimumScaleFactor(0.7)
                .lineLimit(1)

            Text(title)
                .font(.caption)
                .foregroundStyle(TrackTheme.textSecondary)
                .lineLimit(1)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(TrackTheme.surfaceElevated)
                    if let progress {
                        Capsule()
                            .fill(color)
                            .frame(width: max(4, geo.size.width * CGFloat(progress)))
                    }
                }
            }
            .frame(height: 5)
        }
        .padding(12)
        .background(TrackTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(TrackTheme.border, lineWidth: 1))
    }
}
