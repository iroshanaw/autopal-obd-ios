import Foundation

/// The only list of OBD services Obdla may send (CAPABILITY-MODEL §6–7). Read-only by construction:
/// Mode 04 (clear codes) and every write or control service are refused, as are adapter EEPROM writes.
/// Same as Android `ServiceAllowlist.kt`.
public enum ServiceAllowlist: Sendable {

    /// Standard read services: current data, freeze frame, stored/pending/permanent codes, monitors, vehicle info.
    public static let standard: Set<String> = ["01", "02", "03", "06", "07", "09", "0A"]

    /// Manufacturer read services for enhanced profiles (§6). Only with the `enhancedProfiles` flag on.
    public static let enhanced: Set<String> = ["13", "19", "1A", "21", "22"]

    /// Nil when `command` may be sent, otherwise the reason it is refused.
    public static func refusalReason(_ command: String, enhancedProfiles: Bool = false) -> String? {
        let c = command.replacingOccurrences(of: " ", with: "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if c.isEmpty { return "empty command" }
        if c.hasPrefix("AT") {
            if c.hasPrefix("AT@3") { return "adapter EEPROM write (AT@3)" }
            // ATPP xx SV / ON (§7); OFF also changes the stored parameters, so it is refused too.
            if c.hasPrefix("ATPP") && (c.hasSuffix("SV") || c.hasSuffix("ON") || c.hasSuffix("OFF")) {
                return "adapter EEPROM write (ATPP)"
            }
            return nil
        }
        let isHex = c.count >= 2 && c.unicodeScalars.allSatisfy { ("0"..."9").contains($0) || ("A"..."F").contains($0) }
        if !isHex { return "not an AT command or OBD request" }
        let service = String(c.prefix(2))
        if standard.contains(service) { return nil }
        if enhancedProfiles && enhanced.contains(service) { return nil }
        return "service \(service) is not on the read-only allowlist"
    }
}
