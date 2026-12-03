import SwiftUI
import AutopalCore

/// Root application model created once in `MyApp` (ARCHITECTURE §6.1).
/// Coordinates `ConnectionManager`, `VehicleStore`, `SettingsStore`, `Entitlements`, `LiveActivityController`, and `CarPlaySceneDelegate`.
@Observable
@MainActor
public final class AppModel {
    public static private(set) var shared: AppModel?

    public let connectionManager: ConnectionManager
    public let vehicleStore: VehicleStore
    public let settingsStore: SettingsStore
    public let entitlements: any Entitlements
    /// Shared health check (phone tab + CarPlay), same as Android AppGraph.healthCheckRunner.
    public let healthCheckRunner: HealthCheckRunner
    
    /// Asks the root view to switch tab (e.g. Setup › "Run first health check" → Check). Reset after use.
    public var requestedTab: Int?
    
    private var previousPhase: ConnectionPhase = .disconnected
    private var lastBoundFingerprint: String?
    @ObservationIgnored private var snapshotTask: Task<Void, Never>?
    
    public init(
        connectionManager: ConnectionManager = ConnectionManager(),
        vehicleStore: VehicleStore = VehicleStore(),
        settingsStore: SettingsStore = SettingsStore(),
        entitlements: any Entitlements = Stage1Entitlements()
    ) {
        self.connectionManager = connectionManager
        self.vehicleStore = vehicleStore
        self.settingsStore = settingsStore
        self.entitlements = entitlements
        self.healthCheckRunner = HealthCheckRunner(store: vehicleStore, isDemo: { settingsStore.isDemoMode })
        
        AppModel.shared = self
        
        startObservingSnapshots()
        
        // Auto-connect: Demo if chosen, else the saved adapter (only after setup).
        if settingsStore.isDemoMode {
            connectDemo(scenario: settingsStore.demoScenario)
        } else if settingsStore.setupDone, settingsStore.savedAdapterId != nil {
            connectBle()
        }
    }
    
    deinit {
        snapshotTask?.cancel()
    }
    
    // MARK: - Connection Actions
    
    /// Connects to Demo mode using the chosen scenario.
    public func connectDemo(scenario: SimulatedElm327Transport.Scenario) {
        settingsStore.isDemoMode = true
        settingsStore.demoScenario = scenario
        lastBoundFingerprint = nil
        settingsStore.resetSessionEdits()
        Task {
            await connectionManager.connectDemo(scenario: scenario)
        }
    }
    
    /// Switches the simulated vehicle scenario in real time.
    public func setDemoScenario(_ scenario: SimulatedElm327Transport.Scenario) {
        settingsStore.demoScenario = scenario
        // A result from the previous scenario no longer describes this car.
        healthCheckRunner.reset()
        lastBoundFingerprint = nil
        settingsStore.resetSessionEdits()
        Task {
            await connectionManager.setDemoScenario(scenario)
        }
    }
    
    /// Connects to a BLE adapter. With no arguments it uses the saved adapter; with none saved,
    /// the transport picks the first adapter whose name looks like an OBD adapter.
    public func connectBle(peripheralName: String? = nil, peripheralId: UUID? = nil) {
        settingsStore.isDemoMode = false
        lastBoundFingerprint = nil
        settingsStore.resetSessionEdits()
        let name = peripheralName ?? settingsStore.savedAdapterName
        let id = peripheralId ?? settingsStore.savedAdapterId.flatMap { UUID(uuidString: $0) }
        Task {
            await connectionManager.connectBle(peripheralName: name, peripheralId: id)
        }
    }
    
    /// Connects to an adapter picked from the list and remembers it.
    public func connect(to adapter: DiscoveredBleAdapter) {
        settingsStore.savedAdapterId = adapter.id.uuidString
        settingsStore.savedAdapterName = adapter.name
        connectBle(peripheralName: adapter.name, peripheralId: adapter.id)
    }
    
    /// Connects to a Wi-Fi OBD adapter (default 192.168.0.10:35000).
    public func connectWifi(host: String = "192.168.0.10", port: Int = 35000) {
        settingsStore.isDemoMode = false
        lastBoundFingerprint = nil
        settingsStore.resetSessionEdits()
        Task {
            await connectionManager.connectWifi(host: host, port: port)
        }
    }
    
    /// Toggles Demo mode on or off.
    public func toggleDemoMode() {
        if settingsStore.isDemoMode {
            settingsStore.isDemoMode = false
            connectBle()
        } else {
            connectDemo(scenario: settingsStore.demoScenario)
        }
    }
    
    /// Disconnects from current adapter or simulation.
    public func disconnect() {
        lastBoundFingerprint = nil
        settingsStore.resetSessionEdits()
        LiveActivityController.shared.end(store: vehicleStore)
        Task {
            await connectionManager.disconnect()
        }
    }
    
    /// Settings › Data › Delete all data: disconnects, forgets the car, adapter, settings and setup.
    public func deleteAllData() {
        disconnect()
        vehicleStore.clearVehicleData()
        settingsStore.deleteAllData()
    }
    
    // MARK: - Snapshot Observation
    
    private func startObservingSnapshots() {
        snapshotTask = Task { [weak self, connectionManager] in
            let snapshots = connectionManager.snapshots
            for await snapshot in snapshots {
                guard let self else { break }

                // Bind saved car profile by fingerprint once discovery completes
                if let fp = snapshot.capabilities?.fingerprint, fp != self.lastBoundFingerprint {
                    self.lastBoundFingerprint = fp
                    self.settingsStore.bindVehicle(fingerprint: fp, vin: snapshot.vin)
                } else if snapshot.phase == .disconnected {
                    self.lastBoundFingerprint = nil
                }
                
                // Update main app store on MainActor
                self.vehicleStore.update(from: snapshot)
                
                // Forward update to CarPlay template scenes
                CarPlaySceneDelegate.shared?.update(from: self.vehicleStore)
                
                // Manage Live Activity lifecycle: end immediately on NO_ECU / disconnect / ATIGN = OFF
                if snapshot.phase == .live && snapshot.ignitionOn != false {
                    if self.previousPhase != .live {
                        LiveActivityController.shared.start(
                            vehicleName: self.settingsStore.vehicleName,
                            vehicleEngine: self.settingsStore.vehicleEngine,
                            initialStore: self.vehicleStore
                        )
                    } else {
                        LiveActivityController.shared.update(from: self.vehicleStore)
                    }
                } else if snapshot.phase == .noEcu || snapshot.phase == .disconnected || snapshot.ignitionOn == false {
                    LiveActivityController.shared.end(store: self.vehicleStore)
                }
                
                self.previousPhase = snapshot.phase
            }
        }
    }
}
