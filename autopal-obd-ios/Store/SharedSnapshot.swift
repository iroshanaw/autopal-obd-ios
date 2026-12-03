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
    /// Slot 4 reading id (`fuel_level`, `intake_air`, `ambient`, or nil when none supported).
    public var slot4Id: String?
    /// Slot 4 display title (`Fuel`, `Intake air`, `Outside`, or nil when none supported).
    public var slot4Title: String?
    public var slot4Value: Double?
    public var slot4Unit: String?
    public var slot4IsFuel: Bool
    public var alertHeadline: String?
    public var timestamp: Date
    
    public init(
        vehicleName: String = "Your car",
        verdictTitle: String = "Healthy",
        verdictSeverity: String = "healthy",
        coolantTempC: Double? = 90.0,
        batteryVoltage: Double? = 14.1,
        fuelLevel: Double? = 75.0,
        slot4Id: String? = "fuel_level",
        slot4Title: String? = "Fuel",
        slot4Value: Double? = 75.0,
        slot4Unit: String? = "%",
        slot4IsFuel: Bool = true,
        alertHeadline: String? = nil,
        timestamp: Date = .now
    ) {
        self.vehicleName = vehicleName
        self.verdictTitle = verdictTitle
        self.verdictSeverity = verdictSeverity
        self.coolantTempC = coolantTempC
        self.batteryVoltage = batteryVoltage
        self.fuelLevel = slot4IsFuel ? (fuelLevel ?? slot4Value) : nil
        self.slot4Id = slot4Id
        self.slot4Title = slot4Title
        self.slot4Value = slot4Value
        self.slot4Unit = slot4Unit
        self.slot4IsFuel = slot4IsFuel
        self.alertHeadline = alertHeadline
        self.timestamp = timestamp
    }

    private enum CodingKeys: String, CodingKey {
        case vehicleName, verdictTitle, verdictSeverity, coolantTempC, batteryVoltage, fuelLevel
        case slot4Id, slot4Title, slot4Value, slot4Unit, slot4IsFuel
        case alertHeadline, timestamp
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vehicleName = try c.decodeIfPresent(String.self, forKey: .vehicleName) ?? "Your car"
        verdictTitle = try c.decodeIfPresent(String.self, forKey: .verdictTitle) ?? "Healthy"
        verdictSeverity = try c.decodeIfPresent(String.self, forKey: .verdictSeverity) ?? "healthy"
        coolantTempC = try c.decodeIfPresent(Double.self, forKey: .coolantTempC)
        batteryVoltage = try c.decodeIfPresent(Double.self, forKey: .batteryVoltage)
        let decodedFuel = try c.decodeIfPresent(Double.self, forKey: .fuelLevel)
        if c.contains(.slot4IsFuel) || c.contains(.slot4Id) || c.contains(.slot4Title) {
            slot4Id = try c.decodeIfPresent(String.self, forKey: .slot4Id)
            slot4Title = try c.decodeIfPresent(String.self, forKey: .slot4Title)
            slot4Value = try c.decodeIfPresent(Double.self, forKey: .slot4Value)
            slot4Unit = try c.decodeIfPresent(String.self, forKey: .slot4Unit)
            slot4IsFuel = try c.decodeIfPresent(Bool.self, forKey: .slot4IsFuel) ?? false
            fuelLevel = slot4IsFuel ? (decodedFuel ?? slot4Value) : nil
        } else if let decodedFuel {
            // Backward compatibility for legacy cached JSON containing fuelLevel.
            slot4Id = "fuel_level"
            slot4Title = "Fuel"
            slot4Value = decodedFuel
            slot4Unit = "%"
            slot4IsFuel = true
            fuelLevel = decodedFuel
        } else {
            slot4Id = nil
            slot4Title = nil
            slot4Value = nil
            slot4Unit = nil
            slot4IsFuel = false
            fuelLevel = nil
        }
        alertHeadline = try c.decodeIfPresent(String.self, forKey: .alertHeadline)
        timestamp = try c.decodeIfPresent(Date.self, forKey: .timestamp) ?? .now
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

    public var slot4SystemImage: String {
        switch slot4Id {
        case "fuel_level": return "fuelpump.fill"
        case "intake_air": return "wind"
        case "ambient": return "sun.max.fill"
        default: return "gauge.with.needle"
        }
    }

    public func formattedSlot4Value(compact: Bool = false) -> String? {
        guard let value = slot4Value else { return nil }
        switch slot4Id {
        case "fuel_level":
            return "\(Int(value.rounded()))%"
        case "intake_air", "ambient":
            return SharedSnapshot.formatTemperature(value, compact: compact)
        default:
            return String(format: "%.0f %@", value, slot4Unit ?? "").trimmingCharacters(in: .whitespaces)
        }
    }
    
    /// Human-readable data age to satisfy "Always show data age; never imply live data in widgets".
    /// Same words as Android `relativeAgo` and the design ("5 min ago").
    public var ageDescription: String {
        let minutes = max(0, Int(-timestamp.timeIntervalSinceNow)) / 60
        switch minutes {
        case ..<1: return "just now"
        case ..<60: return "\(minutes) min ago"
        case ..<(60 * 24): return "\(minutes / 60) h ago"
        case ..<(60 * 48): return "yesterday"
        default: return "\(minutes / (60 * 24)) days ago"
        }
    }
}
