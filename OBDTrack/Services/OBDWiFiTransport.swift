import Foundation
import Network

final class OBDWiFiTransport: OBDTransport {
    var onResponse: ((String) -> Void)?
    var onStateChange: ((OBDConnectionStatus) -> Void)?
    var onLog: ((String, String) -> Void)?

    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "com.obdtrack.wifi.obd")
    private var receiveBuffer: String = ""
    private var currentEndpointLabel: String = ""

    func connect(host: String, port: UInt16) {
        disconnect()
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            onStateChange?(.error("Port invalide"))
            return
        }

        currentEndpointLabel = "\(host):\(port)"
        let nwHost = NWEndpoint.Host(host)
        let conn = NWConnection(host: nwHost, port: nwPort, using: .tcp)
        connection = conn

        DispatchQueue.main.async {
            self.onStateChange?(.connecting)
            self.onLog?("SYS", "Connexion Wi-Fi TCP vers \(self.currentEndpointLabel)...")
        }

        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            DispatchQueue.main.async {
                switch state {
                case .ready:
                    self.onLog?("SYS", "TCP connecté à \(self.currentEndpointLabel)")
                    self.onStateChange?(.connected(self.currentEndpointLabel))
                    self.startReceiving()
                case .failed(let error):
                    self.onLog?("SYS", "Erreur TCP: \(error.localizedDescription)")
                    self.onStateChange?(.error("Wi-Fi: \(error.localizedDescription)"))
                case .waiting(let error):
                    self.onLog?("SYS", "En attente réseau: \(error.localizedDescription)")
                case .cancelled:
                    self.onStateChange?(.disconnected)
                default:
                    break
                }
            }
        }

        conn.start(queue: queue)
    }

    func sendCommand(_ command: String) {
        guard let conn = connection else { return }
        let raw = command.hasSuffix("\r") ? command : command + "\r"
        guard let data = raw.data(using: .ascii) else { return }
        DispatchQueue.main.async {
            self.onLog?("TX", command)
        }
        conn.send(content: data, completion: .contentProcessed { [weak self] error in
            if let error {
                DispatchQueue.main.async {
                    self?.onLog?("SYS", "Échec TX: \(error.localizedDescription)")
                }
            }
        })
    }

    func disconnect() {
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        receiveBuffer = ""
        DispatchQueue.main.async {
            self.onStateChange?(.disconnected)
        }
    }

    private func startReceiving() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, let chunk = String(data: data, encoding: .ascii) ?? String(data: data, encoding: .utf8) {
                self.receiveBuffer += chunk
                while let promptIdx = self.receiveBuffer.firstIndex(of: ">") {
                    let message = String(self.receiveBuffer[..<promptIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                    self.receiveBuffer = String(self.receiveBuffer[self.receiveBuffer.index(after: promptIdx)...])
                    if !message.isEmpty {
                        DispatchQueue.main.async {
                            self.onLog?("RX", message.replacingOccurrences(of: "\r", with: " "))
                            self.onResponse?(message)
                        }
                    }
                }
            }

            if let error {
                DispatchQueue.main.async {
                    self.onStateChange?(.error(error.localizedDescription))
                }
                return
            }

            if !isComplete && self.connection != nil {
                self.startReceiving()
            }
        }
    }
}
