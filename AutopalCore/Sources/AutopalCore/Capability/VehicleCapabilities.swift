import Foundation

/// What the adapter reports about itself (CAPABILITY-MODEL §2.2). Same field names as Android.
public struct AdapterCapabilities: Sendable, Equatable {
    public var version: String?
    public var supportsRV: Bool
    public var supportsIGN: Bool
    public var supportsMultiPid: Bool
    /// Successful replies per second over the last 30 s window; nil until measured.
    public var measuredRateHz: Double?

    public init(version: String? = nil, supportsRV: Bool = false, supportsIGN: Bool = false,
                supportsMultiPid: Bool = false, measuredRateHz: Double? = nil) {
        self.version = version; self.supportsRV = supportsRV; self.supportsIGN = supportsIGN
        self.supportsMultiPid = supportsMultiPid; self.measuredRateHz = measuredRateHz
    }
}

/// Everything discovery learned about this car and adapter (CAPABILITY-MODEL §2.2). Same field names as Android.
/// Sets hold 2-digit uppercase hex ids: Mode 01/02 PIDs, Mode 06 MIDs, Mode 09 info types.
public struct VehicleCapabilities: Sendable, Equatable {
    public var adapter: AdapterCapabilities
    public var `protocol`: String?
    public var isCan: Bool
    public var ecuCount: Int
    public var mode01: Set<String>
    public var mode02: Set<String>
    public var mode06: Set<String>
    public var mode09: Set<String>
    /// From Mode 06 (count of misfire MIDs A2–AD); nil = unknown.
    public var cylinders: Int?
    public var identity: VehicleIdentity
    /// Responder IDs from `ATH1 0100` (for example `7E8`). Fingerprint input only, never shown.
    public var responderIds: [String]
    /// Key of the saved car (§2.3). Nil until discovery has finished.
    public var fingerprint: String?
    /// True once every after-LIVE discovery step has run.
    public var discoveryComplete: Bool

    public init(adapter: AdapterCapabilities = AdapterCapabilities(), protocol: String? = nil, isCan: Bool = false,
                ecuCount: Int = 0, mode01: Set<String> = [], mode02: Set<String> = [], mode06: Set<String> = [],
                mode09: Set<String> = [], cylinders: Int? = nil, identity: VehicleIdentity = VehicleIdentity(),
                responderIds: [String] = [], fingerprint: String? = nil, discoveryComplete: Bool = false) {
        self.adapter = adapter; self.protocol = `protocol`; self.isCan = isCan; self.ecuCount = ecuCount
        self.mode01 = mode01; self.mode02 = mode02; self.mode06 = mode06; self.mode09 = mode09
        self.cylinders = cylinders; self.identity = identity; self.responderIds = responderIds
        self.fingerprint = fingerprint; self.discoveryComplete = discoveryComplete
    }
}

/// The saved-car key (CAPABILITY-MODEL §2.3). Same input string as Android `Fingerprint.of`,
/// so the same car gives the same fingerprint on both apps.
public enum Fingerprint: Sendable {

    /// A VIN counts only with 17 valid characters (no I, O, Q). An all-`FF` VIN decodes to nothing and is absent.
    public static func isValidVin(_ vin: String?) -> Bool {
        guard let v = vin?.uppercased(), v.count == 17 else { return false }
        return v.unicodeScalars.allSatisfy { s in
            (("A"..."Z").contains(s) && s != "I" && s != "O" && s != "Q") || ("0"..."9").contains(s)
        }
    }

    /// The VIN when valid, otherwise
    /// `sha256("<protocol>|<responder IDs, sorted, comma-joined>|<Mode 01 PIDs, sorted, comma-joined>|<calibration IDs, comma-joined>")`
    /// as lowercase hex. Protocol is the `ATDPN` reply with a leading `A` (auto) removed, for example `6`.
    public static func of(vin: String?, protocol proto: String?, responderIds: [String], mode01: Set<String>,
                          calibrationIds: [String]) -> String {
        if isValidVin(vin), let v = vin { return v.uppercased() }
        var p = (proto ?? "").trimmingCharacters(in: .whitespaces).uppercased()
        if p.hasPrefix("A") { p.removeFirst() }
        let input = [
            p,
            responderIds.map { $0.uppercased() }.sorted().joined(separator: ","),
            mode01.map { $0.uppercased() }.sorted().joined(separator: ","),
            calibrationIds.joined(separator: ",")
        ].joined(separator: "|")
        return SHA256.hexDigest(input)
    }
}
