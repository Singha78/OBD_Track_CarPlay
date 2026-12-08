import UIKit
import SwiftUI
import CarPlay

/// Native CarPlay scene delegate.
/// - With `com.apple.developer.carplay-maps`: renders the real-time SwiftUI Chrono/Delta/OBD HUD
///   inside CarPlay's `CPWindow` with native CarPlay controls (`CPMapTemplate`).
/// - With `com.apple.developer.carplay-driving-task` (fallback without CPWindow):
///   automatically presents a live-refreshing `CPTabBarTemplate` (Chrono, OBD, Circuits, Historique).
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var carWindow: CPWindow?
    private var mapTemplate: CPMapTemplate?
    private var obdInfoTemplate: CPInformationTemplate?
    private var chronoInfoTemplate: CPInformationTemplate?
    private var refreshTimer: Timer?

    // MARK: - Connection WITH CPWindow (com.apple.developer.carplay-maps)

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController,
        to window: CPWindow
    ) {
        self.interfaceController = interfaceController
        self.carWindow = window

        MainActor.assumeIsolated {
            AppState.shared.isCarPlayConnected = true
            self.setupMapsDashboard(interfaceController: interfaceController, window: window)
            self.startRefreshTimer()
        }
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnect interfaceController: CPInterfaceController,
        from window: CPWindow
    ) {
        cleanup()
    }

    // MARK: - Connection WITHOUT CPWindow (Fallback for carplay-driving-task)

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController

        MainActor.assumeIsolated {
            AppState.shared.isCarPlayConnected = true
            self.setupTabBarFallback(interfaceController: interfaceController)
            self.startRefreshTimer()
        }
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnect interfaceController: CPInterfaceController
    ) {
        cleanup()
    }

    // MARK: - Maps Mode Setup (Primary Experience)

    @MainActor
    private func setupMapsDashboard(interfaceController: CPInterfaceController, window: CPWindow) {
        let hudController = UIHostingController(rootView: CarPlayTelemetryView(appState: AppState.shared))
        hudController.view.backgroundColor = .black
        window.rootViewController = hudController

        let map = CPMapTemplate()
        map.automaticallyHidesNavigationBar = false
        self.mapTemplate = map
        updateMapBarButtons()

        interfaceController.setRootTemplate(map, animated: true, completion: nil)
    }

    @MainActor
    private func updateMapBarButtons() {
        guard let map = mapTemplate else { return }
        let isRunning = AppState.shared.lapTimer.liveState.isRunning

        let startStopButton = CPBarButton(title: isRunning ? "Stop" : "Départ") { [weak self] _ in
            Task { @MainActor in
                AppState.shared.toggleSession()
                self?.updateMapBarButtons()
            }
        }

        let tracksButton = CPBarButton(title: "Circuits") { [weak self] _ in
            Task { @MainActor in
                self?.pushTracksList()
            }
        }

        let obdButton = CPBarButton(title: "OBD") { [weak self] _ in
            Task { @MainActor in
                self?.pushOBDDetail()
            }
        }

        let historyButton = CPBarButton(title: "Historique") { [weak self] _ in
            Task { @MainActor in
                self?.pushHistoryList()
            }
        }

        map.leadingNavigationBarButtons = [startStopButton, tracksButton]
        map.trailingNavigationBarButtons = [obdButton, historyButton]
    }

    // MARK: - TabBar Fallback (Driving Task Entitlement)

    @MainActor
    private func setupTabBarFallback(interfaceController: CPInterfaceController) {
        let chronoTemplate = makeChronoInfoTemplate()
        chronoTemplate.tabTitle = "Chrono"
        chronoTemplate.tabImage = UIImage(systemName: "stopwatch.fill")
        self.chronoInfoTemplate = chronoTemplate

        let obdTemplate = makeOBDInfoTemplate()
        obdTemplate.tabTitle = "OBD"
        obdTemplate.tabImage = UIImage(systemName: "gauge.with.dots.needle.67percent")
        self.obdInfoTemplate = obdTemplate

        let tracksTemplate = makeTracksListTemplate(popOnSelect: false)
        tracksTemplate.tabTitle = "Circuits"
        tracksTemplate.tabImage = UIImage(systemName: "map.fill")

        let historyTemplate = makeHistoryListTemplate()
        historyTemplate.tabTitle = "Historique"
        historyTemplate.tabImage = UIImage(systemName: "clock.arrow.circlepath")

        let tabBar = CPTabBarTemplate(templates: [chronoTemplate, obdTemplate, tracksTemplate, historyTemplate])
        interfaceController.setRootTemplate(tabBar, animated: true, completion: nil)
    }

    // MARK: - Secondary Templates (Tracks, OBD, History)

    @MainActor
    private func pushTracksList() {
        let template = makeTracksListTemplate(popOnSelect: true)
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    @MainActor
    private func pushOBDDetail() {
        let template = makeOBDInfoTemplate()
        self.obdInfoTemplate = template
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    @MainActor
    private func pushHistoryList() {
        let template = makeHistoryListTemplate()
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    @MainActor
    private func makeTracksListTemplate(popOnSelect: Bool) -> CPListTemplate {
        let state = AppState.shared
        let items: [CPListItem] = state.tracks.map { track in
            let best = state.historicalBestLap(for: track.id)
            let bestStr = best.map { " • Record " + TrackTheme.formatLapTime($0.lapTime) } ?? ""
            let isSelected = (track.id == state.selectedTrack.id)
            let detail = "\(track.country) • \(track.lengthKilometersFormatted)\(bestStr)"
            let item = CPListItem(text: (isSelected ? "✓ " : "") + track.name, detailText: detail)
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    AppState.shared.selectTrack(track)
                    self?.updateMapBarButtons()
                    if popOnSelect {
                        self?.interfaceController?.popTemplate(animated: true, completion: nil)
                    }
                    completion()
                }
            }
            return item
        }

        let autoItem = CPListItem(text: "Détecter le circuit le plus proche (GPS)", detailText: "Sélection automatique par position")
        autoItem.handler = { [weak self] _, completion in
            Task { @MainActor in
                _ = AppState.shared.autoDetectNearestTrack()
                self?.updateMapBarButtons()
                if popOnSelect {
                    self?.interfaceController?.popTemplate(animated: true, completion: nil)
                }
                completion()
            }
        }

        let sectionAuto = CPListSection(items: [autoItem], header: "GPS", sectionIndexTitle: nil)
        let sectionTracks = CPListSection(items: items, header: "Circuits disponibles", sectionIndexTitle: nil)
        return CPListTemplate(title: "Circuits", sections: [sectionAuto, sectionTracks])
    }

    @MainActor
    private func makeOBDInfoTemplate() -> CPInformationTemplate {
        let items = currentOBDItems()
        let switchSim = CPTextButton(title: "Mode Simulateur", textStyle: .normal) { _ in
            Task { @MainActor in
                AppState.shared.obdService.connectSimulator()
            }
        }
        return CPInformationTemplate(title: "Données OBD-II", layout: .twoColumn, items: items, actions: [switchSim])
    }

    @MainActor
    private func makeChronoInfoTemplate() -> CPInformationTemplate {
        let items = currentChronoItems()
        let toggle = CPTextButton(title: "Démarrer / Stop", textStyle: .confirm) { [weak self] _ in
            Task { @MainActor in
                AppState.shared.toggleSession()
                self?.refreshLiveTemplates()
            }
        }
        return CPInformationTemplate(title: AppState.shared.selectedTrack.name, layout: .twoColumn, items: items, actions: [toggle])
    }

    @MainActor
    private func makeHistoryListTemplate() -> CPListTemplate {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short

        let sessions = Array(AppState.shared.sessions.prefix(15))
        let items: [CPListItem] = sessions.map { session in
            let bestStr = session.bestLap.map { TrackTheme.formatLapTime($0.lapTime) } ?? "--:--.--"
            let detail = "\(formatter.string(from: session.startedAt)) • \(session.laps.count) tours • Best \(bestStr)"
            let item = CPListItem(text: session.trackName, detailText: detail)
            item.handler = { _, completion in completion() }
            return item
        }

        let section = CPListSection(items: items, header: items.isEmpty ? "Aucune session enregistrée" : "Sessions récentes", sectionIndexTitle: nil)
        return CPListTemplate(title: "Historique", sections: [section])
    }

    @MainActor
    private func currentOBDItems() -> [CPInformationItem] {
        let obd = AppState.shared.obdService.liveData
        let s = AppState.shared.settings
        return [
            CPInformationItem(title: "Statut OBD", detail: AppState.shared.obdService.status.label),
            CPInformationItem(title: "Temp. Eau", detail: TrackTheme.formatTemp(obd.coolantTempC, useImperial: s.useImperialUnits)),
            CPInformationItem(title: "Temp. Huile", detail: TrackTheme.formatTemp(obd.oilTempC, useImperial: s.useImperialUnits)),
            CPInformationItem(title: "Temp. Admission", detail: TrackTheme.formatTemp(obd.intakeTempC, useImperial: s.useImperialUnits)),
            CPInformationItem(title: "Régime (RPM)", detail: String(format: "%.0f tr/min", obd.rpm)),
            CPInformationItem(title: "Vitesse", detail: "\(TrackTheme.formatSpeed(obd.speedKmh, useImperial: s.useImperialUnits)) \(TrackTheme.speedUnit(useImperial: s.useImperialUnits))"),
            CPInformationItem(title: "Boost / MAP", detail: obd.boostBar.map { String(format: "%+.2f bar", $0) } ?? "--"),
            CPInformationItem(title: "Batterie", detail: obd.batteryVoltage.map { String(format: "%.1f V", $0) } ?? "--")
        ]
    }

    @MainActor
    private func currentChronoItems() -> [CPInformationItem] {
        let t = AppState.shared.lapTimer.liveState
        return [
            CPInformationItem(title: "Tour en cours", detail: t.isRunning ? (t.isOutLap ? "Tour sortie" : TrackTheme.formatLapTime(t.currentLapTime)) : "En attente"),
            CPInformationItem(title: "Delta", detail: TrackTheme.formatDelta(t.currentDelta) + " s"),
            CPInformationItem(title: "Meilleur tour", detail: TrackTheme.formatLapTime(t.bestLapTime)),
            CPInformationItem(title: "Dernier tour", detail: TrackTheme.formatLapTime(t.lastLapTime)),
            CPInformationItem(title: "Prédictif", detail: TrackTheme.formatLapTime(t.predictiveLapTime)),
            CPInformationItem(title: "Tour #", detail: "\(t.currentLapNumber) (S\(t.currentSectorIndex + 1))")
        ]
    }

    // MARK: - Live Template Refresh

    @MainActor
    private func startRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshLiveTemplates()
            }
        }
    }

    @MainActor
    private func refreshLiveTemplates() {
        updateMapBarButtons()
        obdInfoTemplate?.items = currentOBDItems()
        chronoInfoTemplate?.items = currentChronoItems()
    }

    private func cleanup() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        interfaceController = nil
        carWindow = nil
        mapTemplate = nil
        obdInfoTemplate = nil
        chronoInfoTemplate = nil
        Task { @MainActor in
            AppState.shared.isCarPlayConnected = false
        }
    }
}
