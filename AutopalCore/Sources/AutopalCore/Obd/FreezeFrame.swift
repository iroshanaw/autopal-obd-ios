import Foundation

/// Mode 02 freeze frame 0: the readings the car stored when `dtc` was set (CAPABILITY-MODEL §5).
/// `values` are keyed by readings.json id and decoded like live values (implausible → absent).
public struct FreezeFrame: Sendable, Equatable {
    public let dtc: String?
    public let values: [String: Double]

    public init(dtc: String?, values: [String: Double]) {
        self.dtc = dtc; self.values = values
    }
}

/// Same as Android `FreezeFrameDecoder`.
public enum FreezeFrameDecoder: Sendable {

    /// Readings shown in Fault detail "When it was stored", in order.
    public static let shown = ["speed", "rpm", "coolant", "load", "stft_b1", "ltft_b1"]

    /// Request for one PID of frame 0, for example `020C00`.
    public static func request(pid: String) -> String { "02" + pid.uppercased() + "00" }

    /// `42 02 00 AA BB` → the code that stored frame 0, or nil (`0000` = no frame).
    public static func parseDtc(lines: [String]) -> String? {
        guard let msg = ObdMessages.parse(lines).first(where: { $0.count >= 5 && $0[0] == 0x42 && $0[1] == 0x02 }) else {
            return nil
        }
        return Dtc.decodeBytes(msg[3], msg[4])
    }

    /// `42 <pid> 00 <data…>` → decoded value, or nil.
    public static func parseValue(_ def: ReadingDef, lines: [String], registry: ReadingRegistry) -> Double? {
        guard let pid = UInt8(def.pid, radix: 16),
              let msg = ObdMessages.parse(lines).first(where: { $0.count >= 3 && $0[0] == 0x42 && $0[1] == pid }) else {
            return nil
        }
        return registry.decode(def, Array(msg.dropFirst(3)))
    }
}
