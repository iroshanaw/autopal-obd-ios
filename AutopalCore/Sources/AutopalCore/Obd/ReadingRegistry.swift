import Foundation

/// Poll tier of a reading (`tier` in readings.json). Same names as Android `PollTier`.
public enum PollTier: String, Sendable, Equatable, CaseIterable {
    case fast = "FAST"
    case medium = "MEDIUM"
    case slow = "SLOW"
    /// Diagnostic data that changes slowly: polled every 5 min (code history).
    case diag = "DIAG"
    /// Read once per connection (fuel type).
    case once = "ONCE"
}

/// Decoder kinds (complete list, CAPABILITY-MODEL §3). A = first data byte, B = second, …
public enum DecoderKind: String, Sendable, Equatable, CaseIterable {
    /// A·k + offset
    case u8Scale = "u8_scale"
    /// A + offset
    case u8Offset = "u8_offset"
    /// A·100/255
    case u8Pct = "u8_pct"
    /// (A − 128)·100/128
    case trimPct = "trim_pct"
    /// (256A + B)·k
    case u16Scale = "u16_scale"
    /// (256A + B)·k + offset
    case u16OffsetScale = "u16_offset_scale"
    /// (2^24·A + 2^16·B + 2^8·C + D)·k
    case u32Scale = "u32_scale"
    /// The raw unsigned value of `bytes` bytes.
    case bitfield
    /// The raw value; the label comes from `table`.
    case `enum`
    /// Text only, no number.
    case ascii
}

public struct DecodeSpec: Sendable, Equatable {
    public let kind: DecoderKind
    public let k: Double
    public let offset: Double
    public let bytes: Int
    public let table: [Int: String]

    public init(kind: DecoderKind, k: Double = 1, offset: Double = 0, bytes: Int = 1, table: [Int: String] = [:]) {
        self.kind = kind; self.k = k; self.offset = offset; self.bytes = bytes; self.table = table
    }

    public var dataBytes: Int {
        switch kind {
        case .u8Scale, .u8Offset, .u8Pct, .trimPct: return 1
        case .u16Scale, .u16OffsetScale: return 2
        case .u32Scale: return 4
        case .bitfield, .enum, .ascii: return bytes
        }
    }
}

/// One row of `readings.json` (CAPABILITY-MODEL §3). The formula lives in the data file.
public struct ReadingDef: Sendable, Equatable {
    public let id: String
    public let mode: String
    public let pid: String
    public let decode: DecodeSpec
    public let unit: String
    public let tier: PollTier
    public let label: String
    public let plausibleMin: Double
    public let plausibleMax: Double
    public let group: String

    /// Request without the response-count hint, for example `010C`.
    public var command: String { mode + pid }
    public var dataBytes: Int { decode.dataBytes }
}

public enum ReadingRegistryError: Error, Equatable {
    case invalid(String)
}

/// Generic decoder over `readings.json`. Code holds only the decoder kinds, never per-car formulas.
/// Same behaviour as Android `ReadingRegistry.kt`.
public struct ReadingRegistry: Sendable {
    public let readings: [ReadingDef]
    private let byIdMap: [String: ReadingDef]
    private let byCommandMap: [String: ReadingDef]

    public init(readings: [ReadingDef]) {
        self.readings = readings
        self.byIdMap = Dictionary(readings.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.byCommandMap = Dictionary(readings.map { ($0.command, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The registry shipped in this package (`Resources/readings.json`, shared with Android).
    public static let shared: ReadingRegistry = {
        guard let url = Bundle.module.url(forResource: "readings", withExtension: "json")
                ?? Bundle.module.url(forResource: "readings", withExtension: "json", subdirectory: "Resources"),
              let data = try? Data(contentsOf: url) else {
            fatalError("AutopalCore resource readings.json is missing from the package bundle")
        }
        do {
            return try parse(data)
        } catch {
            fatalError("Resources/readings.json is invalid: \(error)")
        }
    }()

    public func byId(_ id: String) -> ReadingDef? { byIdMap[id] }

    /// Lookup by request, for example `010C` (hint suffix already removed).
    public func byCommand(_ command: String) -> ReadingDef? {
        byCommandMap[command.trimmingCharacters(in: .whitespaces).uppercased()]
    }

    /// Mode 01 reading by its 2-digit PID, for example `0C`.
    public func byMode01Pid(_ pid: String) -> ReadingDef? { byCommandMap["01" + pid.uppercased()] }

    /// The formula only, before the plausibility check. Nil when `bytes` is too short or the kind is text.
    public func decodeRaw(_ def: ReadingDef, _ bytes: [UInt8]) -> Double? {
        let d = def.decode
        guard bytes.count >= d.dataBytes, !bytes.isEmpty else { return nil }
        let a = Double(bytes[0])
        switch d.kind {
        case .u8Scale: return a * d.k + d.offset
        case .u8Offset: return a + d.offset
        case .u8Pct: return a * 100.0 / 255.0
        case .trimPct: return (a - 128) * 100.0 / 128.0
        case .u16Scale: return (a * 256 + Double(bytes[1])) * d.k
        case .u16OffsetScale: return (a * 256 + Double(bytes[1])) * d.k + d.offset
        case .u32Scale:
            let raw = (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
            return Double(raw) * d.k
        case .bitfield, .enum:
            return Double(bytes.prefix(d.dataBytes).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) })
        case .ascii:
            return nil
        }
    }

    /// Decoded value, or nil when it is outside `plausible` (shown as "—", never as a number).
    public func decode(_ def: ReadingDef, _ bytes: [UInt8]) -> Double? {
        guard let v = decodeRaw(def, bytes), isPlausible(def, v) else { return nil }
        return v
    }

    public func isPlausible(_ def: ReadingDef, _ value: Double) -> Bool {
        value >= def.plausibleMin - 1e-9 && value <= def.plausibleMax + 1e-9
    }

    /// Label of an `enum` reading's value, for example fuel type 1 → "Petrol".
    public func enumLabel(_ id: String, _ value: Double) -> String? {
        byIdMap[id]?.decode.table[Int(value)]
    }

    /// Text of an `ascii` reading.
    public func decodeText(_ def: ReadingDef, _ bytes: [UInt8]) -> String? {
        guard def.decode.kind == .ascii, bytes.count >= def.dataBytes else { return nil }
        let chars = bytes.prefix(def.dataBytes).filter { (0x20...0x7E).contains($0) }
        return String(decoding: chars, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }

    /// Parses `readings.json`. An unknown decoder kind or tier, or a missing field, rejects the whole file.
    public static func parse(_ data: Data) throws -> ReadingRegistry {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["readings"] as? [[String: Any]] else {
            throw ReadingRegistryError.invalid("readings.json: no readings array")
        }
        var defs: [ReadingDef] = []
        for r in rows {
            func str(_ key: String, _ dict: [String: Any] = r) throws -> String {
                guard let s = dict[key] as? String else { throw ReadingRegistryError.invalid("readings.json: missing \"\(key)\"") }
                return s
            }
            func num(_ key: String, _ dict: [String: Any]) -> Double? { (dict[key] as? NSNumber)?.doubleValue }

            let id = try str("id")
            guard let source = r["source"] as? [String: Any] else { throw ReadingRegistryError.invalid("\(id): no source") }
            guard let dec = r["decode"] as? [String: Any] else { throw ReadingRegistryError.invalid("\(id): no decode") }
            let kindName = try str("kind", dec)
            guard let kind = DecoderKind(rawValue: kindName) else {
                throw ReadingRegistryError.invalid("\(id): unknown decoder kind \(kindName)")
            }
            let tierName = try str("tier")
            guard let tier = PollTier(rawValue: tierName) else { throw ReadingRegistryError.invalid("\(id): unknown tier \(tierName)") }
            guard let plausible = r["plausible"] as? [NSNumber], plausible.count == 2 else {
                throw ReadingRegistryError.invalid("\(id): no plausible range")
            }
            var table: [Int: String] = [:]
            if let t = dec["table"] as? [String: String] {
                for (key, value) in t {
                    guard let n = Int(key) else { throw ReadingRegistryError.invalid("\(id): bad table key \(key)") }
                    table[n] = value
                }
            }
            defs.append(ReadingDef(
                id: id,
                mode: try str("mode", source).uppercased(),
                pid: try str("pid", source).uppercased(),
                decode: DecodeSpec(kind: kind, k: num("k", dec) ?? 1, offset: num("offset", dec) ?? 0,
                                   bytes: Int(num("bytes", dec) ?? 1), table: table),
                unit: try str("unit"),
                tier: tier,
                label: try str("label"),
                plausibleMin: plausible[0].doubleValue,
                plausibleMax: plausible[1].doubleValue,
                group: try str("group")
            ))
        }
        let ids = defs.map(\.id)
        if Set(ids).count != ids.count { throw ReadingRegistryError.invalid("readings.json: duplicate ids") }
        return ReadingRegistry(readings: defs)
    }
}
