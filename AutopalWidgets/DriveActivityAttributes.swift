import ActivityKit
import Foundation

/// Activity attributes defining static configuration and dynamic state
/// for the Autopal active driving Live Activity (UI_DESIGN-iOS §8).
nonisolated public struct DriveActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var verdictTitle: String
        public var verdictSeverity: String
        public var coolantTempC: Double?
        public var batteryVoltage: Double?
        public var engineRpm: Double?
        public var fuelLevel: Double?
        public var slot4Id: String?
        public var slot4Title: String?
        public var slot4Value: Double?
        public var slot4Unit: String?
        public var slot4IsFuel: Bool
        public var alertHeadline: String?
        public var alertAdvice: String?
        public var timestamp: Date

        public init(
            verdictTitle: String,
            verdictSeverity: String,
            coolantTempC: Double? = nil,
            batteryVoltage: Double? = nil,
            engineRpm: Double? = nil,
            fuelLevel: Double? = nil,
            slot4Id: String? = "fuel_level",
            slot4Title: String? = "Fuel",
            slot4Value: Double? = nil,
            slot4Unit: String? = "%",
            slot4IsFuel: Bool = true,
            alertHeadline: String? = nil,
            alertAdvice: String? = nil,
            timestamp: Date = .now
        ) {
            self.verdictTitle = verdictTitle
            self.verdictSeverity = verdictSeverity
            self.coolantTempC = coolantTempC
            self.batteryVoltage = batteryVoltage
            self.engineRpm = engineRpm
            self.fuelLevel = slot4IsFuel ? (fuelLevel ?? slot4Value) : nil
            self.slot4Id = slot4Id
            self.slot4Title = slot4Title
            self.slot4Value = slot4Value ?? fuelLevel
            self.slot4Unit = slot4Unit
            self.slot4IsFuel = slot4IsFuel
            self.alertHeadline = alertHeadline
            self.alertAdvice = alertAdvice
            self.timestamp = timestamp
        }
    }

    public var vehicleName: String
    public var vehicleEngine: String

    public init(vehicleName: String = "Your car", vehicleEngine: String = "") {
        self.vehicleName = vehicleName
        self.vehicleEngine = vehicleEngine
    }
}
