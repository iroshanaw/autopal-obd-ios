import Foundation

/// Parsers for the discovery replies (CAPABILITY-MODEL §2.1). The request order lives in `ObdClient`;
/// these functions only read replies. Same as Android `Discovery.kt`.
public enum Discovery: Sendable {

    /// Range requests that list supported ids, for example `0600`, `0620`, …
    public static let bitmapBases: [Int] = [0x00, 0x20, 0x40, 0x60, 0x80, 0xA0, 0xC0, 0xE0]

    /// Misfire MIDs per cylinder: A2 = cylinder 1 … AD = cylinder 12.
    public static let cylinderMids: [String] = (0xA2...0xAD).map { String(format: "%02X", $0) }

    /// Supported-id bitmap reply for Mode 06 (`46 <base> b1 b2 b3 b4`), Mode 09 (`49 <base> …`) or
    /// Mode 02 (`42 <base> <frame> …`). Returns the ids found and whether the next range is listed (bit 32).
    public static func parseBitmap(mode: Int, base: Int, lines: [String]) -> (ids: Set<String>, hasNext: Bool)? {
        let responseMode = UInt8(mode + 0x40)
        let headerLen = mode == 0x02 ? 3 : 2
        guard let msg = ObdMessages.parse(lines).first(where: {
            $0.count >= headerLen + 4 && $0[0] == responseMode && Int($0[1]) == base
        }) else { return nil }
        let bits = (0..<4).reduce(UInt32(0)) { ($0 << 8) | UInt32(msg[headerLen + $1]) }
        var ids = Set<String>()
        for i in 0..<32 where bits & (UInt32(1) << UInt32(31 - i)) != 0 {
            let id = base + i + 1
            if id % 0x20 != 0 { ids.insert(String(format: "%02X", id)) }
        }
        return (ids, bits & 1 != 0)
    }

    /// Cylinder count from the supported Mode 06 MIDs; nil when the car reports no per-cylinder misfire monitor.
    public static func cylinders(mode06: Set<String>) -> Int? {
        let n = cylinderMids.filter { mode06.contains($0) }.count
        return n > 0 ? n : nil
    }

    /// Responder IDs from the `0100` reply with headers on (`ATH1`): `7E8 06 41 00 …` → `7E8`.
    /// The header is everything before `41 00`, minus the CAN length byte.
    public static func responderIds(lines: [String], isCan: Bool) -> [String] {
        var ids: [String] = []
        for raw in lines {
            let compact = ObdMessages.compact(raw)
            guard let range = compact.range(of: "4100"), range.lowerBound > compact.startIndex else { continue }
            var header = String(compact[..<range.lowerBound])
            if isCan && (header.count == 5 || header.count == 10) { header.removeLast(2) }
            let isHex = header.unicodeScalars.allSatisfy { ("0"..."9").contains($0) || ("A"..."F").contains($0) }
            if !header.isEmpty, isHex, !ids.contains(header) { ids.append(header) }
        }
        return ids
    }

    /// True when a combined request (`010C0D`) returned every requested PID in one reply.
    public static func multiPidAnswered(pids: [String], lines: [String], registry: ReadingRegistry) -> Bool {
        guard let values = parseMultiPid(lines: lines, registry: registry) else { return false }
        return pids.allSatisfy { values[$0.uppercased()] != nil }
    }

    /// A Mode 01 reply that may carry several PIDs (`41 0C 0C 89 0D 00`). Returns raw data bytes per PID.
    /// Nil when the reply is malformed (an unknown PID or truncated data): packing is then switched off.
    public static func parseMultiPid(lines: [String], registry: ReadingRegistry) -> [String: [UInt8]]? {
        let messages = ObdMessages.parse(lines).filter { !$0.isEmpty && $0[0] == 0x41 }
        guard !messages.isEmpty else { return nil }
        var out: [String: [UInt8]] = [:]
        for msg in messages {
            var i = 1
            while i < msg.count {
                let pid = String(format: "%02X", msg[i])
                guard let def = registry.byMode01Pid(pid) else { return nil }
                let end = i + 1 + def.dataBytes
                guard end <= msg.count else { return nil }
                if out[pid] == nil { out[pid] = Array(msg[(i + 1)..<end]) }
                i = end
            }
        }
        return out
    }

    /// Packed Mode 01 request (`010C0D1104`): more than one PID, never hinted.
    public static func isPackedRequest(_ command: String) -> Bool {
        command.hasPrefix("01") && command.count > 5 && command.count % 2 == 0
    }
}
