import SwiftUI
import AutopalCore

/// App configuration, vehicle profile, and units settings screen (UI_DESIGN-iOS §5).
public struct SettingsView: View {
    @Environment(AppModel.self) private var appModel
    @State private var showingResetAlert = false
    
    public init() {}
    
    private static var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.9.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        // Apple allows only numbers in the version, so betas are 0.x.y and the build number is the beta number:
        // 0.9.0 (1) is shown as "0.9.0-beta.1", like Android's versionName. 1.0.0 and later show "1.0.0 (7)".
        if version.hasPrefix("0.") {
            return "\(version)-beta.\(build)"
        }
        return "\(version) (\(build))"
    }
    
    public var body: some View {
        NavigationStack {
            @Bindable var settings = appModel.settingsStore
            
            List {
                // Vehicle Profile Card
                Section {
                    NavigationLink {
                        VehicleDetailsView()
                    } label: {
                        vehicleProfileCard
                    }
                }
                
                // Connection
                Section("CONNECTION") {
                    NavigationLink {
                        AdapterSetupView()
                    } label: {
                        HStack {
                            Text("Adapter")
                            Spacer()
                            Text(appModel.vehicleStore.isConnected ? "Connected" : "Not connected")
                                .font(.footnote)
                                .foregroundStyle(appModel.vehicleStore.isConnected ? AutopalTokens.primary : AutopalTokens.inkMuted)
                        }
                    }
                    
                    Toggle(isOn: Binding(
                        get: { settings.isDemoMode },
                        set: { enabled in
                            if enabled {
                                appModel.connectDemo(scenario: settings.demoScenario)
                            } else {
                                appModel.connectBle()
                            }
                        }
                    )) {
                        Text("Demo mode")
                    }
                }
                
                // Appearance
                Section {
                    Picker("Theme", selection: $settings.appearance) {
                        ForEach(AppearanceSetting.allCases) { opt in
                            Text(opt.label).tag(opt)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("APPEARANCE")
                } footer: {
                    Text("System follows your iPhone. CarPlay always follows the car's own light or dark setting.")
                }
                
                // Units
                Section("UNITS") {
                    Picker("Temperature", selection: $settings.temperatureUnit) {
                        ForEach(UnitFormatter.TemperatureUnit.allCases) { unit in
                            Text(unit.label).tag(unit)
                        }
                    }
                    
                    Picker("Distance and speed", selection: $settings.speedUnit) {
                        ForEach(UnitFormatter.SpeedUnit.allCases) { unit in
                            Text(unit.label).tag(unit)
                        }
                    }
                    
                    Picker("Pressure", selection: $settings.pressureUnit) {
                        ForEach(UnitFormatter.PressureUnit.allCases) { unit in
                            Text(unit.label).tag(unit)
                        }
                    }
                }
                
                // Alerts (UI_DESIGN-iOS §8a: critical alerts can be muted, never switched off)
                Section {
                    Toggle(isOn: $settings.drivingAlertsEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Driving alerts")
                            Text("Coolant, charging and low fuel")
                                .font(.footnote)
                                .foregroundStyle(AutopalTokens.inkMuted)
                        }
                    }

                } header: {
                    Text("ALERTS")
                } footer: {
                    Text("Mute and Driving alerts only hide warnings. Critical alerts, like an overheating engine, always show.")
                }
                
                // Data
                Section("DATA") {
                    NavigationLink {
                        TrafficLogView()
                    } label: {
                        Text("Traffic log")
                    }
                    
                    Button(role: .destructive) {
                        showingResetAlert = true
                    } label: {
                        Text("Delete all data")
                            .foregroundStyle(AutopalTokens.critical)
                    }
                }
                
                // About
                Section("ABOUT") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(Self.versionString)
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                    
                    Text("Monitors live engine health and diagnostic codes. Obdla does not replace a professional mechanic.")
                        .font(.footnote)
                        .foregroundStyle(AutopalTokens.inkMuted)
                    
                    if AppLinks.pagesAreLive {
                        Link(destination: AppLinks.privacyPolicy) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Privacy policy")
                                Text("Obdla keeps your car data on this phone. No account, no ads, no cloud.")
                                    .font(.footnote)
                                    .foregroundStyle(AutopalTokens.inkMuted)
                            }
                        }
                        Link("Terms of use", destination: AppLinks.terms)
                    } else {
                        Text("Obdla keeps your car data on this phone. No account, no ads, no cloud.")
                            .font(.footnote)
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                }
            }
            .background(AutopalTokens.bg)
            .navigationTitle("Settings")
            .confirmationDialog("Delete all data?", isPresented: $showingResetAlert, titleVisibility: .visible) {
                Button("Delete all data", role: .destructive) {
                    appModel.deleteAllData()
                }
            } message: {
                Text("This disconnects the adapter and removes your car, readings, settings and saved adapter from this iPhone. It can't be undone.")
            }
        }
    }
    
    // MARK: - Vehicle Profile Card
    
    private var vehicleProfileCard: some View {
        HStack(spacing: AutopalTokens.Spacing.s3) {
            Image(systemName: "car.fill")
                .font(.system(size: 28))
                .foregroundStyle(AutopalTokens.primary)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(appModel.settingsStore.vehicleName)
                    .font(.headline)
                    .foregroundStyle(AutopalTokens.ink)
                let vinStatus = appModel.vehicleStore.vin != nil
                    ? "VIN read"
                    : (appModel.vehicleStore.capabilities != nil ? "No VIN" : "")
                let details = [
                    appModel.settingsStore.vehicleYear,
                    appModel.settingsStore.vehicleEngine,
                    appModel.settingsStore.fuelType.lowercased(),
                    vinStatus
                ]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                Text(details)
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.inkMuted)
            }
            
            Spacer()
        }
        .padding(.vertical, AutopalTokens.Spacing.s1)
    }
}
