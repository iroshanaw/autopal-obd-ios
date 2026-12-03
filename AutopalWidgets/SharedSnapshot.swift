import Foundation
import SwiftUI

/// Snapshot written to the App Group container by the main app and read by WidgetKit.
/// Widgets never claim live data and display their data age (UI_DESIGN-iOS §8).
nonisolated public struct SharedSnapshot: Codable, Sendable {
    public static let appGroupSuite = "group.com.obdla.app"
    
    public var vehicleName: String
    public var verdictTitle: String
    public var verdictSeverity: String
    public var coolantTempC: Double?
    public var batteryVoltage: Double?
    public var fuelLevel: Double?
    public var alertHeadline: String?
    public var timestamp: Date
    
    public init(
        vehicleName: String = "Toyota Wigo",
        verdictTitle: String = "Healthy",
        verdictSeverity: String = "healthy",
        coolantTempC: Double? = 90.0,
        batteryVoltage: Double? = 14.1,
        fuelLevel: Double? = 75.0,
        alertHeadline: String? = nil,
        timestamp: Date = .now
    ) {
        self.vehicleName = vehicleName
        self.verdictTitle = verdictTitle
        self.verdictSeverity = verdictSeverity
        self.coolantTempC = coolantTempC
        self.batteryVoltage = batteryVoltage
        self.fuelLevel = fuelLevel
        self.alertHeadline = alertHeadline
        self.timestamp = timestamp
    }
    
    /// Reads the latest snapshot from App Group storage.
    public static func read() -> SharedSnapshot {
        guard let defaults = UserDefaults(suiteName: appGroupSuite),
              let data = defaults.data(forKey: "shared_vehicle_snapshot"),
              let snapshot = try? JSONDecoder().decode(SharedSnapshot.self, from: data) else {
            return SharedSnapshot()
        }
        return snapshot
    }
    
    /// Writes the snapshot to App Group storage.
    public func write() {
        guard let defaults = UserDefaults(suiteName: Self.appGroupSuite),
              let data = try? JSONEncoder().encode(self) else {
            return
        }
        defaults.set(data, forKey: "shared_vehicle_snapshot")
    }
    
    /// Preferred color scheme stored in the App Group (`nil` for System, `.light`, or `.dark`).
    public static var preferredColorScheme: ColorScheme? {
        guard let defaults = UserDefaults(suiteName: appGroupSuite),
              let raw = defaults.string(forKey: "appearance") else {
            return nil
        }
        switch raw {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
    
    /// Whether the user selected Fahrenheit in the App Group (`temperatureUnit == "fahrenheit"`).
    public static var usesFahrenheit: Bool {
        guard let defaults = UserDefaults(suiteName: appGroupSuite),
              let raw = defaults.string(forKey: "temperatureUnit") else {
            return Locale.current.measurementSystem == .us
        }
        return raw == "fahrenheit"
    }
    
    /// Formats a Celsius temperature according to the App Group temperature unit setting.
    public static func formatTemperature(_ celsius: Double, compact: Bool = false) -> String {
        if usesFahrenheit {
            let f = Int(round((celsius * 9.0 / 5.0) + 32.0))
            return compact ? "\(f)°" : "\(f) °F"
        } else {
            let c = Int(round(celsius))
            return compact ? "\(c)°" : "\(c) °C"
        }
    }
    
    /// Human-readable data age to satisfy "Always show data age; never imply live data in widgets".
    public var ageDescription: String {
        let seconds = max(0, Int(-timestamp.timeIntervalSinceNow))
        if seconds < 60 {
            return "Just now"
        } else if seconds < 3600 {
            let mins = seconds / 60
            return "\(mins)m ago"
        } else if seconds < 86400 {
            let hours = seconds / 3600
            return "\(hours)h ago"
        } else {
            let days = seconds / 86400
            return "\(days)d ago"
        }
    }
}
