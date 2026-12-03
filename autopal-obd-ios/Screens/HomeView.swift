import SwiftUI
import AutopalCore

/// Main telemetry dashboard screen displaying health verdict and 2×2 gauges (UI_DESIGN-iOS §5 & §6).
/// Adapts dynamically by container width:
/// - `< 300 pt` (narrow Split View): 2×2 gauges at 0.85×, title 28 pt
/// - `300–499 pt` (folded iPhone / Duo): standard compact layout, gauges 1.0×
/// - `500–839 pt` (unfolded Duo portrait): gauges at 1.45×, more rows visible
/// - `>= 840 pt` (unfolded Duo landscape / iPad): 2-pane layout (readings pane + health pane)
public struct HomeView: View {
    @Environment(AppModel.self) private var appModel
    @Binding var selectedTab: Int
    @State private var showingAdapterSheet = false
    @State private var containerWidth: CGFloat = 393
    
    public init(selectedTab: Binding<Int>) {
        self._selectedTab = selectedTab
    }
    
    private var isConnected: Bool {
        appModel.vehicleStore.isConnected
    }
    
    private var isNoEcu: Bool {
        appModel.vehicleStore.isNoEcu
    }
    
    /// Calculates the adaptive gauge scale based on container width (UI_DESIGN-iOS §6).
    private func gaugeScale(for width: CGFloat) -> CGFloat {
        if width < 300 {
            return 0.85
        } else if width >= 500 && width < 840 {
            return 1.45
        } else {
            return 1.0
        }
    }
    
    public var body: some View {
        NavigationStack {
            Group {
                if isNoEcu {
                    EngineOffView()
                } else {
                    adaptiveContent
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                containerWidth = newWidth
            }
            .background(AutopalTokens.bg)
            .navigationTitle(appModel.settingsStore.vehicleName)
            .navigationBarTitleDisplayMode(containerWidth < 300 ? .inline : .large)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    statusHeader
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        AdapterSetupView()
                    } label: {
                        Image(systemName: isConnected ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                            .foregroundStyle(isConnected ? AutopalTokens.primary : AutopalTokens.inkMuted)
                    }
                }
            }
            .sheet(isPresented: $showingAdapterSheet) {
                NavigationStack {
                    AdapterSetupView()
                }
            }
        }
    }
    
    // MARK: - Adaptive Content Routing (UI_DESIGN-iOS §6)
    
    @ViewBuilder
    private var adaptiveContent: some View {
        let scale = gaugeScale(for: containerWidth)
        let paddingAmount = containerWidth < 300 ? AutopalTokens.Spacing.s2 : AutopalTokens.Spacing.s4
        
        ScrollView {
            if containerWidth >= 680 {
                // Wide landscape / Unfolded Duo Landscape / iPad detail: Readings pane + Health pane side-by-side
                HStack(alignment: .top, spacing: AutopalTokens.Spacing.s4) {
                    // Left Pane: 2x2 Gauges + More Readings
                    VStack(spacing: AutopalTokens.Spacing.s4) {
                        gaugesGrid
                        if isConnected {
                            moreReadingsSection
                        }
                    }
                    .frame(maxWidth: .infinity)
                    
                    // Right Pane: Verdict / Disconnected Card + Quick System Health Summary
                    VStack(spacing: AutopalTokens.Spacing.s4) {
                        verdictOrDisconnectedSection
                        healthSummaryPane
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(paddingAmount)
                .environment(\.autopalGaugeScale, 1.0)
            } else {
                // Single-column stack (< 300 pt narrow Split View, 300–499 pt folded, 500–679 pt unfolded portrait)
                VStack(spacing: containerWidth < 300 ? AutopalTokens.Spacing.s3 : AutopalTokens.Spacing.s4) {
                    if containerWidth < 300 {
                        Text(appModel.settingsStore.vehicleName)
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(AutopalTokens.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    
                    verdictOrDisconnectedSection
                    
                    gaugesGrid
                    
                    if isConnected {
                        moreReadingsSection
                    }
                }
                .padding(paddingAmount)
                .environment(\.autopalGaugeScale, scale)
            }
        }
    }
    
    @ViewBuilder
    private var verdictOrDisconnectedSection: some View {
        if isConnected {
            VerdictCard(
                verdict: appModel.vehicleStore.verdict,
                primaryAlertText: appModel.vehicleStore.primaryAlert?.displayHeadline(store: appModel.vehicleStore),
                actionTitle: "Run health check",
                action: { selectedTab = 1 }
            )
        } else {
            disconnectedCard
        }
    }
    
    // MARK: - Landscape Health Pane (UI_DESIGN-iOS §6 Duo-Landscape)
    
    private var healthSummaryPane: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
            Text("SYSTEM HEALTH")
                .font(.caption.bold())
                .foregroundStyle(AutopalTokens.inkMuted)
                .padding(.horizontal, AutopalTokens.Spacing.s1)
            
            VStack(spacing: 0) {
                let temp = appModel.vehicleStore.coolantTempC
                let coolingWarn = temp != nil && temp! > 105
                CheckRow(
                    title: "Cooling System",
                    detail: coolingWarn ? "Coolant running hotter than normal" : "Radiator and thermostat normal",
                    value: temp.map { "\(Int($0)) °C" } ?? "—",
                    status: coolingWarn ? .warning : .pass
                )
                
                Divider().padding(.leading, 54)
                
                let volts = appModel.vehicleStore.batteryVoltage
                let chargeWarn = volts != nil && (volts! < 12.0 || volts! > 15.0)
                CheckRow(
                    title: "Electrical & Alternator",
                    detail: chargeWarn ? "Charging voltage outside nominal range" : "Alternator output nominal",
                    value: volts.map { String(format: "%.1f V", $0) } ?? "—",
                    status: chargeWarn ? .warning : .pass
                )
                
                Divider().padding(.leading, 54)
                
                let dtcCount = appModel.vehicleStore.storedDtcs.count
                CheckRow(
                    title: "Diagnostic Faults",
                    detail: dtcCount > 0 ? "\(dtcCount) trouble code(s) stored in ECU" : "No active fault codes recorded",
                    value: "\(dtcCount) DTCs",
                    status: dtcCount > 0 ? .warning : .pass
                )
            }
            .background(AutopalTokens.surface)
            .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.md, style: .continuous))
        }
    }
    
    // MARK: - Status Header
    
    private var statusHeader: some View {
        HStack(spacing: 6) {
            LiveDot(isLive: appModel.vehicleStore.isLive)
            Text(statusLineText)
                .font(.caption2.bold())
                .foregroundStyle(appModel.vehicleStore.isLive ? AutopalTokens.ink : AutopalTokens.inkMuted)
        }
    }
    
    private var statusLineText: String {
        if appModel.vehicleStore.isLive {
            if appModel.settingsStore.isDemoMode {
                return "DEMO • \(appModel.settingsStore.demoScenario.rawValue.uppercased())"
            } else {
                return "LIVE • BLE • \(appModel.vehicleStore.elmVersion ?? "OBD")"
            }
        } else if isConnected {
            return "CONNECTING"
        } else {
            return "OFFLINE"
        }
    }
    
    // MARK: - Disconnected Card
    
    private var disconnectedCard: some View {
        VStack(spacing: AutopalTokens.Spacing.s3) {
            Image(systemName: "cable.connector.slash")
                .font(.system(size: 36))
                .foregroundStyle(AutopalTokens.inkMuted)
                .padding(.top, AutopalTokens.Spacing.s2)
            
            Text("Not Connected")
                .font(.title3.bold())
                .foregroundStyle(AutopalTokens.ink)
            
            Text("Connect your OBD adapter to view live engine telemetry and driving health alerts.")
                .font(.footnote)
                .foregroundStyle(AutopalTokens.inkMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AutopalTokens.Spacing.s2)
            
            HStack(spacing: AutopalTokens.Spacing.s3) {
                Button {
                    showingAdapterSheet = true
                } label: {
                    Text("Connect")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AutopalTokens.primary)
                        .foregroundStyle(AutopalTokens.onPrimary)
                        .clipShape(Capsule())
                }
                
                Button {
                    appModel.connectDemo(scenario: .normal)
                } label: {
                    Text("Try Demo")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AutopalTokens.surface)
                        .foregroundStyle(AutopalTokens.ink)
                        .clipShape(Capsule())
                }
            }
            .padding(.top, AutopalTokens.Spacing.s1)
        }
        .padding(AutopalTokens.Spacing.s4)
        .frame(maxWidth: .infinity)
        .background(AutopalTokens.surface)
        .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.lg, style: .continuous))
    }
    
    // MARK: - 2x2 Gauges Grid
    
    private var gaugesGrid: some View {
        let gridSpacing = containerWidth < 300 ? AutopalTokens.Spacing.s2 : AutopalTokens.Spacing.s3
        return LazyVGrid(
            columns: [GridItem(.flexible(), spacing: gridSpacing), GridItem(.flexible(), spacing: gridSpacing)],
            spacing: gridSpacing
        ) {
            // Limits and status words are the shared ones (HealthCheck / ReadingText, same as Android).
            let store = appModel.vehicleStore
            let fmt = appModel.settingsStore.unitFormatter
            let overRev = 6500 * 0.92

            // Engine
            GaugeView(
                title: "Engine",
                value: store.engineRpm,
                unit: "rpm",
                minValue: 0,
                maxValue: 7000,
                warningThreshold: overRev,
                hasRedline: true,
                redlineStart: overRev,
                caption: store.engineRpm.map { $0 >= overRev ? "Ease off" : "Normal" }
            )

            // Coolant
            let coolant = store.coolantTempC
            GaugeView(
                title: "Coolant",
                value: coolant.map { fmt.convertTemperature($0) },
                unit: appModel.settingsStore.temperatureUnit.label,
                minValue: fmt.convertTemperature(40),
                maxValue: fmt.convertTemperature(130),
                warningThreshold: fmt.convertTemperature(HealthCheck.coolantWarnC),
                criticalThreshold: fmt.convertTemperature(HealthCheck.coolantCriticalC),
                caption: coolant.map { ReadingText.coolant($0) }
            )

            // Battery
            let volts = store.batteryVoltage
            let running = (store.engineRpm ?? 0) > HealthCheck.engineRunningRpm
            GaugeView(
                title: "Battery",
                value: volts,
                unit: "V",
                minValue: 10.0,
                maxValue: 16.0,
                warningThreshold: running ? HealthCheck.chargingLowV : HealthCheck.batteryLowV,
                isWarningBelow: true,
                decimalPlaces: 1,
                caption: volts.map { ReadingText.battery($0, rpm: store.engineRpm) }
            )

            // Fuel
            let fuel = store.fuelLevel
            GaugeView(
                title: "Fuel",
                value: fuel,
                unit: "%",
                minValue: 0,
                maxValue: 100,
                warningThreshold: 15,
                criticalThreshold: 7,
                isWarningBelow: true,
                caption: fuel.flatMap { $0 <= 7 ? "Very low" : ($0 <= 15 ? "Low" : nil) }
            )
        }
    }
    
    // MARK: - More Readings Section
    
    private var moreReadingsSection: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
            Text("More readings")
                .font(.caption.bold())
                .foregroundStyle(AutopalTokens.inkMuted)
                .padding(.horizontal, AutopalTokens.Spacing.s1)
            
            // Design (both apps): Speed · Long fuel trim · Intake air
            VStack(spacing: 0) {
                let fmt = appModel.settingsStore.unitFormatter
                readingRow(title: "Speed", value: appModel.vehicleStore.speed.map { fmt.formatSpeed($0) } ?? "—")
                Divider().padding(.leading, 16)
                readingRow(title: "Long fuel trim", value: appModel.vehicleStore.ltft.map { String(format: $0 > 0 ? "+%.1f %%" : "%.1f %%", $0) } ?? "—")
                Divider().padding(.leading, 16)
                readingRow(title: "Intake air", value: appModel.vehicleStore.intakeTemp.map { fmt.formatTemperature($0) } ?? "—")
            }
            .background(AutopalTokens.surface)
            .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.md, style: .continuous))
        }
    }
    
    private func readingRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.footnote)
                .foregroundStyle(AutopalTokens.ink)
            Spacer()
            Text(value)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(AutopalTokens.inkMuted)
        }
        .padding(.horizontal, AutopalTokens.Spacing.s3)
        .padding(.vertical, 12)
    }
}

// MARK: - iPhone Duo & Size Class Previews (UI_DESIGN-iOS §6)

#Preview("Duo Folded (393 pt)") {
    let model = AppModel()
    model.settingsStore.setupDone = true
    return MainTabView()
        .environment(model)
        .frame(width: 393, height: 852)
}

#Preview("Duo Narrow Split View (280 pt)") {
    let model = AppModel()
    model.settingsStore.setupDone = true
    return MainTabView()
        .environment(model)
        .frame(width: 280, height: 852)
}

#Preview("Duo Unfolded Portrait (672 pt)") {
    let model = AppModel()
    model.settingsStore.setupDone = true
    return MainTabView()
        .environment(model)
        .frame(width: 672, height: 852)
}

#Preview("Duo Unfolded Landscape (960 pt)") {
    let model = AppModel()
    model.settingsStore.setupDone = true
    return MainTabView()
        .environment(model)
        .frame(width: 960, height: 672)
}
