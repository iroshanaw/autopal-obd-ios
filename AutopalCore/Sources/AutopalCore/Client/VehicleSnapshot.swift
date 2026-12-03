import Foundation

public enum ConnectionPhase: String, Sendable, Equatable {
    case disconnected = "DISCONNECTED"
    case connecting = "CONNECTING"
    case initializing = "INITIALIZING"
    case discovering = "DISCOVERING"
    case live = "LIVE"
    case noEcu = "NO_ECU"
}

public struct VehicleSnapshot: Sendable, Equatable {
    public var phase: ConnectionPhase
    public var adapterVersion: String?
    public var protocolId: String?
    public var isCan: Bool
    public var hintEnabled: Bool
    public var vin: String?
    public var supportedPids: Set<UInt8>
    /// Legacy-named readings (`RPM`, `COOLANT_TEMP`, …); kept until the app reads `values` (universal-car migration).
    public var readings: [String: Double]
    public var readiness: ReadinessStatus?
    public var storedDtcs: [String]
    public var pendingDtcs: [String]
    public var activeAlerts: Set<AlertId>
    public var timestampMs: Int64

    // Universal-car model (docs/CAPABILITY-MODEL.md); same field names as Android `VehicleSnapshot.kt`.
    /// What discovery found; nil before the protocol is known.
    public var capabilities: VehicleCapabilities?
    /// The four adaptive gauges, fixed for the connection; empty before LIVE.
    public var slots: [Slot]
    /// Canonical readings this car doesn't report (readings.json ids).
    public var notReported: [String]
    /// Every decoded reading by readings.json id (plus `adapterVoltageId`); implausible values are absent.
    public var values: [String: Double]
    /// Mode 0A; nil until read (or when the car doesn't answer).
    public var permanentDtcs: [String]?
    /// Mode 02 frame 0 for stored codes.
    public var freezeFrames: [FreezeFrame]
    public var codeHistory: CodeHistory?
    /// Mode 06 misfire counters; nil when the car has none or they are not read yet.
    public var misfire: MisfireCounters?
    /// Adapter `ATIGN`; nil when the adapter can't sense ignition.
    public var ignitionOn: Bool?

    public init(
        phase: ConnectionPhase = .disconnected,
        adapterVersion: String? = nil,
        protocolId: String? = nil,
        isCan: Bool = false,
        hintEnabled: Bool = false,
        vin: String? = nil,
        supportedPids: Set<UInt8> = [],
        readings: [String: Double] = [:],
        readiness: ReadinessStatus? = nil,
        storedDtcs: [String] = [],
        pendingDtcs: [String] = [],
        activeAlerts: Set<AlertId> = [],
        timestampMs: Int64 = 0,
        capabilities: VehicleCapabilities? = nil,
        slots: [Slot] = [],
        notReported: [String] = [],
        values: [String: Double] = [:],
        permanentDtcs: [String]? = nil,
        freezeFrames: [FreezeFrame] = [],
        codeHistory: CodeHistory? = nil,
        misfire: MisfireCounters? = nil,
        ignitionOn: Bool? = nil
    ) {
        self.phase = phase
        self.adapterVersion = adapterVersion
        self.protocolId = protocolId
        self.isCan = isCan
        self.hintEnabled = hintEnabled
        self.vin = vin
        self.supportedPids = supportedPids
        self.readings = readings
        self.readiness = readiness
        self.storedDtcs = storedDtcs
        self.pendingDtcs = pendingDtcs
        self.activeAlerts = activeAlerts
        self.timestampMs = timestampMs
        self.capabilities = capabilities
        self.slots = slots
        self.notReported = notReported
        self.values = values
        self.permanentDtcs = permanentDtcs
        self.freezeFrames = freezeFrames
        self.codeHistory = codeHistory
        self.misfire = misfire
        self.ignitionOn = ignitionOn
    }

    /// Value shown in a slot, or nil ("—").
    public func slotValue(_ slot: Slot) -> Double? {
        slot.readingId.flatMap { values[$0] }
    }

    /// Sets a reading by readings.json id, mirrored under its legacy name when it has one.
    mutating func setValue(_ id: String, _ value: Double) {
        values[id] = value
        if let name = PidCatalog.legacyName(forReadingId: id) { readings[name] = value }
    }

    mutating func clearValue(_ id: String) {
        values[id] = nil
        if let name = PidCatalog.legacyName(forReadingId: id) { readings[name] = nil }
    }
}
