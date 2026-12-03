import Foundation
import AutopalCore

/// Shared names and status words, identical to Android `ReadingText.kt` (docs/PARITY.md).
public enum ReadingText {

    /// Plain words for a fault code: name, one advice line, and whether it means "stop when safe".
    public struct DtcInfo: Sendable, Equatable {
        public let name: String
        public let advice: String
        public let critical: Bool
    }

    /// Shared table — identical to Android `ReadingText.dtcInfo` (docs/PARITY.md).
    public static func dtcInfo(_ code: String) -> DtcInfo {
        switch code {
        case "P0300": return DtcInfo(name: "Engine misfire", advice: "Unburned fuel can damage the catalytic converter. Ease off, avoid hard acceleration, and get it checked today.", critical: true)
        case "P0301": return DtcInfo(name: "Cylinder 1 misfire", advice: "Check the ignition coil, spark plug and injector for cylinder 1. Get it checked today.", critical: true)
        case "P0302": return DtcInfo(name: "Cylinder 2 misfire", advice: "Check the ignition coil, spark plug and injector for cylinder 2. Get it checked today.", critical: true)
        case "P0303": return DtcInfo(name: "Cylinder 3 misfire", advice: "Check the ignition coil, spark plug and injector for cylinder 3. Get it checked today.", critical: true)
        case "P0304": return DtcInfo(name: "Cylinder 4 misfire", advice: "Check the ignition coil, spark plug and injector for cylinder 4. Get it checked today.", critical: true)
        case "P0305": return DtcInfo(name: "Cylinder 5 misfire", advice: "Check the ignition coil, spark plug and injector for cylinder 5. Get it checked today.", critical: true)
        case "P0306": return DtcInfo(name: "Cylinder 6 misfire", advice: "Check the ignition coil, spark plug and injector for cylinder 6. Get it checked today.", critical: true)
        case "P0420": return DtcInfo(name: "Catalyst efficiency low", advice: "The catalytic converter is working below its threshold. Get the exhaust checked soon.", critical: false)
        case "P0430": return DtcInfo(name: "Catalyst efficiency low (bank 2)", advice: "The catalytic converter is working below its threshold. Get the exhaust checked soon.", critical: false)
        case "P0171": return DtcInfo(name: "Running lean", advice: "The engine gets too much air or too little fuel. Often a vacuum leak, air flow sensor or fuel pressure. Get it checked soon.", critical: false)
        case "P0172": return DtcInfo(name: "Running rich", advice: "The engine gets too much fuel. Check the air filter and air flow sensor. Get it checked soon.", critical: false)
        case "P0128": return DtcInfo(name: "Engine not warming up (thermostat)", advice: "The engine takes too long to warm up, usually a thermostat stuck open. Get it checked soon.", critical: false)
        case "P0133": return DtcInfo(name: "O2 sensor slow response", advice: "The oxygen sensor reacts slowly, which affects fuel economy. Get it checked soon.", critical: false)
        case "P0442": return DtcInfo(name: "Small evap leak", advice: "A small leak in the fuel vapour system. Check the fuel cap first.", critical: false)
        case "P0455": return DtcInfo(name: "Large evap leak", advice: "A large leak in the fuel vapour system. Check the fuel cap is closed, then get it checked.", critical: false)
        case "P0401": return DtcInfo(name: "EGR flow too low", advice: "Exhaust gas recirculation flow is too low. Get it checked soon.", critical: false)
        case "P0101": return DtcInfo(name: "Air flow sensor reading off", advice: "The mass air flow sensor reading is out of range. Get it checked soon.", critical: false)
        case "P0118": return DtcInfo(name: "Coolant temperature sensor high", advice: "The coolant temperature sensor reads out of range. Check the sensor wiring.", critical: false)
        case "P0562": return DtcInfo(name: "System voltage low", advice: "Charging voltage is below normal. Check the battery and alternator belt.", critical: false)
        default:
            let misfire = HealthCheck.isMisfire(code)
            return DtcInfo(name: misfire ? "Engine misfire" : "Fault \(code)",
                           advice: "Have a mechanic check the system for this code.", critical: misfire)
        }
    }

    /// Plain-language name, or nil for codes not in the table.
    public static func describeDtc(_ code: String) -> String? {
        let name = dtcInfo(code).name
        return name == "Fault \(code)" ? nil : name
    }

    /// Short names for lists ("Catalyst efficiency, O2 sensor").
    public static func shortDtcName(_ code: String) -> String {
        switch code {
        case "P0420", "P0430": return "Catalyst efficiency"
        case "P0133": return "O2 sensor"
        case "P0171": return "Running lean"
        case "P0172": return "Running rich"
        case "P0128": return "Thermostat"
        case "P0442", "P0455": return "Evap leak"
        case "P0401": return "EGR flow"
        case "P0101": return "Air flow sensor"
        default: return HealthCheck.isMisfire(code) ? "Misfire" : code
        }
    }

    /// Coolant status word: Overheating · Hot · Warming up · Normal (shared limits).
    public static func coolant(_ c: Double) -> String {
        if c >= HealthCheck.coolantCriticalC { return "Overheating" }
        if c >= HealthCheck.coolantWarnC { return "Hot" }
        if c < HealthCheck.engineWarmC { return "Warming up" }
        return "Normal"
    }

    /// Battery status word: Too high · Not charging · Charging · Low · OK.
    public static func battery(_ v: Double, rpm: Double?) -> String {
        let running = (rpm ?? 0) > HealthCheck.engineRunningRpm
        if running && v >= HealthCheck.chargingHighV { return "Too high" }
        if running && v <= HealthCheck.chargingLowV { return "Not charging" }
        if running { return "Charging" }
        return v < HealthCheck.batteryLowV ? "Low" : "OK"
    }
}
