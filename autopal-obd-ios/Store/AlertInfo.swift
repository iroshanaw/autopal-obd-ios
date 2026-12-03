import Foundation
import AutopalCore

public enum AlertSeverity: String, Sendable, Comparable {
    case warning = "warning"
    case critical = "critical"
    
    public static func < (lhs: AlertSeverity, rhs: AlertSeverity) -> Bool {
        lhs == .warning && rhs == .critical
    }
}

public struct AlertItem: Identifiable, Sendable, Equatable {
    public let id: AlertId
    public let severity: AlertSeverity
    public let headline: String
    public let advice: String
    /// One short line for CarPlay alerts / car banners (Android AlertText.carAdvice).
    public let carAdvice: String
    
    public init(id: AlertId) {
        self.id = id
        // Wording identical to Android AlertText.kt (docs/PARITY.md).
        switch id {
        case .coolantCritical:
            self.severity = .critical
            self.headline = "Engine overheating"
            self.advice = "Stop when safe and switch the engine off. Don't open the radiator cap while it's hot. Get it checked today."
            self.carAdvice = "Stop when safe and switch the engine off"
        case .coolantHigh:
            self.severity = .warning
            self.headline = "Coolant hot"
            self.advice = "Ease off and switch the A/C off to let the engine cool. If it keeps rising, stop when safe."
            self.carAdvice = "Ease off and switch the A/C off"
        case .coolantRising:
            self.severity = .warning
            self.headline = "Coolant rising"
            self.advice = "The temperature is climbing. Ease off and watch the coolant reading."
            self.carAdvice = "Ease off and watch the coolant"
        case .chargingLow:
            self.severity = .warning
            self.headline = "Battery not charging"
            self.advice = "The alternator may not be charging. Switch off extras like A/C and heated seats, and get it checked today."
            self.carAdvice = "Switch off extras · get it checked today"
        case .batteryLow:
            self.severity = .warning
            self.headline = "Battery low"
            self.advice = "The battery is low with the engine off. Start the engine soon or charge the battery."
            self.carAdvice = "Start the engine or charge the battery"
        case .chargingHigh:
            self.severity = .critical
            self.headline = "Charging voltage too high"
            self.advice = "Charging voltage is too high and can damage the battery and electronics. Stop when safe and get it checked today."
            self.carAdvice = "Stop when safe · get it checked today"
        case .overRev:
            self.severity = .warning
            self.headline = "Engine speed too high"
            self.advice = "Ease off. Shift up or reduce throttle to bring engine speed down."
            self.carAdvice = "Ease off"
        case .fuelLow:
            self.severity = .warning
            self.headline = "Fuel low"
            self.advice = "Plan a fuel stop soon."
            self.carAdvice = "Plan a fuel stop"
        case .fuelCritical:
            self.severity = .critical
            self.headline = "Fuel very low"
            self.advice = "Refuel at the next station. Running dry can damage the fuel pump."
            self.carAdvice = "Refuel at the next station"
        case .trimLeanRich:
            self.severity = .warning
            self.headline = "Fuel mixture out of range"
            self.advice = "The engine is correcting its fuel mixture a lot. Often a vacuum leak or sensor. Get it checked soon."
            self.carAdvice = "Get it checked soon"
        case .trimTotal:
            self.severity = .warning
            self.headline = "Fuel mixture out of range"
            self.advice = "The engine is correcting its fuel mixture a lot. Often a vacuum leak or sensor. Get it checked soon."
            self.carAdvice = "Get it checked soon"
        case .newDtcStored:
            self.severity = .warning
            self.headline = "Check engine fault stored"
            self.advice = "Your car stored a fault code. Open Faults to see what it means and get it checked soon."
            self.carAdvice = "Check codes when parked"
        case .newDtcPending:
            self.severity = .warning
            self.headline = "Possible fault detected"
            self.advice = "The car saw a possible fault once. Open Faults; if it repeats it will become a stored code."
            self.carAdvice = "Check codes when parked"
        case .misfire:
            self.severity = .critical
            self.headline = "Engine misfire"
            self.advice = "A misfire can damage the catalytic converter. Ease off, avoid hard acceleration, and get it checked today."
            self.carAdvice = "Ease off · get it checked today"
        }
    }
}

extension AlertItem {
    /// Headline with the live reading, as on Android ("Coolant hot · 114 °C", "Battery not charging · 12.4 V").
    @MainActor
    public func displayHeadline(store: VehicleStore, formatter: UnitFormatter? = nil) -> String {
        let fmt = formatter ?? AppModel.shared?.settingsStore.unitFormatter
        switch id {
        case .coolantHigh, .coolantCritical, .coolantRising:
            if let c = store.coolantTempC {
                return "\(headline) · \(fmt?.formatTemperature(c) ?? "\(Int(c.rounded())) °C")"
            }
        case .chargingLow, .batteryLow, .chargingHigh:
            if let v = store.batteryVoltage { return "\(headline) · \(String(format: "%.1f V", v))" }
        case .fuelLow, .fuelCritical:
            if let f = store.fuelLevel { return "\(headline) · \(Int(f)) %" }
        default:
            break
        }
        return headline
    }
}
