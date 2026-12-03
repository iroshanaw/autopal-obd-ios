import SwiftUI
import WidgetKit
import AutopalCore

public enum AppearanceSetting: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case light = "light"
    case dark = "dark"
    
    public var id: String { rawValue }
    
    public var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
    
    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Stores user settings in the App Group container (group.com.obdla.app)
/// so widgets and Live Activities follow the same appearance and units.
@Observable
@MainActor
public final class SettingsStore {
    private let defaults: UserDefaults
    
    public var appearance: AppearanceSetting {
        didSet {
            defaults.set(appearance.rawValue, forKey: "appearance")
            WidgetCenter.shared.reloadTimelines(ofKind: "VehicleHealthWidget")
        }
    }
    
    public var temperatureUnit: UnitFormatter.TemperatureUnit {
        didSet {
            defaults.set(temperatureUnit.rawValue, forKey: "temperatureUnit")
            WidgetCenter.shared.reloadTimelines(ofKind: "VehicleHealthWidget")
        }
    }
    
    public var speedUnit: UnitFormatter.SpeedUnit {
        didSet { defaults.set(speedUnit.rawValue, forKey: "speedUnit") }
    }
    
    public var pressureUnit: UnitFormatter.PressureUnit {
        didSet { defaults.set(pressureUnit.rawValue, forKey: "pressureUnit") }
    }
    
    public var drivingAlertsEnabled: Bool {
        didSet { defaults.set(drivingAlertsEnabled, forKey: "drivingAlertsEnabled") }
    }
    
    public var alertSoundEnabled: Bool {
        didSet { defaults.set(alertSoundEnabled, forKey: "alertSoundEnabled") }
    }
    
    public var muteDurationMinutes: Int {
        didSet { defaults.set(muteDurationMinutes, forKey: "muteDurationMinutes") }
    }
    
    /// Warnings are hidden until this time; critical alerts always show (same as Android AlertMuteController).
    /// Not kept across launches: a mute ends when the app restarts, which is the safe direction.
    public var alertsMutedUntil: Date? {
        didSet { defaults.set(alertsMutedUntil, forKey: "alertsMutedUntil") }
    }
    
    public var alertsMuted: Bool {
        guard let alertsMutedUntil else { return false }
        return alertsMutedUntil > Date()
    }
    
    /// Mutes warnings for `muteDurationMinutes`.
    public func muteAlerts() {
        alertsMutedUntil = Date().addingTimeInterval(TimeInterval(muteDurationMinutes * 60))
    }
    
    /// Adapter chosen in Setup or Settings › Adapter; reconnected on launch.
    public var savedAdapterId: String? {
        didSet { defaults.set(savedAdapterId, forKey: "savedAdapterId") }
    }
    
    public var savedAdapterName: String? {
        didSet { defaults.set(savedAdapterName, forKey: "savedAdapterName") }
    }
    
    /// Petrol / Diesel / Hybrid, chosen in Setup (same options as Android).
    public var fuelType: String {
        didSet { defaults.set(fuelType, forKey: "fuelType") }
    }
    
    public var setupDone: Bool {
        didSet { defaults.set(setupDone, forKey: "setupDone") }
    }
    
    public var isDemoMode: Bool {
        didSet { defaults.set(isDemoMode, forKey: "isDemoMode") }
    }
    
    public var demoScenario: SimulatedElm327Transport.Scenario {
        didSet { defaults.set(demoScenario.rawValue, forKey: "demoScenario") }
    }
    
    public var vehicleName: String {
        didSet {
            defaults.set(vehicleName, forKey: "vehicleName")
            WidgetCenter.shared.reloadTimelines(ofKind: "VehicleHealthWidget")
        }
    }
    
    public var vehicleEngine: String {
        didSet { defaults.set(vehicleEngine, forKey: "vehicleEngine") }
    }
    
    public var vehicleYear: String {
        didSet { defaults.set(vehicleYear, forKey: "vehicleYear") }
    }
    
    public init(suiteName: String = "group.com.obdla.app") {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        self.defaults = defaults
        
        // Appearance
        let savedAppearance = defaults.string(forKey: "appearance")
        self.appearance = savedAppearance.flatMap(AppearanceSetting.init) ?? .system
        
        // Region-based defaults
        let usesMetric = Locale.current.measurementSystem != .us
        
        // Temperature
        if let savedTemp = defaults.string(forKey: "temperatureUnit"),
           let unit = UnitFormatter.TemperatureUnit(rawValue: savedTemp) {
            self.temperatureUnit = unit
        } else {
            self.temperatureUnit = usesMetric ? .celsius : .fahrenheit
        }
        
        // Speed
        if let savedSpeed = defaults.string(forKey: "speedUnit"),
           let unit = UnitFormatter.SpeedUnit(rawValue: savedSpeed) {
            self.speedUnit = unit
        } else {
            self.speedUnit = usesMetric ? .kmh : .mph
        }
        
        // Pressure
        if let savedPressure = defaults.string(forKey: "pressureUnit"),
           let unit = UnitFormatter.PressureUnit(rawValue: savedPressure) {
            self.pressureUnit = unit
        } else {
            self.pressureUnit = usesMetric ? .kpa : .psi
        }
        
        // Switches
        self.drivingAlertsEnabled = defaults.object(forKey: "drivingAlertsEnabled") as? Bool ?? true
        self.alertSoundEnabled = defaults.object(forKey: "alertSoundEnabled") as? Bool ?? true
        self.muteDurationMinutes = 10 // fixed on both apps (docs/PARITY.md)
        self.alertsMutedUntil = nil
        defaults.removeObject(forKey: "alertsMutedUntil")
        self.setupDone = defaults.bool(forKey: "setupDone")
        self.savedAdapterId = defaults.string(forKey: "savedAdapterId")
        self.savedAdapterName = defaults.string(forKey: "savedAdapterName")
        self.fuelType = defaults.string(forKey: "fuelType") ?? "Petrol"
        
        // Demo mode (default true for initial review and preview)
        self.isDemoMode = defaults.object(forKey: "isDemoMode") as? Bool ?? true
        
        // Demo scenario
        let savedScenario = defaults.string(forKey: "demoScenario")
        self.demoScenario = savedScenario.flatMap(SimulatedElm327Transport.Scenario.init) ?? .normal
        
        // Vehicle details
        // Neutral defaults: never show the test car to customers.
        self.vehicleName = defaults.string(forKey: "vehicleName") ?? Self.defaultVehicleName
        self.vehicleEngine = defaults.string(forKey: "vehicleEngine") ?? ""
        self.vehicleYear = defaults.string(forKey: "vehicleYear") ?? ""
    }
    
    public static let defaultVehicleName = "Your car"
    
    /// Wipes every stored value in the App Group and restores defaults ("Delete all data").
    public func deleteAllData(suiteName: String = "group.com.obdla.app") {
        defaults.removePersistentDomain(forName: suiteName)
        defaults.synchronize()
        let fresh = SettingsStore(suiteName: suiteName)
        appearance = fresh.appearance
        temperatureUnit = fresh.temperatureUnit
        speedUnit = fresh.speedUnit
        pressureUnit = fresh.pressureUnit
        drivingAlertsEnabled = true
        alertSoundEnabled = true
        muteDurationMinutes = 10
        alertsMutedUntil = nil
        isDemoMode = false
        demoScenario = .normal
        vehicleName = Self.defaultVehicleName
        vehicleEngine = ""
        vehicleYear = ""
        savedAdapterId = nil
        savedAdapterName = nil
        fuelType = "Petrol"
        setupDone = false
        WidgetCenter.shared.reloadAllTimelines()
    }
    
    public var unitFormatter: UnitFormatter {
        UnitFormatter(
            temperatureUnit: temperatureUnit,
            speedUnit: speedUnit,
            pressureUnit: pressureUnit
        )
    }
}
