import SwiftUI
import AutopalCore

/// Adapter connection screen supporting BLE discovery, Wi-Fi configuration, and Simulated Scenarios (UI_DESIGN-iOS §5).
public struct AdapterSetupView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    
    @State private var selectedTab: AdapterTab = .bluetooth
    
    public enum AdapterTab: String, CaseIterable, Identifiable {
        case bluetooth = "Bluetooth"
        case wifi = "Wi-Fi"
        case demo = "Demo"
        
        public var id: String { rawValue }
    }
    
    private var isConnected: Bool {
        appModel.vehicleStore.isConnected
    }
    
    public init() {}
    
    public var body: some View {
        ScrollView {
            VStack(spacing: AutopalTokens.Spacing.s4) {
                // Connected status card if connected
                if isConnected {
                    connectedStatusCard
                }
                
                // Segmented picker: Bluetooth / Wi-Fi / Demo
                Picker("Adapter Type", selection: $selectedTab) {
                    ForEach(AdapterTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                // Open on the tab that matches how the app is connected now.
                .onAppear {
                    if appModel.settingsStore.isDemoMode { selectedTab = .demo }
                }
                
                // Selected tab content
                switch selectedTab {
                case .bluetooth:
                    bleSection
                case .wifi:
                    wifiSection
                case .demo:
                    demoSection
                }
            }
            .padding(AutopalTokens.Spacing.s4)
        }
        .background(AutopalTokens.bg)
        .navigationTitle("Adapter")
        .navigationBarTitleDisplayMode(.inline)
    }
    
    // MARK: - Connected Status Card
    
    private var connectedStatusCard: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
            HStack {
                Circle()
                    .fill(AutopalTokens.primary)
                    .frame(width: 8, height: 8)
                Text("CONNECTED")
                    .font(.caption.bold())
                    .foregroundStyle(AutopalTokens.primary)
                Spacer()
                Button("Disconnect") {
                    appModel.disconnect()
                }
                .font(.footnote.bold())
                .foregroundStyle(AutopalTokens.critical)
            }
            
            Text(appModel.vehicleStore.elmVersion ?? "OBD-II Adapter")
                .font(.headline)
                .foregroundStyle(AutopalTokens.ink)
            
            if let proto = appModel.vehicleStore.protocolName {
                Text("Protocol: \(proto)")
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.inkMuted)
            }
            
            HStack(spacing: AutopalTokens.Spacing.s1) {
                Image(systemName: "lock.shield.fill")
                    .font(.caption)
                    .foregroundStyle(AutopalTokens.primary)
                Text("Keeps reading when iPhone is locked")
                    .font(.caption)
                    .foregroundStyle(AutopalTokens.inkMuted)
            }
            .padding(.top, 4)
        }
        .padding(AutopalTokens.Spacing.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AutopalTokens.surface)
        .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.sm))
    }
    
    // MARK: - BLE Section
    
    private var bleSection: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s3) {
            Text("BLUETOOTH ADAPTERS")
                .font(.caption.bold())
                .foregroundStyle(AutopalTokens.inkMuted)
            
            AdapterPickerView(autoConnectSingleVerified: !isConnected) { adapter in
                appModel.connect(to: adapter)
            }
            
            // Replug Tip Callout
            HStack(alignment: .top, spacing: AutopalTokens.Spacing.s2) {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(AutopalTokens.primary)
                    .font(.subheadline)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text("Switching from Android?")
                        .font(.footnote.bold())
                        .foregroundStyle(AutopalTokens.ink)
                    Text("Unplug your adapter for 5 seconds and replug before connecting to iPhone. Dual-mode adapters switch from Classic Bluetooth to BLE upon reboot.")
                        .font(.caption)
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
            }
            .padding(AutopalTokens.Spacing.s3)
            .background(AutopalTokens.surface)
            .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.sm))
        }
    }
    
    // MARK: - Wi-Fi Section
    
    /// Same as Android: Wi-Fi adapters are not offered in v1 (no Wi-Fi adapter tested yet).
    /// `WifiTransport` and `AppModel.connectWifi` stay in the code for a later release.
    private var wifiSection: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
            Text("Wi-Fi adapters: coming soon")
                .font(.headline)
                .foregroundStyle(AutopalTokens.ink)
            Text("Use a Bluetooth adapter for now, or try Demo to see how Obdla works.")
                .font(.footnote)
                .foregroundStyle(AutopalTokens.inkMuted)
        }
        .padding(AutopalTokens.Spacing.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AutopalTokens.surface)
        .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.sm))
    }
    
    // MARK: - Demo Section
    
    private var demoSection: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s3) {
            Text("SIMULATED VEHICLE SCENARIOS")
                .font(.caption.bold())
                .foregroundStyle(AutopalTokens.inkMuted)
            
            VStack(spacing: AutopalTokens.Spacing.s2) {
                scenarioButton(title: "Normal Driving", subtitle: "All readings within normal limits", scenario: .normal)
                scenarioButton(title: "Engine Overheat", subtitle: "Coolant temperature rises to 118 °C", scenario: .overheat)
                scenarioButton(title: "Charging System Fault", subtitle: "Alternator drops to 11.6 V", scenario: .chargingFault)
                scenarioButton(title: "Vacuum Intake Leak", subtitle: "Total fuel trim elevates to +26%", scenario: .vacuumLeak)
                scenarioButton(title: "Cylinder Misfire", subtitle: "Fault code P0300 stored in ECU", scenario: .misfire)
                scenarioButton(title: "No fuel level, no VIN", subtitle: "Slot 4 adapts to intake air, 3-cyl misfires, fingerprint ID", scenario: .noFuelLevelNoVin)
                scenarioButton(title: "Codes cleared recently", subtitle: "Cleared 40 km ago with incomplete emissions monitors", scenario: .codesCleared)
                scenarioButton(title: "Engine Off at Rest", subtitle: "Ignition off, resting battery 12.4 V", scenario: .ignitionOff)
                scenarioButton(title: "Link Dropout", subtitle: "Simulates connection loss after 5 cycles", scenario: .dropout)
            }
        }
    }
    
    private func scenarioButton(title: String, subtitle: String, scenario: SimulatedElm327Transport.Scenario) -> some View {
        let isCurrent = appModel.settingsStore.isDemoMode && appModel.settingsStore.demoScenario == scenario
        
        return Button {
            appModel.setDemoScenario(scenario)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.bold())
                        .foregroundStyle(isCurrent ? AutopalTokens.primary : AutopalTokens.ink)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
                
                Spacer()
                
                if isCurrent {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(AutopalTokens.primary)
                }
            }
            .padding(AutopalTokens.Spacing.s3)
            .background(AutopalTokens.surface)
            .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.sm))
            .overlay(
                RoundedRectangle(cornerRadius: AutopalTokens.Radius.sm)
                    .stroke(isCurrent ? AutopalTokens.primary : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }
}
