import Foundation
import Combine

@MainActor
final class OBDService: ObservableObject {
    @Published var connectionType: OBDConnectionType = .simulator
    @Published var status: OBDConnectionStatus = .disconnected
    @Published var liveData: OBDData = .empty
    @Published var discoveredBLEDevices: [DiscoveredBLEDevice] = []
    @Published var logs: [OBDLogEntry] = []
    @Published var pollingHz: Double = 0

    let bleTransport = OBDBLETransport()
    let wifiTransport = OBDWiFiTransport()

    private var activeTransport: OBDTransport?
    private var initCommands: [String] = []
    private var isInitialized = false
    private var currentPendingPID: OBDPID?
    private var commandTimeoutTask: Task<Void, Never>?

    // Priority scheduling: poll fast PIDs frequently, interleave slow PIDs (temps, battery, fuel)
    private let fastPIDs: [OBDPID] = [.rpm, .speed, .throttle, .mapPressure]
    private let slowPIDs: [OBDPID] = [.coolantTemp, .oilTemp, .intakeTemp, .engineLoad, .batteryVoltage, .fuelLevel]
    private var fastIndex = 0
    private var slowIndex = 0
    private var cycleCounter = 0
    private var responseTimestamps: [Date] = []

    init() {
        setupTransportCallbacks()
    }

    private func setupTransportCallbacks() {
        bleTransport.onDiscoveredDevicesChanged = { [weak self] devices in
            Task { @MainActor in
                self?.discoveredBLEDevices = devices
            }
        }

        let wireTransport: (OBDTransport, OBDConnectionType) -> Void = { [weak self] transport, type in
            transport.onStateChange = { [weak self] newStatus in
                Task { @MainActor in
                    guard let self, self.connectionType == type else { return }
                    self.status = newStatus
                    if case .connected = newStatus {
                        self.startELM327InitSequence()
                    } else if case .disconnected = newStatus {
                        self.stopPolling()
                    }
                }
            }
            transport.onResponse = { [weak self] response in
                Task { @MainActor in
                    guard let self, self.connectionType == type else { return }
                    self.handleResponse(response)
                }
            }
            transport.onLog = { [weak self] dir, msg in
                Task { @MainActor in
                    self?.appendLog(direction: dir, message: msg)
                }
            }
        }

        wireTransport(bleTransport, .ble)
        wireTransport(wifiTransport, .wifi)
    }

    func selectConnectionType(_ type: OBDConnectionType) {
        if connectionType != type {
            disconnect()
            connectionType = type
            if type == .simulator {
                status = .connected("Mode Simulateur")
                appendLog(direction: "SYS", message: "Mode Simulateur OBD activé")
            }
        }
    }

    func startBLEScan() {
        selectConnectionType(.ble)
        activeTransport = bleTransport
        bleTransport.startScan()
    }

    func stopBLEScan() {
        bleTransport.stopScan()
        if status == .scanning {
            status = .disconnected
        }
    }

    func connectBLE(deviceId: UUID) {
        selectConnectionType(.ble)
        activeTransport = bleTransport
        bleTransport.connect(to: deviceId)
    }

    func connectWiFi(host: String, port: UInt16) {
        selectConnectionType(.wifi)
        activeTransport = wifiTransport
        wifiTransport.connect(host: host, port: port)
    }

    func connectSimulator() {
        selectConnectionType(.simulator)
        status = .connected("Mode Simulateur")
    }

    func disconnect() {
        stopPolling()
        bleTransport.disconnect()
        wifiTransport.disconnect()
        activeTransport = nil
        pollingHz = 0
        if connectionType != .simulator {
            status = .disconnected
        }
    }

    /// Injects simulated OBD values when running in simulator mode.
    func injectSimulatedData(_ data: OBDData) {
        guard connectionType == .simulator else { return }
        liveData = data
        pollingHz = 10.0
        if !status.isConnected {
            status = .connected("Mode Simulateur")
        }
    }

    private func startELM327InitSequence() {
        isInitialized = false
        currentPendingPID = nil
        initCommands = ["ATZ", "ATE0", "ATL0", "ATS0", "ATH0", "ATSP0"]
        appendLog(direction: "SYS", message: "Initialisation ELM327...")
        sendNextInitCommand()
    }

    private func sendNextInitCommand() {
        guard !initCommands.isEmpty else {
            isInitialized = true
            appendLog(direction: "SYS", message: "ELM327 prêt — lecture télémétrie en cours")
            sendNextPID()
            return
        }
        let cmd = initCommands.removeFirst()
        activeTransport?.sendCommand(cmd)
        scheduleTimeout(seconds: cmd == "ATZ" ? 2.5 : 1.2)
    }

    private func sendNextPID() {
        guard isInitialized, status.isConnected, let transport = activeTransport else { return }

        let nextPID: OBDPID
        // Every 4th request, read one slow PID (temperatures, battery, fuel)
        if cycleCounter % 4 == 3 {
            nextPID = slowPIDs[slowIndex % slowPIDs.count]
            slowIndex += 1
        } else {
            nextPID = fastPIDs[fastIndex % fastPIDs.count]
            fastIndex += 1
        }
        cycleCounter += 1
        currentPendingPID = nextPID
        transport.sendCommand(nextPID.rawValue)
        scheduleTimeout(seconds: 0.9)
    }

    private func handleResponse(_ response: String) {
        commandTimeoutTask?.cancel()

        if !isInitialized {
            sendNextInitCommand()
            return
        }

        if let pid = currentPendingPID {
            var updated = liveData
            if ELM327Parser.parse(response: response, for: pid, into: &updated) {
                liveData = updated
            }
            recordResponseFrequency()
        }

        currentPendingPID = nil
        sendNextPID()
    }

    private func scheduleTimeout(seconds: Double) {
        commandTimeoutTask?.cancel()
        commandTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            if !self.isInitialized {
                self.sendNextInitCommand()
            } else {
                self.currentPendingPID = nil
                self.sendNextPID()
            }
        }
    }

    private func stopPolling() {
        commandTimeoutTask?.cancel()
        commandTimeoutTask = nil
        isInitialized = false
        currentPendingPID = nil
    }

    private func recordResponseFrequency() {
        let now = Date()
        responseTimestamps.append(now)
        responseTimestamps.removeAll { now.timeIntervalSince($0) > 2.0 }
        pollingHz = Double(responseTimestamps.count) / 2.0
    }

    func appendLog(direction: String, message: String) {
        logs.append(OBDLogEntry(timestamp: Date(), direction: direction, message: message))
        if logs.count > 120 {
            logs.removeFirst(logs.count - 120)
        }
    }
}
