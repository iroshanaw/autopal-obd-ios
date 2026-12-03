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

/// Saved vehicle configuration keyed by discovery fingerprint (CAPABILITY-MODEL §2.3).
public struct SavedVehicleProfile: Codable, Equatable, Sendable {
    public var name: String
    public var fuelType: String
    public var redlineRpm: Double
    public var vehicleEngine: String
    public var vehicleYear: String

    public init(
        name: String = SettingsStore.defaultVehicleName,
        fuelType: String = "Petrol",
        redlineRpm: Double = 6500,
        vehicleEngine: String = "",
        vehicleYear: String = ""
    ) {
        self.name = name
        self.fuelType = fuelType
        self.redlineRpm = redlineRpm
        self.vehicleEngine = vehicleEngine
        self.vehicleYear = vehicleYear
    }
}

/// Stores user settings in the App Group container (group.com.obdla.app)
/// so widgets and Live Activities follow the same appearance and units.
@Observable
@MainActor
public final class SettingsStore {
    private let defaults: UserDefaults
    private var isLoadingProfile = false
    /// Preserved once when migrating pre-fingerprint App Group defaults so the first connected car inherits them.
    private var pendingLegacyMigration: SavedVehicleProfile?
    /// Tracks whether the user explicitly edited the current car (e.g. in Setup step 4) before discovery finished.
    public var hasEditedActiveCarInSession = false

    private enum Keys {
        static let savedVehiclesByFingerprint = "savedVehiclesByFingerprint"
        static let activeFingerprint = "activeFingerprint"
        static let migratedToFingerprint = "didMigrateVehicleProfileToFingerprint_v1"
        static let legacyVinProfiles = "vehicleProfilesByVin"
        static let legacyVehicleByVin = "savedVehiclesByVin"
        static let lastVin = "vin"
    }
    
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

    /// Fingerprint key of the active car (VIN when 17 valid characters, otherwise SHA-256 of capabilities).
    public private(set) var activeFingerprint: String? {
        didSet { defaults.set(activeFingerprint, forKey: Keys.activeFingerprint) }
    }

    /// Saved cars keyed by fingerprint.
    public private(set) var savedVehicles: [String: SavedVehicleProfile] = [:]
    
    /// Petrol / Diesel / Hybrid, chosen in Setup (same options as Android).
    public var fuelType: String {
        didSet {
            defaults.set(fuelType, forKey: "fuelType")
            if !isLoadingProfile {
                hasEditedActiveCarInSession = true
                persistActiveProfile()
            }
        }
    }

    /// Engine redline in RPM (defaults to 6,500 rpm, editable per car in Vehicle details).
    public var redlineRpm: Double {
        didSet {
            defaults.set(redlineRpm, forKey: "redlineRpm")
            if !isLoadingProfile {
                hasEditedActiveCarInSession = true
                persistActiveProfile()
            }
        }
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
            if !isLoadingProfile {
                hasEditedActiveCarInSession = true
                persistActiveProfile()
            }
            WidgetCenter.shared.reloadTimelines(ofKind: "VehicleHealthWidget")
        }
    }
    
    public var vehicleEngine: String {
        didSet {
            defaults.set(vehicleEngine, forKey: "vehicleEngine")
            if !isLoadingProfile {
                persistActiveProfile()
            }
        }
    }
    
    public var vehicleYear: String {
        didSet {
            defaults.set(vehicleYear, forKey: "vehicleYear")
            if !isLoadingProfile {
                persistActiveProfile()
            }
        }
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
        let savedRedline = defaults.double(forKey: "redlineRpm")
        self.redlineRpm = savedRedline > 0 ? savedRedline : 6500
        
        // Demo mode (default true for initial review and preview)
        self.isDemoMode = defaults.object(forKey: "isDemoMode") as? Bool ?? true
        
        // Demo scenario
        let savedScenario = defaults.string(forKey: "demoScenario")
        self.demoScenario = savedScenario.flatMap(SimulatedElm327Transport.Scenario.init) ?? .normal
        
        // Vehicle details (neutral defaults: never show a test car to customers)
        self.vehicleName = defaults.string(forKey: "vehicleName") ?? Self.defaultVehicleName
        self.vehicleEngine = defaults.string(forKey: "vehicleEngine") ?? ""
        self.vehicleYear = defaults.string(forKey: "vehicleYear") ?? ""
        self.activeFingerprint = defaults.string(forKey: Keys.activeFingerprint)

        if let data = defaults.data(forKey: Keys.savedVehiclesByFingerprint),
           let decoded = try? JSONDecoder().decode([String: SavedVehicleProfile].self, from: data) {
            self.savedVehicles = decoded
        }

        migrateLegacyVinDataIfNeeded()
        if let fp = activeFingerprint, let profile = savedVehicles[fp] {
            applyProfile(profile)
        }
    }
    
    public static let defaultVehicleName = "Your car"

    /// One-time migration from pre-fingerprint App Group keys (`vehicleProfilesByVin`,
    /// `savedVehiclesByVin`, flat `vehicleName` / `fuelType` / `vin`).
    private func migrateLegacyVinDataIfNeeded() {
        guard !defaults.bool(forKey: Keys.migratedToFingerprint) else { return }
        defaults.set(true, forKey: Keys.migratedToFingerprint)

        var changed = false
        for legacyDictKey in [Keys.legacyVinProfiles, Keys.legacyVehicleByVin] {
            if let data = defaults.data(forKey: legacyDictKey),
               let dict = try? JSONDecoder().decode([String: SavedVehicleProfile].self, from: data) {
                for (key, profile) in dict {
                    let normalized = key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    if !normalized.isEmpty, savedVehicles[normalized] == nil {
                        savedVehicles[normalized] = profile
                        changed = true
                    }
                }
            }
        }

        let flatName = defaults.string(forKey: "vehicleName")
        let flatFuel = defaults.string(forKey: "fuelType") ?? "Petrol"
        let flatEngine = defaults.string(forKey: "vehicleEngine") ?? ""
        let flatYear = defaults.string(forKey: "vehicleYear") ?? ""
        let flatRedline = defaults.double(forKey: "redlineRpm")
        let hasCustomFlat = (flatName != nil && flatName != Self.defaultVehicleName)
            || !flatEngine.isEmpty || !flatYear.isEmpty || defaults.string(forKey: "fuelType") != nil
        let flatProfile = SavedVehicleProfile(
            name: flatName ?? Self.defaultVehicleName,
            fuelType: flatFuel,
            redlineRpm: flatRedline > 0 ? flatRedline : 6500,
            vehicleEngine: flatEngine,
            vehicleYear: flatYear
        )

        if let legacyVin = defaults.string(forKey: Keys.lastVin), Fingerprint.isValidVin(legacyVin) {
            let key = legacyVin.uppercased()
            if savedVehicles[key] == nil {
                savedVehicles[key] = flatProfile
                changed = true
            }
            if activeFingerprint == nil {
                activeFingerprint = key
            }
        } else if hasCustomFlat && savedVehicles.isEmpty {
            // Preserve the legacy car's name/fuel until the first fingerprint discovery resolves.
            pendingLegacyMigration = flatProfile
        }

        if changed {
            saveVehiclesDictionary()
        }
    }

    /// Binds this session to the discovered car fingerprint. Loads an existing profile if known,
    /// migrates any VIN-keyed/legacy entry on first encounter, or records a fresh profile.
    public func bindVehicle(fingerprint: String, vin: String? = nil) {
        let key = Fingerprint.isValidVin(vin) ? vin!.uppercased() : fingerprint
        guard !key.isEmpty else { return }

        if let existing = savedVehicles[key] {
            activeFingerprint = key
            if !hasEditedActiveCarInSession {
                applyProfile(existing)
            } else {
                persistActiveProfile()
            }
            pendingLegacyMigration = nil
            return
        }

        if let vin, Fingerprint.isValidVin(vin), let vinEntry = savedVehicles[vin.uppercased()] {
            savedVehicles[key] = vinEntry
            saveVehiclesDictionary()
            activeFingerprint = key
            if !hasEditedActiveCarInSession {
                applyProfile(vinEntry)
            } else {
                persistActiveProfile()
            }
            pendingLegacyMigration = nil
            return
        }

        activeFingerprint = key
        if hasEditedActiveCarInSession {
            persistActiveProfile()
        } else if let legacy = pendingLegacyMigration {
            pendingLegacyMigration = nil
            applyProfile(legacy)
            persistActiveProfile()
        } else {
            let fresh = SavedVehicleProfile()
            applyProfile(fresh)
            savedVehicles[key] = fresh
            saveVehiclesDictionary()
        }
    }

    /// Updates and stores the active car's name and fuel type (called from Setup step 4).
    public func saveCurrentCar(name: String, fuelType: String, fingerprint: String? = nil, vin: String? = nil) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        isLoadingProfile = true
        self.vehicleName = cleanName.isEmpty ? "My car" : cleanName
        self.fuelType = fuelType
        isLoadingProfile = false
        defaults.set(self.vehicleName, forKey: "vehicleName")
        defaults.set(self.fuelType, forKey: "fuelType")
        hasEditedActiveCarInSession = true
        if let fingerprint, !fingerprint.isEmpty {
            let key = Fingerprint.isValidVin(vin) ? vin!.uppercased() : fingerprint
            activeFingerprint = key
        }
        persistActiveProfile()
        WidgetCenter.shared.reloadTimelines(ofKind: "VehicleHealthWidget")
    }

    public func resetSessionEdits() {
        hasEditedActiveCarInSession = false
    }

    private func applyProfile(_ profile: SavedVehicleProfile) {
        isLoadingProfile = true
        vehicleName = profile.name
        fuelType = profile.fuelType
        redlineRpm = profile.redlineRpm
        vehicleEngine = profile.vehicleEngine
        vehicleYear = profile.vehicleYear
        isLoadingProfile = false
        defaults.set(vehicleName, forKey: "vehicleName")
        defaults.set(fuelType, forKey: "fuelType")
        defaults.set(redlineRpm, forKey: "redlineRpm")
        defaults.set(vehicleEngine, forKey: "vehicleEngine")
        defaults.set(vehicleYear, forKey: "vehicleYear")
        WidgetCenter.shared.reloadTimelines(ofKind: "VehicleHealthWidget")
    }

    private func persistActiveProfile() {
        guard let key = activeFingerprint, !key.isEmpty else { return }
        savedVehicles[key] = SavedVehicleProfile(
            name: vehicleName,
            fuelType: fuelType,
            redlineRpm: redlineRpm,
            vehicleEngine: vehicleEngine,
            vehicleYear: vehicleYear
        )
        saveVehiclesDictionary()
    }

    private func saveVehiclesDictionary() {
        if let data = try? JSONEncoder().encode(savedVehicles) {
            defaults.set(data, forKey: Keys.savedVehiclesByFingerprint)
        }
    }
    
    /// Wipes every stored value in the App Group and restores defaults ("Delete all data").
    public func deleteAllData(suiteName: String = "group.com.obdla.app") {
        defaults.removePersistentDomain(forName: suiteName)
        defaults.synchronize()
        pendingLegacyMigration = nil
        hasEditedActiveCarInSession = false
        isLoadingProfile = true
        savedVehicles = [:]
        activeFingerprint = nil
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
        redlineRpm = 6500
        savedAdapterId = nil
        savedAdapterName = nil
        fuelType = "Petrol"
        setupDone = false
        isLoadingProfile = false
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
