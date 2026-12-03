import Foundation

/// The four adaptive gauges (CAPABILITY-MODEL §4). Raw values match Android `SlotKind`.
public enum SlotKind: String, Sendable, Equatable, CaseIterable {
    case engine = "ENGINE"
    case coolant = "COOLANT"
    case battery = "BATTERY"
    case fuel = "FUEL"
}

/// One gauge, resolved once per connection so the `title` stays constant on car screens.
/// `readingId` is a readings.json id or `adapterVoltageId`; nil when the car reports no candidate (shown as "—").
public struct Slot: Sendable, Equatable {
    public let kind: SlotKind
    public let readingId: String?
    public let title: String

    public init(kind: SlotKind, readingId: String?, title: String) {
        self.kind = kind; self.readingId = readingId; self.title = title
    }

    /// Slot 4 is a fuel source: only then do the FUEL_* alerts run.
    public var isFuelSource: Bool { kind == .fuel && readingId == "fuel_level" }
}

/// Same candidates, titles and canonical list as Android `SlotResolver.kt`.
public enum SlotResolver: Sendable {

    /// Candidate list per slot, in order, with the title shown when that candidate wins.
    /// Profile fuel level (§6) goes between `fuel_level` and `intake_air` once profiles are switched on.
    static let candidates: [(SlotKind, [(id: String, title: String)])] = [
        (.engine, [("rpm", "Engine"), ("load", "Engine")]),
        (.coolant, [("coolant", "Coolant"), ("oil_temp", "Oil")]),
        (.battery, [("module_voltage", "Battery"), (adapterVoltageId, "Battery")]),
        (.fuel, [("fuel_level", "Fuel"), ("intake_air", "Intake air"), ("ambient", "Outside")])
    ]

    static let fallbackTitle: [SlotKind: String] = [.engine: "Engine", .coolant: "Coolant", .battery: "Battery", .fuel: "Fuel"]

    /// Readings every car was assumed to have. Those missing make up "Not reported by this car: …",
    /// most important first.
    public static let canonical: [String] = [
        "fuel_level", "maf", "oil_temp", "ambient", "fuel_pressure", "module_voltage", "intake_air",
        "coolant", "rpm", "speed", "throttle", "load", "stft_b1", "ltft_b1"
    ]

    /// `mode01` = supported Mode 01 PIDs (2-digit hex). The adapter's `ATRV` always counts as available:
    /// "Battery" is always shown, as "—" if the adapter can't read it either.
    public static func resolve(mode01: Set<String>, registry: ReadingRegistry = .shared) -> [Slot] {
        candidates.map { kind, list in
            let hit = list.first { $0.id == adapterVoltageId || isSupported($0.id, mode01: mode01, registry: registry) }
            return Slot(kind: kind, readingId: hit?.id, title: hit?.title ?? fallbackTitle[kind] ?? "")
        }
    }

    /// Canonical readings the car doesn't support, as readings.json ids in `canonical` order.
    public static func notReported(mode01: Set<String>, registry: ReadingRegistry = .shared) -> [String] {
        canonical.filter { !isSupported($0, mode01: mode01, registry: registry) }
    }

    public static func isSupported(_ readingId: String, mode01: Set<String>, registry: ReadingRegistry) -> Bool {
        guard let def = registry.byId(readingId) else { return false }
        return def.mode == "01" && mode01.contains(def.pid)
    }
}
