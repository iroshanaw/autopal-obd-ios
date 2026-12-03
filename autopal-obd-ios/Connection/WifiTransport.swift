import Foundation
import Network
import AutopalCore

/// Wi-Fi OBD-II transport communicating over TCP via `Network.framework` (ARCHITECTURE §4.4).
/// Connects to ELM327 Wi-Fi adapters (default 192.168.0.10:35000), streams bytes to/from ElmSession,
/// and handles local network permissions and socket lifecycle.
nonisolated public final class WifiTransport: ObdTransport, @unchecked Sendable {
    public let label: String
    
    // ObdTransport streams
    public let linkState: AsyncStream<LinkState>
    public let incoming: AsyncStream<Data>
    
    // Continuations
    private var linkStateContinuation: AsyncStream<LinkState>.Continuation?
    private var incomingContinuation: AsyncStream<Data>.Continuation?
    
    // Configuration
    public let host: String
    public let port: UInt16
    private let wifiQueue = DispatchQueue(label: "com.autopal.obd.wifi", qos: .userInitiated)
    
    // Network state
    private var connection: NWConnection?
    private var connectContinuation: CheckedContinuation<Void, any Error>?
    private var isClosed: Bool = false
    
    public init(host: String = "192.168.0.10", port: Int = 35000) {
        self.host = host
        self.port = UInt16(clamping: port)
        self.label = "Wi-Fi (\(host):\(port))"
        
        var linkCont: AsyncStream<LinkState>.Continuation?
        self.linkState = AsyncStream { cont in
            linkCont = cont
        }
        self.linkStateContinuation = linkCont
        
        var inCont: AsyncStream<Data>.Continuation?
        self.incoming = AsyncStream { cont in
            inCont = cont
        }
        self.incomingContinuation = inCont
        
        linkCont?.yield(.disconnected)
    }
    
    // MARK: - ObdTransport Conformance
    
    public func connect() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            wifiQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: NSError(domain: "WifiTransport", code: -1, userInfo: [NSLocalizedDescriptionKey: "Deallocated"]))
                    return
                }
                
                self.connectContinuation = continuation
                self.linkStateContinuation?.yield(.connecting)
                self.isClosed = false
                
                let endpointHost = NWEndpoint.Host(self.host)
                guard let endpointPort = NWEndpoint.Port(rawValue: self.port) else {
                    self.resumeConnect(throwing: NSError(domain: "WifiTransport", code: -2, userInfo: [NSLocalizedDescriptionKey: "Invalid port \(self.port)"]))
                    return
                }
                
                let tcpOptions = NWProtocolTCP.Options()
                tcpOptions.enableKeepalive = true
                tcpOptions.keepaliveIdle = 5
                tcpOptions.keepaliveInterval = 5
                
                let params = NWParameters(tls: nil, tcp: tcpOptions)
                let nwConnection = NWConnection(host: endpointHost, port: endpointPort, using: params)
                self.connection = nwConnection
                
                nwConnection.stateUpdateHandler = { [weak self] state in
                    self?.handleStateUpdate(state)
                }
                
                nwConnection.start(queue: self.wifiQueue)
            }
        }
    }
    
    public func write(_ bytes: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            wifiQueue.async { [weak self] in
                guard let self, let connection = self.connection else {
                    continuation.resume(throwing: NSError(domain: "WifiTransport", code: -3, userInfo: [NSLocalizedDescriptionKey: "Not connected to Wi-Fi adapter"]))
                    return
                }
                
                connection.send(content: bytes, completion: .contentProcessed { error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                })
            }
        }
    }
    
    public func close() async {
        await withCheckedContinuation { continuation in
            wifiQueue.async { [weak self] in
                guard let self else {
                    continuation.resume()
                    return
                }
                
                self.isClosed = true
                self.connection?.cancel()
                self.connection = nil
                self.linkStateContinuation?.yield(.disconnected)
                self.linkStateContinuation?.finish()
                self.incomingContinuation?.finish()
                self.resumeConnect(throwing: CancellationError())
                continuation.resume()
            }
        }
    }
    
    // MARK: - Internal Lifecycle
    
    private func handleStateUpdate(_ state: NWConnection.State) {
        switch state {
        case .ready:
            linkStateContinuation?.yield(.connected)
            resumeConnect(returning: ())
            startReceiveLoop()
            
        case .waiting(let error):
            // Frequently indicates local network permission waiting or network down
            if !isClosed {
                linkStateContinuation?.yield(.failed("Waiting for Wi-Fi adapter: \(error.localizedDescription)"))
            }
            
        case .failed(let error):
            if !isClosed {
                linkStateContinuation?.yield(.failed(error.localizedDescription))
                resumeConnect(throwing: error)
            }
            
        case .cancelled:
            if !isClosed {
                linkStateContinuation?.yield(.disconnected)
            }
            
        case .setup, .preparing:
            break
            
        @unknown default:
            break
        }
    }
    
    private func startReceiveLoop() {
        guard let connection = self.connection, !isClosed else { return }
        
        // Read incoming fragmented data from ELM327 Wi-Fi adapter
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] content, _, isComplete, error in
            guard let self, !self.isClosed else { return }
            
            if let content, !content.isEmpty {
                self.incomingContinuation?.yield(content)
            }
            
            if let error {
                self.linkStateContinuation?.yield(.failed("Wi-Fi receive error: \(error.localizedDescription)"))
                return
            }
            
            if isComplete {
                self.linkStateContinuation?.yield(.disconnected)
                return
            }
            
            // Continue receive loop
            self.startReceiveLoop()
        }
    }
    
    private func resumeConnect(returning: ()) {
        if let cont = connectContinuation {
            connectContinuation = nil
            cont.resume(returning: returning)
        }
    }
    
    private func resumeConnect(throwing error: any Error) {
        if let cont = connectContinuation {
            connectContinuation = nil
            cont.resume(throwing: error)
        }
    }
}
