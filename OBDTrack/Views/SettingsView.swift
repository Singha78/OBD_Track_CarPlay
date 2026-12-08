import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        NavigationStack {
            Form {
                Section("CarPlay & Affichage") {
                    HStack {
                        Label("Statut CarPlay", systemImage: "car.fill")
                        Spacer()
                        Text(appState.isCarPlayConnected ? "Connecté" : "En attente du véhicule")
                            .foregroundStyle(appState.isCarPlayConnected ? TrackTheme.deltaGreen : TrackTheme.textSecondary)
                    }

                    Toggle("Unités impériales (MPH / °F)", isOn: $appState.settings.useImperialUnits)
                    Toggle("Détection auto du circuit proche", isOn: $appState.settings.autoDetectNearestTrack)
                }

                Section("Alertes Températures OBD-II (°C)") {
                    Stepper("Alerte Eau : \(Int(appState.settings.coolantWarningC))°C",
                            value: $appState.settings.coolantWarningC, in: 85...115, step: 1)
                    Stepper("Critique Eau : \(Int(appState.settings.coolantCriticalC))°C",
                            value: $appState.settings.coolantCriticalC, in: 95...125, step: 1)
                    Stepper("Alerte Huile : \(Int(appState.settings.oilWarningC))°C",
                            value: $appState.settings.oilWarningC, in: 100...140, step: 2)
                    Stepper("Critique Huile : \(Int(appState.settings.oilCriticalC))°C",
                            value: $appState.settings.oilCriticalC, in: 110...150, step: 2)
                    Stepper("Alerte Admission : \(Int(appState.settings.intakeWarningC))°C",
                            value: $appState.settings.intakeWarningC, in: 35...80, step: 2)
                }

                Section("Compte-tours & Shift Light") {
                    Stepper("Shift Light : \(Int(appState.settings.shiftLightRPM)) tr/min",
                            value: $appState.settings.shiftLightRPM, in: 4000...9500, step: 250)
                    Stepper("Zone Rouge : \(Int(appState.settings.redlineRPM)) tr/min",
                            value: $appState.settings.redlineRPM, in: 4500...10000, step: 250)
                }

                Section("Réseau OBD-II Wi-Fi par défaut") {
                    HStack {
                        Text("Hôte IP")
                        Spacer()
                        TextField("192.168.0.10", text: $appState.settings.wifiHost)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                    }
                    HStack {
                        Text("Port TCP")
                        Spacer()
                        TextField("35000", value: $appState.settings.wifiPort, format: .number)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                    }
                }

                Section("À propos") {
                    LabeledContent("Application", value: "OBD Track v1.0")
                    LabeledContent("Compatibilité", value: "iOS 17+ • CarPlay natif")
                    LabeledContent("Formats circuits", value: "GPX, KML, JSON")
                }
            }
            .navigationTitle("Réglages")
            .onChange(of: appState.settings) { _, _ in
                appState.saveSettings()
            }
        }
    }
}
