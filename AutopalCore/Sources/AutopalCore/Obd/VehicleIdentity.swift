import Foundation

/// Engine identity from Mode 09 (CAPABILITY-MODEL §5). Every field is optional: many cars report none of it.
public struct VehicleIdentity: Sendable, Equatable {
    public var vin: String?
    public var calibrationIds: [String]
    public var ecuName: String?

    public init(vin: String? = nil, calibrationIds: [String] = [], ecuName: String? = nil) {
        self.vin = vin; self.calibrationIds = calibrationIds; self.ecuName = ecuName
    }
}

/// Mode 09 info types `04` (calibration IDs) and `0A` (ECU name). VIN (`02`) is `Vin`.
/// Same as Android `VehicleIdentityDecoder`.
public enum VehicleIdentityDecoder: Sendable {
    private static let calIdBytes = 16
    private static let ecuNameBytes = 20

    /// `49 04 <count> <16 bytes per ID>…` → IDs with the NUL padding removed. Empty when absent.
    public static func calibrationIds(lines: [String]) -> [String] {
        guard let data = infoTypeData(0x04, lines: lines), let declared = data.first else { return [] }
        let body = Array(data.dropFirst())
        return stride(from: 0, to: body.count, by: calIdBytes)
            .prefix(Int(declared))
            .map { ascii(Array(body[$0..<min($0 + calIdBytes, body.count)])) }
            .filter { !$0.isEmpty }
    }

    /// `49 0A 01 <20 bytes>` → for example "ECM-EngineControl" (the NUL between acronym and name is dropped).
    public static func ecuName(lines: [String]) -> String? {
        guard let data = infoTypeData(0x0A, lines: lines), data.count >= 2 else { return nil }
        let name = ascii(Array(data.dropFirst().prefix(ecuNameBytes)))
        return name.isEmpty ? nil : name
    }

    /// Data bytes after `49 <infoType>` (the first byte is the item count).
    /// CAN: one (multi-frame) message. Older protocols send one line per 4-byte chunk (`49 04 01 xx xx xx xx`),
    /// which are joined in order.
    private static func infoTypeData(_ infoType: UInt8, lines: [String]) -> [UInt8]? {
        let msgs = ObdMessages.parse(lines).filter { $0.count >= 3 && $0[0] == 0x49 && $0[1] == infoType }
        if msgs.isEmpty { return nil }
        if msgs.count == 1 { return Array(msgs[0].dropFirst(2)) }
        // Non-CAN: `49 04 <seq> b1 b2 b3 b4` per line; the item count is not sent, so derive it from the length.
        let joined = msgs.sorted { $0[2] < $1[2] }.flatMap { $0.dropFirst(3) }
        return [UInt8(min(255, joined.count / calIdBytes))] + joined
    }

    private static func ascii(_ bytes: [UInt8]) -> String {
        String(decoding: bytes.filter { (0x20...0x7E).contains($0) }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }
}
