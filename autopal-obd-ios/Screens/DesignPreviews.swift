import SwiftUI
import AutopalCore

/// #Previews for every designed state in both themes (UI_DESIGN-iOS §10), named after the design PNGs
/// in docs/design/screens/ so each preview can be compared with its board.
/// Values are the design's fixture values (Toyota Wigo, coolant 114 °C, P0420 …), previews only.
@MainActor
enum PreviewFixtures {
    static func model(
        phase: ConnectionPhase = .live,
        coolant: Double = 88,
        alerts: [AlertId] = [],
        stored: [String] = [],
        pending: [String] = [],
        setupDone: Bool = true
    ) -> AppModel {
        let suite = "obdla.previews"
        let defaults = UserDefaults(suiteName: suite)
        defaults?.set(false, forKey: "isDemoMode")
        defaults?.set(setupDone, forKey: "setupDone")
        let settings = SettingsStore(suiteName: suite)
        settings.vehicleName = "Toyota Wigo"
        settings.vehicleYear = "2025"
        settings.vehicleEngine = "1.0 L"
        settings.savedAdapterName = "IOS-VLINK"
        let model = AppModel(vehicleStore: VehicleStore(appGroupSuite: suite), settingsStore: settings)
        let store = model.vehicleStore
        store.phase = phase
        if phase == .live {
            store.readings = [
                "RPM": 2350, "COOLANT_TEMP": coolant, "CONTROL_MODULE_VOLTAGE": 14.1,
                "FUEL_LEVEL": 48, "SPEED": 0, "LONG_FUEL_TRIM_B1": 3.1, "INTAKE_TEMP": 31
            ]
            store.elmVersion = "ELM327 v1.5"
            store.protocolName = "ISO 15765-4 (CAN 11/500)"
            store.vin = "MHFXX0000PREVIEW1"
            store.lastUpdated = Date().addingTimeInterval(-40)
        }
        if phase == .noEcu { store.adapterVoltage = 12.4 }
        store.activeAlerts = alerts.map(AlertItem.init)
        store.storedDtcs = stored
        store.pendingDtcs = pending
        if phase == .live {
            store.readiness = ReadinessStatus(
                milOn: !stored.isEmpty, dtcCount: stored.count, engine: .spark,
                available: [.misfire, .fuelSystem, .components, .catalyst, .evap, .o2Sensor, .o2Heater, .egr],
                incomplete: [.evap]
            )
        }
        store.verdict = alerts.contains(.coolantCritical) ? .stopAndCheck
            : (!alerts.isEmpty || !stored.isEmpty) ? .serviceSoon
            : phase == .live ? .healthy : .notConnected
        return model
    }
}

private struct PreviewHost<Content: View>: View {
    let model: AppModel
    let scheme: ColorScheme
    @ViewBuilder let content: () -> Content
    var body: some View {
        content()
            .environment(model)
            .preferredColorScheme(scheme)
    }
}

// MARK: - iPhone boards

#Preview("ios-Home-dark") {
    PreviewHost(model: PreviewFixtures.model(), scheme: .dark) { MainTabView() }
}
#Preview("ios-Home-light") {
    PreviewHost(model: PreviewFixtures.model(), scheme: .light) { MainTabView() }
}
#Preview("ios-Home-Warning-dark") {
    PreviewHost(model: PreviewFixtures.model(coolant: 114, alerts: [.coolantHigh]), scheme: .dark) { MainTabView() }
}
#Preview("ios-Home-Warning-light") {
    PreviewHost(model: PreviewFixtures.model(coolant: 114, alerts: [.coolantHigh]), scheme: .light) { MainTabView() }
}
#Preview("ios-Home-Disconnected-dark") {
    PreviewHost(model: PreviewFixtures.model(phase: .disconnected), scheme: .dark) { MainTabView() }
}
#Preview("ios-HealthCheck-dark") {
    PreviewHost(model: PreviewFixtures.model(), scheme: .dark) { HealthCheckView() }
}
#Preview("ios-HealthCheck-light") {
    PreviewHost(model: PreviewFixtures.model(), scheme: .light) { HealthCheckView() }
}
#Preview("ios-Faults-dark") {
    PreviewHost(model: PreviewFixtures.model(stored: ["P0420", "P0133"], pending: ["P0171"]), scheme: .dark) { FaultsView() }
}
#Preview("ios-Faults-light") {
    PreviewHost(model: PreviewFixtures.model(stored: ["P0420", "P0133"], pending: ["P0171"]), scheme: .light) { FaultsView() }
}
#Preview("ios-Settings-dark") {
    PreviewHost(model: PreviewFixtures.model(), scheme: .dark) { SettingsView() }
}
#Preview("ios-Settings-light") {
    PreviewHost(model: PreviewFixtures.model(), scheme: .light) { SettingsView() }
}
#Preview("ios-Adapter-dark") {
    PreviewHost(model: PreviewFixtures.model(), scheme: .dark) { NavigationStack { AdapterSetupView() } }
}
#Preview("ios-Adapter-light") {
    PreviewHost(model: PreviewFixtures.model(), scheme: .light) { NavigationStack { AdapterSetupView() } }
}
#Preview("ios-NoEngine-dark") {
    PreviewHost(model: PreviewFixtures.model(phase: .noEcu), scheme: .dark) { EngineOffView() }
}
#Preview("ios-NoEngine-light") {
    PreviewHost(model: PreviewFixtures.model(phase: .noEcu), scheme: .light) { EngineOffView() }
}
#Preview("ios-TrafficLog-dark") {
    PreviewHost(model: PreviewFixtures.model(), scheme: .dark) { NavigationStack { TrafficLogView() } }
}
#Preview("ios-TrafficLog-light") {
    PreviewHost(model: PreviewFixtures.model(), scheme: .light) { NavigationStack { TrafficLogView() } }
}

// MARK: - Setup boards (Welcome; later steps need the flow, run it in the simulator)

#Preview("ios-setup-Welcome-dark") {
    PreviewHost(model: PreviewFixtures.model(phase: .disconnected, setupDone: false), scheme: .dark) { SetupFlowView() }
}
#Preview("ios-setup-Welcome-light") {
    PreviewHost(model: PreviewFixtures.model(phase: .disconnected, setupDone: false), scheme: .light) { SetupFlowView() }
}
