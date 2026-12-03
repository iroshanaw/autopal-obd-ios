import SwiftUI
import AutopalCore

/// Adapter connection screen supporting BLE discovery, Wi-Fi configuration, and Simulated Scenarios (UI_DESIGN-iOS §5).
public struct AdapterSetupView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    
    @State private var selectedTab: AdapterTab = .bluetooth
    @State private var wifiHost: String = "192.168.0.10"
    @State private var wifiPort: String = "35000"
    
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
        .navigationTitle("OBD Adapter")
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
            Text("BLUETOOTH LE ADAPTER")
                .font(.caption.bold())
                .foregroundStyle(AutopalTokens.inkMuted)
            
            // Connect to default / known IOS-VLINK button
            Button {
                appModel.connectBle(peripheralName: "IOS-VLINK")
            } label: {
                HStack {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.title3)
                        .foregroundStyle(AutopalTokens.primary)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("IOS-VLINK")
                            .font(.headline)
                            .foregroundStyle(AutopalTokens.ink)
                        Text("Default BLE UART • 18F0 / 2AF0 / 2AF1")
                            .font(.footnote)
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                    
                    Spacer()
                    
                    Text("Connect")
                        .font(.subheadline.bold())
                        .foregroundStyle(AutopalTokens.primary)
                }
                .padding(AutopalTokens.Spacing.s3)
                .background(AutopalTokens.surface)
                .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.sm))
            }
            .buttonStyle(.plain)
            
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
    
    private var wifiSection: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s3) {
            Text("WI-FI OBD-II ADAPTER")
                .font(.caption.bold())
                .foregroundStyle(AutopalTokens.inkMuted)
            
            VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s3) {
                Text("How to connect:")
                    .font(.subheadline.bold())
                    .foregroundStyle(AutopalTokens.ink)
                
                VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
                    Label("Plug your Wi-Fi adapter into the OBD port", systemImage: "1.circle.fill")
                    Label("Join the adapter Wi-Fi in iOS Settings (e.g. WiFi_OBDII)", systemImage: "2.circle.fill")
                    Label("Cellular data remains active for maps and music", systemImage: "3.circle.fill")
                }
                .font(.footnote)
                .foregroundStyle(AutopalTokens.inkMuted)
                
                Divider()
                
                HStack {
                    Text("Host IP")
                        .font(.footnote.bold())
                        .foregroundStyle(AutopalTokens.inkMuted)
                    Spacer()
                    TextField("192.168.0.10", text: $wifiHost)
                        .font(.footnote.monospaced())
                        .multilineTextAlignment(.trailing)
                }
                
                HStack {
                    Text("Port")
                        .font(.footnote.bold())
                        .foregroundStyle(AutopalTokens.inkMuted)
                    Spacer()
                    TextField("35000", text: $wifiPort)
                        .font(.footnote.monospaced())
                        .multilineTextAlignment(.trailing)
                }
                
                Button {
                    let portInt = Int(wifiPort) ?? 35000
                    appModel.connectWifi(host: wifiHost.trimmingCharacters(in: .whitespacesAndNewlines), port: portInt)
                } label: {
                    HStack {
                        Spacer()
                        Image(systemName: "wifi")
                        Text(isConnected ? "Reconnect Wi-Fi" : "Connect to Wi-Fi Adapter")
                            .font(.subheadline.bold())
                        Spacer()
                    }
                    .padding(.vertical, AutopalTokens.Spacing.s2)
                    .foregroundStyle(AutopalTokens.surface)
                    .background(AutopalTokens.primary)
                    .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.sm))
                }
                .buttonStyle(.plain)
                .padding(.top, AutopalTokens.Spacing.s2)
            }
            .padding(AutopalTokens.Spacing.s3)
            .background(AutopalTokens.surface)
            .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.sm))
        }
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
