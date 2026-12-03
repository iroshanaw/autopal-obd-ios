import SwiftUI
import WidgetKit
import AutopalCore

/// Presentation severity for UI badges and card styling.
public enum VerdictSeverity: Sendable, Equatable {
    case healthy
    case attention
    case critical
    case notConnected
}

/// Overall vehicle health verdict (UI_DESIGN-iOS §1 & §4).
public enum HealthVerdict: String, Sendable, Equatable {
    case healthy = "HEALTHY"
    case serviceSoon = "SERVICE_SOON"
    case stopAndCheck = "STOP_AND_CHECK"
    case notConnected = "NOT_CONNECTED"
    
    public var title: String {
        switch self {
        case .healthy: return "Healthy"
        case .serviceSoon: return "Service soon"
        case .stopAndCheck: return "Stop and check"
        case .notConnected: return "Not connected"
        }
    }
    
    public var severity: VerdictSeverity {
        switch self {
        case .healthy: return .healthy
        case .serviceSoon: return .attention
        case .stopAndCheck: return .critical
        case .notConnected: return .notConnected
        }
    }
    
    public var badgeLabel: String {
        switch self {
        case .healthy: return "HEALTHY"
        case .serviceSoon: return "ATTENTION"
        case .stopAndCheck: return "STOP"
        case .notConnected: return "OFFLINE"
        }
    }
}

/// Main observable store holding live vehicle readings and state.
/// Observed by UI views, CarPlay, and the Live Activity controller.
@Observable
@MainActor
public final class VehicleStore {
    public var phase: ConnectionPhase = .disconnected
    public var readings: [String: Double] = [:]
    public var activeAlerts: [AlertItem] = []
    public var storedDtcs: [String] = []
    public var pendingDtcs: [String] = []
    public var readiness: ReadinessStatus?
    public var vin: String?
    public var protocolName: String?
    public var elmVersion: String?
    public var adapterVoltage: Double?
    public var lastUpdated: Date?
    public var verdict: HealthVerdict = .notConnected

    // Universal-car model (docs/CAPABILITY-MODEL.md)
    public var capabilities: VehicleCapabilities?
    public var slots: [Slot] = []
    public var notReported: [String] = []
    public var values: [String: Double] = [:]
    public var permanentDtcs: [String]?
    public var freezeFrames: [FreezeFrame] = []
    public var codeHistory: CodeHistory?
    public var misfire: MisfireCounters?
    public var ignitionOn: Bool?
    
    private let appGroupSuite: String
    private var previousVerdict: HealthVerdict = .notConnected
    private var previousAlertCount: Int = 0
    private var lastWidgetReload: Date = .distantPast
    
    public init(appGroupSuite: String = "group.com.obdla.app") {
        self.appGroupSuite = appGroupSuite
    }
    
    // MARK: - Computed Properties for UI
    
    public var isLive: Bool { phase == .live }
    public var isNoEcu: Bool { phase == .noEcu }
    public var isConnected: Bool { phase != .disconnected }
    
    public var rpm: Double? { readings["RPM"] ?? values["rpm"] }
    public var engineRpm: Double? { rpm }
    public var speed: Double? { readings["SPEED"] ?? values["speed"] }
    public var coolantTemp: Double? { readings["COOLANT_TEMP"] ?? values["coolant"] }
    public var coolantTempC: Double? { coolantTemp }
    public var intakeTemp: Double? { readings["INTAKE_TEMP"] ?? values["intake_air"] }
    public var batteryVoltage: Double? {
        readings["CONTROL_MODULE_VOLTAGE"]
            ?? values["module_voltage"]
            ?? readings["ADAPTER_VOLTAGE"]
            ?? values[adapterVoltageId]
            ?? adapterVoltage
    }
    public var fuelLevel: Double? { readings["FUEL_LEVEL"] ?? values["fuel_level"] }
    public var engineLoad: Double? { readings["ENGINE_LOAD"] ?? values["load"] }
    public var throttle: Double? { readings["THROTTLE"] ?? values["throttle"] }
    public var stft: Double? { readings["SHORT_FUEL_TRIM_B1"] ?? values["stft_b1"] }
    public var ltft: Double? { readings["LONG_FUEL_TRIM_B1"] ?? values["ltft_b1"] }
    public var maf: Double? { readings["MAF"] ?? values["maf"] }

    /// Finds the connection-locked adaptive slot for `kind`, or nil before LIVE.
    public func slot(for kind: SlotKind) -> Slot? {
        slots.first { $0.kind == kind }
    }

    /// Current numeric value for `slot`, falling back cleanly through legacy reading keys.
    public func slotValue(_ slot: Slot) -> Double? {
        guard let id = slot.readingId else { return nil }
        if let v = values[id] { return v }
        if let legacy = PidCatalog.legacyName(forReadingId: id), let v = readings[legacy] { return v }
        if id == adapterVoltageId { return batteryVoltage }
        return nil
    }
    
    /// Most critical alert currently active, if any.
    /// Same rule as Android `AlertMuteController`: "Mute" and "Driving alerts" off hide WARNINGS only.
    /// Critical alerts always show. The verdict is not affected.
    public var primaryAlert: AlertItem? {
        if let critical = activeAlerts.first(where: { $0.severity == .critical }) {
            return critical
        }
        let defaults = UserDefaults(suiteName: appGroupSuite)
        if let mutedUntil = defaults?.object(forKey: "alertsMutedUntil") as? Date, mutedUntil > Date() {
            return nil
        }
        let warningsEnabled = defaults?.object(forKey: "drivingAlertsEnabled") as? Bool ?? true
        guard warningsEnabled else { return nil }
        return activeAlerts.first(where: { $0.severity == .warning })
    }
    
    /// Clears everything read from the car ("Delete all data").
    public func clearVehicleData() {
        phase = .disconnected
        readings = [:]
        activeAlerts = []
        storedDtcs = []
        pendingDtcs = []
        readiness = nil
        vin = nil
        protocolName = nil
        elmVersion = nil
        adapterVoltage = nil
        lastUpdated = nil
        verdict = .notConnected
        capabilities = nil
        slots = []
        notReported = []
        values = [:]
        permanentDtcs = nil
        freezeFrames = []
        codeHistory = nil
        misfire = nil
        ignitionOn = nil
    }
    
    // MARK: - Update from Core Snapshot
    
    public func update(from snapshot: VehicleSnapshot) {
        self.phase = snapshot.phase
        self.readings = snapshot.readings
        self.activeAlerts = snapshot.activeAlerts.map(AlertItem.init)
        self.storedDtcs = snapshot.storedDtcs
        self.pendingDtcs = snapshot.pendingDtcs
        self.readiness = snapshot.readiness
        self.vin = snapshot.vin
        self.protocolName = snapshot.protocolId
        self.elmVersion = snapshot.adapterVersion
        self.adapterVoltage = snapshot.values[adapterVoltageId] ?? snapshot.readings["ADAPTER_VOLTAGE"]
        self.capabilities = snapshot.capabilities
        self.slots = snapshot.slots
        self.notReported = snapshot.notReported
        self.values = snapshot.values
        self.permanentDtcs = snapshot.permanentDtcs
        self.freezeFrames = snapshot.freezeFrames
        self.codeHistory = snapshot.codeHistory
        self.misfire = snapshot.misfire
        self.ignitionOn = snapshot.ignitionOn
        self.lastUpdated = Date()
        
        self.verdict = computeVerdict()
        writeSharedSnapshot()
    }
    
    private func computeVerdict() -> HealthVerdict {
        guard phase != .disconnected else {
            return .notConnected
        }
        if phase == .noEcu {
            return .notConnected
        }
        
        // Critical alerts or misfire codes
        if activeAlerts.contains(where: { $0.severity == .critical }) {
            return .stopAndCheck
        }
        // Warning alerts or any stored DTCs
        if activeAlerts.contains(where: { $0.severity == .warning }) || !storedDtcs.isEmpty {
            return .serviceSoon
        }
        
        return .healthy
    }
    
    // MARK: - Shared Snapshot for Widgets
    
    private func writeSharedSnapshot() {
        let savedVehicleName = UserDefaults(suiteName: appGroupSuite)?.string(forKey: "vehicleName") ?? SettingsStore.defaultVehicleName

        let slot4 = slot(for: .fuel)
        let slot4Id: String?
        let slot4Title: String?
        let slot4Value: Double?
        let slot4Unit: String?
        let slot4IsFuel: Bool

        if let slot4 {
            if let id = slot4.readingId {
                slot4Id = id
                slot4Title = slot4.title
                slot4Value = slotValue(slot4)
                slot4Unit = ReadingRegistry.shared.byId(id)?.unit
                slot4IsFuel = slot4.isFuelSource
            } else {
                // Car has no slot 4 candidate at all: never claim "Fuel"
                slot4Id = nil
                slot4Title = nil
                slot4Value = nil
                slot4Unit = nil
                slot4IsFuel = false
            }
        } else if let fuel = fuelLevel {
            slot4Id = "fuel_level"
            slot4Title = "Fuel"
            slot4Value = fuel
            slot4Unit = "%"
            slot4IsFuel = true
        } else {
            slot4Id = nil
            slot4Title = nil
            slot4Value = nil
            slot4Unit = nil
            slot4IsFuel = false
        }

        let snapshot = SharedSnapshot(
            vehicleName: savedVehicleName,
            verdictTitle: verdict.title,
            verdictSeverity: verdict.severity == .healthy ? "healthy" : (verdict.severity == .attention ? "warning" : (verdict.severity == .critical ? "critical" : "notConnected")),
            coolantTempC: coolantTemp,
            batteryVoltage: batteryVoltage,
            fuelLevel: slot4IsFuel ? slot4Value : nil,
            slot4Id: slot4Id,
            slot4Title: slot4Title,
            slot4Value: slot4Value,
            slot4Unit: slot4Unit,
            slot4IsFuel: slot4IsFuel,
            alertHeadline: primaryAlert?.headline,
            timestamp: .now
        )
        snapshot.write()
        
        // Reload widget timeline when verdict or alert changes, or on first reading / every 60 seconds
        let now = Date()
        if verdict != previousVerdict || activeAlerts.count != previousAlertCount || now.timeIntervalSince(lastWidgetReload) >= 60.0 {
            previousVerdict = verdict
            previousAlertCount = activeAlerts.count
            lastWidgetReload = now
            WidgetCenter.shared.reloadTimelines(ofKind: "VehicleHealthWidget")
        }
    }
}
