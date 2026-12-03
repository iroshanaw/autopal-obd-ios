import Foundation

/// Reading id of the adapter's supply voltage (`ATRV`), which is not a Mode 01 reading.
public let adapterVoltageId = "adapter_voltage"

/// Thin layer over `ReadingRegistry` for code that still uses the legacy reading names
/// (`RPM`, `COOLANT_TEMP`, …: fixture `@expect reading` lines and the app). No formulas here:
/// every value is decoded by the registry's fixed decoder kinds (CAPABILITY-MODEL §3).
/// Same mapping as Android `Param.readingId`.
public enum PidCatalog: Sendable {

    /// Legacy name → readings.json id. New readings exist only as ids in `VehicleSnapshot.values`.
    public static let legacyNames: [(name: String, readingId: String)] = [
        ("RPM", "rpm"),
        ("SPEED", "speed"),
        ("COOLANT_TEMP", "coolant"),
        ("INTAKE_TEMP", "intake_air"),
        ("OIL_TEMP", "oil_temp"),
        ("AMBIENT_TEMP", "ambient"),
        ("THROTTLE", "throttle"),
        ("ENGINE_LOAD", "load"),
        ("SHORT_FUEL_TRIM_B1", "stft_b1"),
        ("LONG_FUEL_TRIM_B1", "ltft_b1"),
        ("MAF", "maf"),
        ("FUEL_PRESSURE", "fuel_pressure"),
        ("FUEL_LEVEL", "fuel_level"),
        ("CONTROL_MODULE_VOLTAGE", "module_voltage"),
        ("ADAPTER_VOLTAGE", adapterVoltageId)
    ]

    private static let nameById: [String: String] = Dictionary(uniqueKeysWithValues: legacyNames.map { ($0.readingId, $0.name) })
    private static let idByName: [String: String] = Dictionary(uniqueKeysWithValues: legacyNames.map { ($0.name, $0.readingId) })

    public static func legacyName(forReadingId id: String) -> String? { nameById[id] }
    public static func readingId(forLegacyName name: String) -> String? { idByName[name] }

    /// Legacy name for a request (`010C` or hinted `010C1`), or `ADAPTER_VOLTAGE` for `ATRV`.
    public static func paramName(forCommand command: String) -> String? {
        var base = command.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if base == "ATRV" { return "ADAPTER_VOLTAGE" }
        if base.hasPrefix("01") && base.count == 5 && base.hasSuffix("1") {
            base = String(base.dropLast())
        }
        guard let def = ReadingRegistry.shared.byCommand(base) else { return nil }
        return legacyName(forReadingId: def.id)
    }

    /// Decodes one reply with the formula only (no plausibility check), as `pid_vectors.csv` expects.
    /// Headers-off parser: a line must start with `41 <pid>`. `ATRV` replies ("12.4V") are read as volts.
    /// The live path (`ObdClient`) uses `ReadingRegistry.decode`, which also applies the plausible range.
    public static func decode(command: String, lines: [String]) -> Double? {
        let base = command.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if base == "ATRV" { return decodeAdapterVoltage(lines: lines) }
        let registry = ReadingRegistry.shared
        guard let def = registry.byCommand(base), def.mode == "01",
              let data = firstPayload(def, lines: lines) else { return nil }
        return registry.decodeRaw(def, data)
    }

    /// `14.2V` → 14.2; `?` or anything else → nil.
    public static func decodeAdapterVoltage(lines: [String]) -> Double? {
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if trimmed.hasSuffix("V"), let v = Double(trimmed.dropLast().trimmingCharacters(in: .whitespaces)) {
                return v
            }
        }
        return nil
    }

    /// Data bytes of the first line that answers `def` (`41 <pid> <data…>`).
    static func firstPayload(_ def: ReadingDef, lines: [String]) -> [UInt8]? {
        let prefix = "41" + def.pid
        let hexChars = def.dataBytes * 2
        for line in lines {
            let compact = ObdMessages.compact(line)
            guard compact.hasPrefix(prefix) else { continue }
            let data = compact.dropFirst(prefix.count)
            guard data.count >= hexChars, let bytes = ObdMessages.bytesOf(String(data.prefix(hexChars))) else { continue }
            return bytes
        }
        return nil
    }
}
