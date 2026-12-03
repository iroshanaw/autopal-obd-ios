import SwiftUI
import AutopalCore

/// #Previews for every designed state in both themes (UI_DESIGN-iOS §10), named after the design PNGs
/// in docs/design/screens/ so each preview can be compared with its board.
/// Values are fixture values (coolant 114 °C, P0420 …), previews only.
@MainActor
enum PreviewFixtures {
    static let fullCarMode01: Set<String> = [
        "01", "03", "04", "05", "06", "07", "0A", "0B", "0C", "0D", "0F",
        "10", "11", "1F", "2F", "30", "31", "42", "46", "51", "5C"
    ]

    /// Capability set matching `petrol-can11-nofuel-novin.elm` (34 PIDs, no 012F, no 0110, no VIN, 3 cyls).
    static let noFuelNoVinMode01: Set<String> = [
        "01", "03", "04", "05", "06", "07", "0B", "0C", "0D", "0E", "0F", "11",
        "13", "15", "1C", "1F", "21", "23", "2E", "30", "31", "33", "3C", "3E",
        "41", "42", "44", "45", "46", "47", "49", "4D", "4E", "51"
    ]

    static func model(
        phase: ConnectionPhase = .live,
        coolant: Double = 88,
        alerts: [AlertId] = [],
        stored: [String] = [],
        pending: [String] = [],
        permanent: [String]? = nil,
        freezeFrames: [FreezeFrame] = [],
        codeHistory: CodeHistory? = nil,
        misfire: MisfireCounters? = nil,
        cylinders: Int? = nil,
        vin: String? = "1HGCM82633A004352",
        mode01: Set<String> = fullCarMode01,
        ecuName: String? = nil,
        calibrationIds: [String] = [],
        setupDone: Bool = true,
        evaluateHealthCheck: Bool = false
    ) -> AppModel {
        let suite = "obdla.previews"
        let defaults = UserDefaults(suiteName: suite)
        defaults?.set(false, forKey: "isDemoMode")
        defaults?.set(setupDone, forKey: "setupDone")
        let settings = SettingsStore(suiteName: suite)
        settings.vehicleName = "My car"
        settings.vehicleYear = ""
        settings.vehicleEngine = ""
        settings.savedAdapterName = "Obdla Link"
        let model = AppModel(vehicleStore: VehicleStore(appGroupSuite: suite), settingsStore: settings)
        let store = model.vehicleStore
        store.phase = phase
        if phase == .live {
            var legacyReadings: [String: Double] = [
                "RPM": 2350,
                "COOLANT_TEMP": coolant,
                "CONTROL_MODULE_VOLTAGE": 14.1,
                "SPEED": 0,
                "SHORT_FUEL_TRIM_B1": 0.8,
                "LONG_FUEL_TRIM_B1": 3.1,
                "INTAKE_TEMP": 31,
                "ENGINE_LOAD": 28,
                "THROTTLE": 16
            ]
            var idValues: [String: Double] = [
                "rpm": 2350,
                "coolant": coolant,
                "module_voltage": 14.1,
                "speed": 0,
                "stft_b1": 0.8,
                "ltft_b1": 3.1,
                "intake_air": 31,
                "load": 28,
                "throttle": 16,
                "map": 33,
                "ambient": 25
            ]
            if mode01.contains("2F") {
                legacyReadings["FUEL_LEVEL"] = 48
                idValues["fuel_level"] = 48
            }
            if mode01.contains("10") {
                legacyReadings["MAF"] = 5.4
                idValues["maf"] = 5.4
            }
            store.readings = legacyReadings
            store.values = idValues
            store.elmVersion = "ELM327 v1.5"
            store.protocolName = "6"
            store.vin = vin
            let resolvedFp = Fingerprint.of(
                vin: vin,
                protocol: "6",
                responderIds: ["7E8"],
                mode01: mode01,
                calibrationIds: calibrationIds
            )
            store.capabilities = VehicleCapabilities(
                adapter: AdapterCapabilities(version: "ELM327 v1.5", supportsRV: true, supportsIGN: true, supportsMultiPid: true, measuredRateHz: 11.4),
                protocol: "6",
                isCan: true,
                ecuCount: calibrationIds.isEmpty ? 1 : 9,
                mode01: mode01,
                mode02: ["02", "04", "05", "06", "07", "0C", "0D"],
                mode06: ["A1", "A2", "A3", "A4"],
                mode09: vin == nil ? ["04", "0A"] : ["02", "04", "0A"],
                cylinders: cylinders,
                identity: VehicleIdentity(vin: vin, calibrationIds: calibrationIds, ecuName: ecuName),
                responderIds: ["7E8"],
                fingerprint: resolvedFp,
                discoveryComplete: true
            )
            store.slots = SlotResolver.resolve(mode01: mode01)
            store.notReported = SlotResolver.notReported(mode01: mode01)
            store.lastUpdated = Date().addingTimeInterval(-40)
        }
        if phase == .noEcu { store.adapterVoltage = 12.4 }
        store.activeAlerts = alerts.map(AlertItem.init)
        store.storedDtcs = stored
        store.pendingDtcs = pending
        store.permanentDtcs = permanent
        store.freezeFrames = freezeFrames
        store.codeHistory = codeHistory
        store.misfire = misfire
        if phase == .live {
            store.readiness = ReadinessStatus(
                milOn: !stored.isEmpty,
                dtcCount: stored.count,
                engine: .spark,
                available: [.misfire, .fuelSystem, .components, .catalyst, .evap, .o2Sensor, .o2Heater, .egr],
                incomplete: [.evap]
            )
        }
        store.verdict = alerts.contains(.coolantCritical) ? .stopAndCheck
            : (!alerts.isEmpty || !stored.isEmpty) ? .serviceSoon
            : phase == .live ? .healthy : .notConnected
        if evaluateHealthCheck {
            model.healthCheckRunner.evaluatePreviewNow()
        }
        return model
    }

    static func noFuelNoVin(
        coolant: Double = 88,
        alerts: [AlertId] = [],
        stored: [String] = [],
        pending: [String] = [],
        permanent: [String]? = [],
        freezeFrames: [FreezeFrame] = [],
        codeHistory: CodeHistory? = CodeHistory(distanceSinceClearKm: 7934, warmupsSinceClear: 255, incompleteMonitors: 1, permanentCodes: 0),
        misfire: MisfireCounters? = MisfireCounters(cylinders: [
            CylinderMisfire(cylinder: 1, last10DrivesAverage: 0, thisDrive: 0),
            CylinderMisfire(cylinder: 2, last10DrivesAverage: 0, thisDrive: 0),
            CylinderMisfire(cylinder: 3, last10DrivesAverage: 0, thisDrive: 0)
        ]),
        setupDone: Bool = true,
        evaluateHealthCheck: Bool = false
    ) -> AppModel {
        model(
            phase: .live,
            coolant: coolant,
            alerts: alerts,
            stored: stored,
            pending: pending,
            permanent: permanent,
            freezeFrames: freezeFrames,
            codeHistory: codeHistory,
            misfire: misfire,
            cylinders: 3,
            vin: nil,
            mode01: noFuelNoVinMode01,
            ecuName: "ECM-EngineControl",
            calibrationIds: ["97R13400", "A2001000", "D42HC42"],
            setupDone: setupDone,
            evaluateHealthCheck: evaluateHealthCheck
        )
    }

    static let sampleFreezeFrame = FreezeFrame(
        dtc: "P0420",
        values: [
            "speed": 64,
            "rpm": 2150,
            "coolant": 91,
            "load": 42,
            "stft_b1": 1.6,
            "ltft_b1": 4.7
        ]
    )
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

// MARK: - iPhone boards (Full car capability set)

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
    PreviewHost(model: PreviewFixtures.model(evaluateHealthCheck: true), scheme: .dark) { HealthCheckView() }
}
#Preview("ios-HealthCheck-light") {
    PreviewHost(model: PreviewFixtures.model(evaluateHealthCheck: true), scheme: .light) { HealthCheckView() }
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

// MARK: - Universal-car boards (`petrol-can11-nofuel-novin` capability set)

#Preview("ios-Home-NoFuel-dark") {
    PreviewHost(model: PreviewFixtures.noFuelNoVin(), scheme: .dark) { MainTabView() }
}
#Preview("ios-Home-NoFuel-light") {
    PreviewHost(model: PreviewFixtures.noFuelNoVin(), scheme: .light) { MainTabView() }
}
#Preview("ios-HealthCheck-NoFuel-dark") {
    PreviewHost(model: PreviewFixtures.noFuelNoVin(evaluateHealthCheck: true), scheme: .dark) { HealthCheckView() }
}
#Preview("ios-HealthCheck-NoFuel-light") {
    PreviewHost(model: PreviewFixtures.noFuelNoVin(evaluateHealthCheck: true), scheme: .light) { HealthCheckView() }
}
#Preview("ios-Faults-History-dark") {
    PreviewHost(
        model: PreviewFixtures.noFuelNoVin(
            stored: ["P0420"],
            pending: ["P0171"],
            permanent: ["P0420"],
            freezeFrames: [PreviewFixtures.sampleFreezeFrame],
            codeHistory: CodeHistory(distanceSinceClearKm: 40, warmupsSinceClear: 2, incompleteMonitors: 2, permanentCodes: 1),
            misfire: MisfireCounters(cylinders: [
                CylinderMisfire(cylinder: 1, last10DrivesAverage: 0, thisDrive: 0),
                CylinderMisfire(cylinder: 2, last10DrivesAverage: 4, thisDrive: 1),
                CylinderMisfire(cylinder: 3, last10DrivesAverage: 0, thisDrive: 0)
            ])
        ),
        scheme: .dark
    ) { FaultsView() }
}
#Preview("ios-FaultDetail-dark") {
    PreviewHost(
        model: PreviewFixtures.noFuelNoVin(
            stored: ["P0420"],
            freezeFrames: [PreviewFixtures.sampleFreezeFrame]
        ),
        scheme: .dark
    ) {
        NavigationStack {
            FaultDetailView(code: "P0420", kind: .stored)
        }
    }
}
#Preview("ios-FaultDetail-light") {
    PreviewHost(
        model: PreviewFixtures.noFuelNoVin(
            stored: ["P0420"],
            freezeFrames: [PreviewFixtures.sampleFreezeFrame]
        ),
        scheme: .light
    ) {
        NavigationStack {
            FaultDetailView(code: "P0420", kind: .stored)
        }
    }
}
#Preview("ios-VehicleDetails-dark") {
    PreviewHost(model: PreviewFixtures.noFuelNoVin(), scheme: .dark) {
        NavigationStack { VehicleDetailsView() }
    }
}
#Preview("ios-VehicleDetails-light") {
    PreviewHost(model: PreviewFixtures.noFuelNoVin(), scheme: .light) {
        NavigationStack { VehicleDetailsView() }
    }
}

// MARK: - Setup boards

#Preview("ios-setup-Welcome-dark") {
    PreviewHost(model: PreviewFixtures.model(phase: .disconnected, setupDone: false), scheme: .dark) { SetupFlowView() }
}
#Preview("ios-setup-Welcome-light") {
    PreviewHost(model: PreviewFixtures.model(phase: .disconnected, setupDone: false), scheme: .light) { SetupFlowView() }
}
#Preview("ios-setup-Car-NoVin-dark") {
    PreviewHost(model: PreviewFixtures.noFuelNoVin(setupDone: false), scheme: .dark) {
        SetupFlowView(initialStep: .car)
    }
}
#Preview("ios-setup-Car-dark") {
    PreviewHost(model: PreviewFixtures.model(setupDone: false), scheme: .dark) {
        SetupFlowView(initialStep: .car)
    }
}

// MARK: - iPhone Duo width variants (both capability sets)

#Preview("ios-duo-SplitView-NoFuel-dark", traits: .fixedLayout(width: 280, height: 780)) {
    PreviewHost(model: PreviewFixtures.noFuelNoVin(), scheme: .dark) {
        HomeView(selectedTab: .constant(0))
    }
}
#Preview("ios-duo-Folded-NoFuel-dark", traits: .fixedLayout(width: 393, height: 852)) {
    PreviewHost(model: PreviewFixtures.noFuelNoVin(), scheme: .dark) {
        MainTabView()
    }
}
#Preview("ios-duo-Unfolded-NoFuel-dark", traits: .fixedLayout(width: 672, height: 852)) {
    PreviewHost(model: PreviewFixtures.noFuelNoVin(), scheme: .dark) {
        MainTabView()
    }
}
#Preview("ios-duo-Landscape-NoFuel-dark", traits: .fixedLayout(width: 960, height: 672)) {
    PreviewHost(model: PreviewFixtures.noFuelNoVin(), scheme: .dark) {
        MainTabView()
    }
}

