import Foundation

/// One-tap health check — the shared design (ios-HealthCheck / phone-HealthCheck PNGs), ARCHITECTURE-iOS §5.7.
/// Line-for-line the same as Android `core/HealthCheck.kt`; change both together (docs/PARITY.md).
///
/// Six checks, in this order: Fault codes · Readiness & code history · Battery and charging · Cooling ·
/// Fuel mixture · Misfires (or Sensors live check when the car has no misfire counters). Parked, engine idling, ~60 s.
/// Never invents a value: a missing reading gives `.unavailable` ("Not reported by this car"), not a default,
/// and never changes the verdict.
public enum CheckItem: String, Sendable, CaseIterable, Equatable {
    case faultCodes, readiness, charging, cooling, fuelMixture, sensors, misfires
}

public enum CheckLevel: String, Sendable, Equatable { case ok, warning, critical, unavailable }

public enum CheckReason: String, Sendable, Equatable {
    case normal, noData
    case codesStored, codesPending, misfireCode
    case monitorsIncomplete, clearedRecently
    case misfiresCounted
    case chargingNormal, chargingLow, chargingHigh, batteryOkEngineOff, batteryLow
    case warmingUp, coolantHigh, coolantCritical, coolantRising
    case engineNotWarm, trimOutOfRange, totalTrimOutOfRange
    case someNotResponding
}

public struct CheckOutcome: Sendable, Equatable {
    public let item: CheckItem
    public let level: CheckLevel
    public let reason: CheckReason
    /// Main value in core units: count, V, °C, %; nil if none.
    public let value: Double?
    /// Second number where the design shows "x of y".
    public let total: Int?
    /// Fault codes (stored first) or incomplete monitor / missing sensor names / misfiring cylinder numbers.
    public let items: [String]
    /// Second number for the detail line: readiness = km since codes were last cleared
    /// ("codes last cleared 7,934 km ago"); misfires = cylinder count ("3 cylinders"). Nil when unknown.
    public let secondaryValue: Double?

    public init(_ item: CheckItem, _ level: CheckLevel, _ reason: CheckReason,
                value: Double? = nil, total: Int? = nil, items: [String] = [], secondaryValue: Double? = nil) {
        self.item = item; self.level = level; self.reason = reason
        self.value = value; self.total = total; self.items = items; self.secondaryValue = secondaryValue
    }
}

/// Named `HealthCheckVerdict` (not `HealthVerdict`) because the app target already has a `HealthVerdict`.
public enum HealthCheckVerdict: String, Sendable, Equatable { case healthy, serviceSoon, stopSafely, incomplete }

public struct HealthCheckResult: Sendable, Equatable {
    public let verdict: HealthCheckVerdict
    public let outcomes: [CheckOutcome]
    public let liveSampleCount: Int

    /// The outcome for `item`; `.unavailable` when the result has no such row (row 6 is either misfires or sensors).
    public func outcome(_ item: CheckItem) -> CheckOutcome {
        outcomes.first { $0.item == item } ?? CheckOutcome(item, .unavailable, .noData)
    }
    /// Items that need a mechanic ("2 items need a mechanic in the next few weeks").
    public var attentionCount: Int { outcomes.filter { $0.level == .warning || $0.level == .critical }.count }
}

public enum HealthCheck {
    public static let sampleWindowMs: Int64 = 60_000
    public static let sampleIntervalMs: Int64 = 1_000

    // Shared limits (AlertRule.swift / Android AlertEngine, owner decision 1 Dec 2026)
    public static let engineRunningRpm = 400.0
    public static let chargingLowV = 13.0      // running, at or below
    public static let chargingHighV = 15.2     // running, at or above
    public static let batteryLowV = 12.0       // engine off, below
    public static let coolantWarnC = 112.0
    public static let coolantCriticalC = 118.0
    public static let engineWarmC = 80.0
    public static let coolantRiseC = 3.0
    public static let ltftWarnPct = 10.0
    public static let totalTrimWarnPct = 25.0

    /// Reading keys counted by "Sensors live check" (everything the poller can report, except adapter voltage).
    static let sensorKeys = ["RPM", "SPEED", "COOLANT_TEMP", "INTAKE_TEMP", "OIL_TEMP", "AMBIENT_TEMP", "THROTTLE",
                             "ENGINE_LOAD", "SHORT_FUEL_TRIM_B1", "LONG_FUEL_TRIM_B1", "MAF", "FUEL_PRESSURE",
                             "FUEL_LEVEL", "CONTROL_MODULE_VOLTAGE"]

    /// The six rows when the car has no misfire counters (row 6 = Sensors live check).
    public static let rowsWithoutMisfire: [CheckItem] = [.faultCodes, .readiness, .charging, .cooling, .fuelMixture, .sensors]

    /// The six rows for a car with misfire counters (row 6 = Misfires).
    public static let rowsWithMisfire: [CheckItem] = [.faultCodes, .readiness, .charging, .cooling, .fuelMixture, .misfires]

    /// Rows for a car with `cylinders` (nil = no misfire counters).
    public static func rows(cylinders: Int?) -> [CheckItem] { cylinders != nil ? rowsWithMisfire : rowsWithoutMisfire }

    public static func isMisfire(_ code: String) -> Bool {
        guard code.count == 5, code.hasPrefix("P03"), let n = Int(code.dropFirst(3)) else { return false }
        return (0...12).contains(n)
    }

    public static func evaluate(_ samples: [VehicleSnapshot]) -> HealthCheckResult {
        let live = samples.filter { $0.phase == .live }
        guard let last = live.last else {
            return HealthCheckResult(verdict: .incomplete,
                                     outcomes: rowsWithoutMisfire.map { CheckOutcome($0, .unavailable, .noData) },
                                     liveSampleCount: 0)
        }
        func values(_ key: String) -> [Double] { live.compactMap { $0.readings[key] } }
        let rpms = values("RPM")
        let running = !rpms.isEmpty && rpms.reduce(0, +) / Double(rpms.count) > engineRunningRpm
        let coolants = values("COOLANT_TEMP")
        let volts = live.compactMap { $0.readings["CONTROL_MODULE_VOLTAGE"] ?? $0.readings["ADAPTER_VOLTAGE"] }
        let avgVolts = volts.isEmpty ? nil : volts.reduce(0, +) / Double(volts.count)

        // 1. Fault codes
        let stored = last.storedDtcs, pending = last.pendingDtcs
        let faults: CheckOutcome
        if stored.contains(where: isMisfire) {
            faults = CheckOutcome(.faultCodes, .critical, .misfireCode, value: Double(stored.count + pending.count), items: stored + pending)
        } else if !stored.isEmpty {
            faults = CheckOutcome(.faultCodes, .warning, .codesStored, value: Double(stored.count + pending.count), items: stored + pending)
        } else if !pending.isEmpty {
            faults = CheckOutcome(.faultCodes, .ok, .codesPending, value: Double(pending.count), items: pending)
        } else {
            faults = CheckOutcome(.faultCodes, .ok, .normal, value: 0)
        }

        // 2. Readiness & code history (information, not a fault: normal after a battery disconnect).
        //    "Service soon" only when the codes were cleared recently AND monitors are still incomplete (CM §5).
        let readiness: CheckOutcome
        let rs = last.readiness.flatMap { $0.available.isEmpty ? nil : $0 }
        let history = last.codeHistory
        if rs == nil && history == nil {
            readiness = CheckOutcome(.readiness, .unavailable, .noData)
        } else {
            let incomplete = rs?.incomplete ?? []
            let clearedRecently = history?.clearedRecently == true
            let reason: CheckReason = clearedRecently ? .clearedRecently : (incomplete.isEmpty ? .normal : .monitorsIncomplete)
            readiness = CheckOutcome(.readiness, clearedRecently && !incomplete.isEmpty ? .warning : .ok, reason,
                                     value: rs.map { Double(Set($0.available).subtracting($0.incomplete).count) },
                                     total: rs.map { Set($0.available).count },
                                     items: incomplete.map(\.rawValue),
                                     secondaryValue: history?.distanceSinceClearKm)
        }

        // 3. Battery and charging
        let charging: CheckOutcome
        if let avg = avgVolts, let maxV = volts.max() {
            if running && maxV >= chargingHighV { charging = CheckOutcome(.charging, .critical, .chargingHigh, value: maxV) }
            else if running && avg <= chargingLowV { charging = CheckOutcome(.charging, .warning, .chargingLow, value: avg) }
            else if running { charging = CheckOutcome(.charging, .ok, .chargingNormal, value: avg) }
            else if avg < batteryLowV { charging = CheckOutcome(.charging, .warning, .batteryLow, value: avg) }
            else { charging = CheckOutcome(.charging, .ok, .batteryOkEngineOff, value: avg) }
        } else {
            charging = CheckOutcome(.charging, .unavailable, .noData)
        }

        // 4. Cooling
        let cooling: CheckOutcome
        if let maxC = coolants.max(), let first = coolants.first, let lastC = coolants.last {
            if maxC >= coolantCriticalC { cooling = CheckOutcome(.cooling, .critical, .coolantCritical, value: maxC) }
            else if maxC >= coolantWarnC { cooling = CheckOutcome(.cooling, .warning, .coolantHigh, value: maxC) }
            else if first >= engineWarmC && lastC - first > coolantRiseC { cooling = CheckOutcome(.cooling, .warning, .coolantRising, value: lastC) }
            else if maxC < engineWarmC { cooling = CheckOutcome(.cooling, .ok, .warmingUp, value: lastC) }
            else { cooling = CheckOutcome(.cooling, .ok, .normal, value: lastC) }
        } else {
            cooling = CheckOutcome(.cooling, .unavailable, .noData)
        }

        // 5. Fuel mixture (only when warm)
        let mixture: CheckOutcome
        let ltft = last.readings["LONG_FUEL_TRIM_B1"], stft = last.readings["SHORT_FUEL_TRIM_B1"]
        if let ltft {
            if (coolants.max() ?? 0) < engineWarmC { mixture = CheckOutcome(.fuelMixture, .unavailable, .engineNotWarm, value: ltft) }
            else if abs(ltft) >= ltftWarnPct { mixture = CheckOutcome(.fuelMixture, .warning, .trimOutOfRange, value: ltft) }
            else if let stft, abs(ltft + stft) >= totalTrimWarnPct { mixture = CheckOutcome(.fuelMixture, .warning, .totalTrimOutOfRange, value: ltft + stft) }
            else { mixture = CheckOutcome(.fuelMixture, .ok, .normal, value: ltft) }
        } else {
            mixture = CheckOutcome(.fuelMixture, .unavailable, .noData)
        }

        // 6. Misfires (Mode 06 counters, CM §5); the Sensors live check when the car has no misfire counters.
        let row6: CheckOutcome
        if let cylinders = last.capabilities?.cylinders {
            row6 = misfires(last, cylinders: cylinders, codes: stored + pending)
        } else {
            row6 = sensorsLive(live, last: last)
        }

        let outcomes = [faults, readiness, charging, cooling, mixture, row6]
        let verdict: HealthCheckVerdict
        if outcomes.contains(where: { $0.level == .critical }) { verdict = .stopSafely }
        else if outcomes.contains(where: { $0.level == .warning }) { verdict = .serviceSoon }
        else if charging.level == .unavailable && cooling.level == .unavailable { verdict = .incomplete }
        else { verdict = .healthy }
        return HealthCheckResult(verdict: verdict, outcomes: outcomes, liveSampleCount: live.count)
    }

    /// Row 6 with misfire counters (provisional rule, CM §5): OK when every cylinder's 10-drive average is 0,
    /// warning when any is above 0, critical when a P0300–P0312 code is stored or pending.
    /// value = misfires in the last 10 drives (sum of the cylinder averages), secondaryValue = cylinders.
    static func misfires(_ last: VehicleSnapshot, cylinders: Int, codes: [String]) -> CheckOutcome {
        let counters = last.misfire
        let total = counters?.last10DrivesTotal.map(Double.init)
        let misfireCodes = codes.filter(isMisfire)
        let cyl = Double(cylinders)
        if !misfireCodes.isEmpty {
            return CheckOutcome(.misfires, .critical, .misfireCode, value: total, items: misfireCodes, secondaryValue: cyl)
        }
        guard let counters, let total else {
            return CheckOutcome(.misfires, .unavailable, .noData, secondaryValue: cyl)
        }
        if counters.anyMisfire {
            return CheckOutcome(.misfires, .warning, .misfiresCounted, value: total,
                                items: counters.cylinders.filter { ($0.last10DrivesAverage ?? 0) > 0 }.map { String($0.cylinder) },
                                secondaryValue: cyl)
        }
        return CheckOutcome(.misfires, .ok, .normal, value: total, secondaryValue: cyl)
    }

    /// Row 6 fallback: readings seen during the window, still answered in the last sample.
    static func sensorsLive(_ live: [VehicleSnapshot], last: VehicleSnapshot) -> CheckOutcome {
        let seen = sensorKeys.filter { key in live.contains { $0.readings[key] != nil } }
        let responding = seen.filter { last.readings[$0] != nil }
        guard !seen.isEmpty else { return CheckOutcome(.sensors, .unavailable, .noData) }
        return CheckOutcome(.sensors, .ok, responding.count == seen.count ? .normal : .someNotResponding,
                            value: Double(responding.count), total: seen.count,
                            items: seen.filter { !responding.contains($0) })
    }
}
