import Foundation
import AutopalCore

/// Health-check wording — the design text, identical to Android `HealthCheckText.kt` (docs/PARITY.md).
public enum HealthCheckText {

    public static func title(_ item: CheckItem) -> String {
        switch item {
        case .faultCodes: return "Fault codes"
        case .readiness: return "Readiness & code history"
        case .charging: return "Battery and charging"
        case .cooling: return "Cooling"
        case .fuelMixture: return "Fuel mixture"
        case .sensors: return "Sensors live"
        case .misfires: return "Misfires"
        }
    }

    public static func verdict(_ v: HealthCheckVerdict) -> String {
        switch v {
        case .healthy: return "Healthy"
        case .serviceSoon: return "Service soon"
        case .stopSafely: return "Stop and check"
        case .incomplete: return "Not enough data"
        }
    }

    public static func verdictAdvice(_ r: HealthCheckResult) -> String {
        switch r.verdict {
        case .healthy: return "No fault codes. Charging, cooling and fuel mixture normal."
        case .serviceSoon:
            let n = r.attentionCount
            return "\(n) \(n == 1 ? "item needs" : "items need") a mechanic in the next few weeks. Fine to keep driving normally."
        case .stopSafely: return "Stop when safe and get it checked today."
        case .incomplete: return "Keep the engine idling with the car parked, then run the check again."
        }
    }

    /// "Checked today, 10:42 · 6 systems · 58 s"
    public static func caption(finishedAt: Date, duration: TimeInterval) -> String {
        let time = finishedAt.formatted(date: .omitted, time: .shortened)
        let day = Calendar.current.isDateInToday(finishedAt) ? "today" : finishedAt.formatted(date: .abbreviated, time: .omitted)
        return "Checked \(day), \(time) · 6 systems · \(Int(duration)) s"
    }

    public static func level(_ l: CheckLevel) -> String {
        switch l {
        case .ok: return "OK"
        case .warning: return "SOON"
        case .critical: return "STOP"
        case .unavailable: return "—"
        }
    }

    private static func monitorName(_ raw: String) -> String {
        switch raw {
        case "EVAP": return "EVAP"
        case "CATALYST", "HEATED_CATALYST": return "catalyst"
        case "O2_SENSOR": return "O2 sensor"
        case "O2_HEATER": return "O2 heater"
        case "EGR", "EGR_VVT": return "EGR"
        case "SECONDARY_AIR": return "secondary air"
        default: return raw.lowercased().replacingOccurrences(of: "_", with: " ")
        }
    }

    private static func codeNames(_ codes: [String]) -> String {
        let names = codes.prefix(3).map(ReadingText.shortDtcName).joined(separator: ", ")
        return codes.count > 3 ? "\(names) +\(codes.count - 3)" : names
    }

    public static func detail(_ o: CheckOutcome, formatter: UnitFormatter? = nil) -> String {
        let v = o.value.map { Int($0) } ?? 0
        let t = o.total ?? 0
        let distanceText = o.secondaryValue.map { km in
            formatter?.formatDistance(km) ?? "\(Int(km.rounded()).formatted()) km"
        }
        switch o.reason {
        case .noData: return "Not reported by this car"
        case .normal:
            switch o.item {
            case .faultCodes: return "No fault codes"
            case .readiness:
                if t == 0 {
                    if let distanceText {
                        return "Codes last cleared \(distanceText) ago"
                    }
                    return "Not reported by this car"
                }
                if let distanceText {
                    return "All \(t) ready · codes last cleared \(distanceText) ago"
                }
                return "All \(t) ready for inspection"
            case .cooling: return "Normal operating temperature"
            case .fuelMixture: return "Long-term trim within ±10 %"
            case .sensors: return "\(v) of \(t) readings responding"
            case .charging: return "Charging normally at idle"
            case .misfires:
                if let cyl = o.secondaryValue {
                    return "0 in the last 10 drives · \(Int(cyl)) cylinders"
                }
                return "0 in the last 10 drives"
            }
        case .codesStored: return "\(codeNames(o.items)) · service soon"
        case .misfireCode: return "\(codeNames(o.items)) · stop when safe"
        case .codesPending: return "\(codeNames(o.items)) · not confirmed yet"
        case .monitorsIncomplete:
            if let distanceText {
                return "\(v) of \(t) ready · codes last cleared \(distanceText) ago"
            }
            return "\(v) of \(t) ready · \(o.items.map(monitorName).joined(separator: ", ")) still testing"
        case .clearedRecently:
            if let distanceText {
                return "Cleared recently · \(distanceText) ago"
            }
            return "Codes cleared recently"
        case .misfiresCounted:
            if let cyl = o.secondaryValue {
                return "\(v) in the last 10 drives · \(Int(cyl)) cylinders"
            }
            return "\(v) in the last 10 drives"
        case .chargingNormal: return "Charging normally at idle"
        case .chargingLow: return "Alternator may not be charging"
        case .chargingHigh: return "Charging voltage too high"
        case .batteryOkEngineOff: return "Engine off · battery OK"
        case .batteryLow: return "Battery low with the engine off"
        case .warmingUp: return "Still warming up"
        case .coolantHigh: return "Running hot"
        case .coolantCritical: return "Overheating"
        case .coolantRising: return "Temperature still rising at idle"
        case .engineNotWarm: return "Checked once the engine is warm"
        case .trimOutOfRange: return "Long-term trim beyond ±10 %"
        case .totalTrimOutOfRange: return "Total trim beyond ±25 %"
        case .someNotResponding: return "\(v) of \(t) readings responding"
        }
    }

    public static func value(_ o: CheckOutcome, formatter: UnitFormatter) -> String? {
        if o.level == .unavailable && o.reason == .noData { return nil }
        guard let v = o.value else { return nil }
        switch o.item {
        case .faultCodes: return v == 0 ? "None" : "\(Int(v))"
        case .readiness:
            guard let total = o.total, total > 0 else { return nil }
            return "\(Int(v))/\(total)"
        case .charging: return String(format: "%.1f V", v)
        case .cooling: return formatter.formatTemperature(v)
        case .fuelMixture: return String(format: v > 0 ? "+%.1f %%" : "%.1f %%", v)
        case .sensors: return "\(Int(v))"
        case .misfires: return "\(Int(v))"
        }
    }
}
