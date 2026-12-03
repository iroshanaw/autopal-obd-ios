import Foundation
import AutopalCore

/// Manages active connection lifecycle and bridges `ObdClient` to the app.
/// Actor isolated per ARCHITECTURE §6.1.
public actor ConnectionManager {
    public enum Mode: Sendable, Equatable {
        case disconnected
        case demo(scenario: SimulatedElm327Transport.Scenario)
        case ble(peripheralName: String)
        case wifi(host: String, port: Int)
    }
    
    private var activeMode: Mode = .disconnected
    private var client: ObdClient?
    private var simulatedTransport: SimulatedElm327Transport?
    private var bleTransport: BleTransport?
    private var wifiTransport: WifiTransport?
    private var pollTask: Task<Void, Never>?
    
    // Snapshot stream for UI observation
    private var snapshotContinuation: AsyncStream<VehicleSnapshot>.Continuation?
    public let snapshots: AsyncStream<VehicleSnapshot>
    
    public init() {
        var continuation: AsyncStream<VehicleSnapshot>.Continuation?
        self.snapshots = AsyncStream { cont in
            continuation = cont
        }
        self.snapshotContinuation = continuation
    }
    
    public var mode: Mode {
        activeMode
    }
    
    /// Connects in Demo mode with the specified simulated vehicle scenario.
    public func connectDemo(scenario: SimulatedElm327Transport.Scenario = .normal) {
        disconnect()
        
        activeMode = .demo(scenario: scenario)
        let clock = ContinuousClock()
        let transport = SimulatedElm327Transport(scenario: scenario, clock: clock)
        self.simulatedTransport = transport
        
        let client = ObdClient(transport: transport, clock: clock, transportType: "Demo", device: "Simulated")
        self.client = client
        
        startForwarding(from: client, transport: transport)
    }
    
    /// Dynamically switches scenario while staying in Demo mode.
    public func setDemoScenario(_ scenario: SimulatedElm327Transport.Scenario) {
        guard case .demo(let current) = activeMode, let transport = simulatedTransport else {
            connectDemo(scenario: scenario)
            return
        }
        // "No ECU" is only detected during the init sequence, and the poll loop stops once it is reached,
        // so switching into or out of ignition-off needs a fresh session.
        if scenario == .ignitionOff || current == .ignitionOff {
            connectDemo(scenario: scenario)
            return
        }
        activeMode = .demo(scenario: scenario)
        transport.setScenario(scenario)
    }
    
    /// Connects to a physical BLE OBD-II adapter chosen by the user.
    public func connectBle(peripheralName: String? = nil, peripheralId: UUID? = nil) {
        disconnect()
        
        activeMode = .ble(peripheralName: peripheralName ?? "OBD Adapter")
        let transport = BleTransport(targetName: peripheralName, targetId: peripheralId)
        self.bleTransport = transport
        
        let clock = ContinuousClock()
        let client = ObdClient(
            transport: transport,
            clock: clock,
            adapter: "ELM327",
            transportType: "BLE",
            device: peripheralName ?? "BLE adapter"
        )
        self.client = client
        
        startForwarding(from: client, transport: transport)
    }
    
    /// Connects to a Wi-Fi OBD-II adapter (default 192.168.0.10:35000).
    public func connectWifi(host: String = "192.168.0.10", port: Int = 35000) {
        disconnect()
        
        activeMode = .wifi(host: host, port: port)
        let transport = WifiTransport(host: host, port: port)
        self.wifiTransport = transport
        
        let clock = ContinuousClock()
        let client = ObdClient(
            transport: transport,
            clock: clock,
            adapter: "ELM327",
            transportType: "WIFI",
            device: "\(host):\(port)"
        )
        self.client = client
        
        startForwarding(from: client, transport: transport)
    }
    
    /// Disconnects the current session and stops all polling.
    public func disconnect() {
        pollTask?.cancel()
        pollTask = nil
        client = nil
        simulatedTransport = nil
        
        if let ble = bleTransport {
            Task { await ble.close() }
            bleTransport = nil
        }
        
        if let wifi = wifiTransport {
            Task { await wifi.close() }
            wifiTransport = nil
        }
        
        activeMode = .disconnected
        
        // Emit disconnected snapshot
        snapshotContinuation?.yield(
            VehicleSnapshot(
                phase: .disconnected,
                adapterVersion: nil,
                protocolId: nil,
                isCan: false,
                hintEnabled: false,
                vin: nil,
                supportedPids: [],
                readings: [:],
                readiness: nil,
                storedDtcs: [],
                pendingDtcs: [],
                activeAlerts: [],
                timestampMs: 0
            )
        )
    }
    
    /// Returns the exported traffic log of the current/last session.
    public func exportTrafficLog() async -> String? {
        await client?.trafficLogExport(isoDate: Date.now.ISO8601Format())
    }
    
    /// Bridges the ObdClient's snapshot stream into the connection manager's external stream.
    private func startForwarding(from client: ObdClient, transport: any ObdTransport) {
        pollTask = Task { [weak self, client] in
            // Emit connecting state
            await self?.yieldSnapshot(VehicleSnapshot(phase: .connecting))
            
            do {
                try await transport.connect()
            } catch {
                await self?.yieldSnapshot(VehicleSnapshot(phase: .disconnected))
                return
            }
            
            await client.start()
            var snap = await client.currentSnapshot
            await self?.yieldSnapshot(snap)
            
            if snap.phase == .live {
                (transport as? BleTransport)?.confirmPipeVerified()
            }
            
            while !Task.isCancelled {
                await client.stepPollCycle()
                snap = await client.currentSnapshot
                await self?.yieldSnapshot(snap)
                
                if snap.phase == .live {
                    (transport as? BleTransport)?.confirmPipeVerified()
                }
                
                if snap.phase == .disconnected || snap.phase == .noEcu {
                    break
                }
                
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }
    
    private func yieldSnapshot(_ snapshot: VehicleSnapshot) {
        snapshotContinuation?.yield(snapshot)
    }
}
