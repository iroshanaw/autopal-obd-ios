import Foundation

/// Turns ELM327 reply lines (headers off) into OBD messages: one byte list per ECU message.
/// Same rules as Android `ObdMessages.kt`.
///
/// - Single frame: `410C1AF8` or `41 0C 1A F8` → one message.
/// - CAN multi-frame: a 3-hex-digit byte count (`014`) followed by `0:`…`F:` frames → one message,
///   cut to the declared length (padding after the end is dropped).
/// - Noise (`SEARCHING...`, `BUS INIT: ...OK`, `NO DATA`, `?`, `OK`) is skipped.
/// - A line with an odd number of hex digits (for example a headers-on line `7E804410C1AF8`) is not a message.
public enum ObdMessages: Sendable {

    public static func parse(_ lines: [String]) -> [[UInt8]] {
        var out: [[UInt8]] = []
        var multi: [UInt8]?
        var multiLen = 0

        func finishMulti() {
            guard let m = multi else { return }
            if !m.isEmpty { out.append(Array(m.prefix(multiLen))) }
            multi = nil
        }

        for raw in lines {
            let line = compact(raw)
            if line.isEmpty { continue }
            if line.count == 3, isHex(line), let len = Int(line, radix: 16) {
                finishMulti()
                multi = []
                multiLen = len
                continue
            }
            if let colon = line.firstIndex(of: ":"), line.distance(from: line.startIndex, to: colon) == 1,
               isHex(String(line[line.startIndex])) {
                guard let bytes = bytesOf(String(line[line.index(after: colon)...])) else { continue }
                if multi == nil {
                    multi = []
                    multiLen = Int.max
                }
                multi?.append(contentsOf: bytes)
                if (multi?.count ?? 0) >= multiLen { finishMulti() }
                continue
            }
            guard isHex(line) else { continue }
            finishMulti()
            if let bytes = bytesOf(line) { out.append(bytes) }
        }
        finishMulti()
        return out
    }

    /// Messages whose first bytes equal `prefix` (for example `[0x41, 0x0C]`).
    public static func withPrefix(_ lines: [String], _ prefix: [UInt8]) -> [[UInt8]] {
        parse(lines).filter { $0.count >= prefix.count && Array($0.prefix(prefix.count)) == prefix }
    }

    /// Hex digits only (no spaces) → bytes; nil when the length is odd or a digit is invalid.
    public static func bytesOf(_ hex: String) -> [UInt8]? {
        guard hex.count % 2 == 0, isHex(hex) || hex.isEmpty else { return nil }
        return Hex.decode(hex)
    }

    static func compact(_ raw: String) -> String {
        String(raw.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }).uppercased()
    }

    private static func isHex(_ s: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy { ("0"..."9").contains($0) || ("A"..."F").contains($0) || ("a"..."f").contains($0) }
    }
}
