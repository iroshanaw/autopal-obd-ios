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
    @State private var showingNotReportedSheet = false
    @State private var explainedAlert: AlertItem?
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
                // Status line, not a button: no glass bubble, and its natural width so the
                // toolbar doesn't squeeze it to "Liv e…".
                ToolbarItem(placement: .topBarLeading) {
                    statusHeader
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        AdapterSetupView()
                    } label: {
                        Image(systemName: isConnected ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                            .foregroundStyle(isConnected ? AutopalTokens.primary : AutopalTokens.inkMuted)
                    }
                    .accessibilityLabel("Adapter")
                }
            }
            .sheet(isPresented: $showingAdapterSheet) {
                NavigationStack {
                    AdapterSetupView()
                }
            }
            .sheet(isPresented: $showingNotReportedSheet) {
                notReportedSheet
                    .presentationDetents([.medium])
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
                    // Left Pane: 2x2 Gauges + Not Reported + More Readings
                    VStack(spacing: AutopalTokens.Spacing.s4) {
                        gaugesGrid
                        if isConnected {
                            notReportedLine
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
                        notReportedLine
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
            VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
                if let alert = appModel.vehicleStore.primaryAlert {
                    // Design ios-Home-Warning: headline with value, advice, "What this means" + "Mute 10 min".
                    VerdictCard(
                        verdict: alert.severity == .critical ? .stopAndCheck : .serviceSoon,
                        actionTitle: "What this means",
                        title: alert.displayHeadline(store: appModel.vehicleStore),
                        advice: alert.advice,
                        action: { explainedAlert = alert }
                    )
                    if alert.severity == .warning, !appModel.settingsStore.alertsMuted {
                        Button("Mute \(appModel.settingsStore.muteDurationMinutes) min") {
                            appModel.settingsStore.muteAlerts()
                        }
                        .buttonStyle(.glass)
                    }
                } else {
                    VerdictCard(
                        verdict: appModel.vehicleStore.verdict,
                        actionTitle: "Run health check",
                        advice: healthyAdvice,
                        caption: lastCheckCaption,
                        action: { selectedTab = 1 }
                    )
                }
            }
            .sheet(item: $explainedAlert) { alert in
                AlertExplanationView(alert: alert)
                    .presentationDetents([.medium])
            }
        } else {
            disconnectedCard
        }
    }
    
    /// Android `healthyAdvice` wording.
    private var healthyAdvice: String {
        let store = appModel.vehicleStore
        let hasTrim = store.capabilities?.mode01.contains("06") == true
            || store.capabilities?.mode01.contains("07") == true
            || store.ltft != nil
            || store.stft != nil
        let systemsPhrase = hasTrim
            ? "Charging, cooling and fuel mixture normal."
            : "Charging and cooling normal."
        switch store.verdict {
        case .serviceSoon where !store.storedDtcs.isEmpty:
            return "\(store.storedDtcs.count) fault code(s) stored · see Faults."
        case .stopAndCheck:
            return "Stop when safe and check the car."
        default:
            return store.storedDtcs.isEmpty && store.pendingDtcs.isEmpty
                ? "No fault codes. \(systemsPhrase)"
                : systemsPhrase
        }
    }
    
    /// "Last full check 5 min ago" / "No full check yet" (Android `lastCheckCaption`).
    private var lastCheckCaption: String {
        if case .done(_, let finishedAt, _, _) = appModel.healthCheckRunner.state {
            return "Last full check " + RelativeTime.ago(finishedAt)
        }
        return "No full check yet"
    }
    
    // MARK: - Landscape Health Pane (UI_DESIGN-iOS §6 Duo-Landscape)
    
    private var healthSummaryPane: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
            Text("HEALTH")
                .font(.caption.bold())
                .foregroundStyle(AutopalTokens.inkMuted)
                .padding(.horizontal, AutopalTokens.Spacing.s1)
            
            VStack(spacing: 0) {
                let fmt = appModel.settingsStore.unitFormatter
                let temp = appModel.vehicleStore.coolantTempC
                let coolingWarn = temp.map { $0 >= HealthCheck.coolantWarnC } ?? false
                CheckRow(
                    title: "Coolant",
                    detail: temp.map { ReadingText.coolant($0) } ?? (appModel.vehicleStore.isLive ? "Not reported by this car" : "Not connected"),
                    value: temp.map { fmt.formatTemperature($0) } ?? "—",
                    status: coolingWarn ? .warning : (temp == nil && appModel.vehicleStore.isLive ? .unavailable : .pass)
                )
                
                Divider().padding(.leading, 54)
                
                let volts = appModel.vehicleStore.batteryVoltage
                let batteryWord = volts.map { ReadingText.battery($0, rpm: appModel.vehicleStore.rpm) }
                let chargeWarn = batteryWord == "Not charging" || batteryWord == "Too high"
                CheckRow(
                    title: "Battery",
                    detail: batteryWord ?? (appModel.vehicleStore.isLive ? "Not reported by this car" : "Not connected"),
                    value: volts.map { String(format: "%.1f V", $0) } ?? "—",
                    status: chargeWarn ? .warning : (volts == nil && appModel.vehicleStore.isLive ? .unavailable : .pass)
                )
                
                Divider().padding(.leading, 54)
                
                let dtcCount = appModel.vehicleStore.storedDtcs.count
                CheckRow(
                    title: "Fault codes",
                    detail: dtcCount > 0 ? "\(dtcCount) stored · see Faults" : "No fault codes",
                    value: "\(dtcCount)",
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
                .lineLimit(1)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
    
    private var statusLineText: String {
        // Same pattern as Android: "Live · Bluetooth LE · <adapter>", "Live · Demo", "Not connected · <adapter>".
        let store = appModel.vehicleStore
        let state: String
        switch store.phase {
        case .live: state = "Live"
        case .noEcu: state = "Ignition off?"
        case .disconnected: state = "Not connected"
        default: state = "Connecting…"
        }
        if appModel.settingsStore.isDemoMode {
            return "\(state) · Demo"
        }
        let parts = [state, store.phase == .live ? "Bluetooth LE" : nil, appModel.settingsStore.savedAdapterName]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
    
    // MARK: - Disconnected Card
    
    private var disconnectedCard: some View {
        VStack(spacing: AutopalTokens.Spacing.s3) {
            Image(systemName: "cable.connector.slash")
                .font(.system(size: 36))
                .foregroundStyle(AutopalTokens.inkMuted)
                .padding(.top, AutopalTokens.Spacing.s2)
            
            Text("Not connected")
                .font(.title3.bold())
                .foregroundStyle(AutopalTokens.ink)
            
            Text("Plug the adapter into the OBD port and switch the ignition on.")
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
                    Text("Try demo")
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
            // Adaptive 4 slots resolved once per connection (CAPABILITY-MODEL §4)
            let store = appModel.vehicleStore
            let fmt = appModel.settingsStore.unitFormatter
            let slot1 = store.slot(for: .engine)
            let slot2 = store.slot(for: .coolant)
            let slot3 = store.slot(for: .battery)
            let slot4 = store.slot(for: .fuel)

            // Slot 1: Engine (RPM -> Load)
            let redline = appModel.settingsStore.redlineRpm
            let overRev = redline * 0.92
            if slot1?.readingId == "load" {
                let loadVal = store.slotValue(slot1!)
                GaugeView(
                    title: slot1?.title ?? "Engine",
                    value: loadVal,
                    unit: "%",
                    minValue: 0,
                    maxValue: 100,
                    caption: loadVal.map { $0 >= 85 ? "High" : "Normal" }
                )
            } else {
                let rpmVal = slot1.flatMap { $0.readingId != nil ? store.slotValue($0) : nil } ?? store.engineRpm
                let maxRpm = max(7000, ceil(redline / 1000.0) * 1000.0)
                GaugeView(
                    title: slot1?.title ?? "Engine",
                    value: rpmVal,
                    unit: "rpm",
                    minValue: 0,
                    maxValue: maxRpm,
                    warningThreshold: overRev,
                    hasRedline: true,
                    redlineStart: overRev,
                    caption: rpmVal.map { $0 >= overRev ? "Ease off" : "Normal" }
                )
            }

            // Slot 2: Coolant (Coolant -> Oil)
            if slot2?.readingId == "oil_temp" {
                let oilVal = store.slotValue(slot2!)
                GaugeView(
                    title: slot2?.title ?? "Oil",
                    value: oilVal.map { fmt.convertTemperature($0) },
                    unit: appModel.settingsStore.temperatureUnit.label,
                    minValue: fmt.convertTemperature(40),
                    maxValue: fmt.convertTemperature(150),
                    warningThreshold: fmt.convertTemperature(120),
                    criticalThreshold: fmt.convertTemperature(135),
                    caption: oilVal.map { $0 >= 120 ? "Hot" : ($0 < 70 ? "Warming up" : "Normal") }
                )
            } else {
                let coolant = slot2.flatMap { $0.readingId != nil ? store.slotValue($0) : nil } ?? store.coolantTempC
                GaugeView(
                    title: slot2?.title ?? "Coolant",
                    value: coolant.map { fmt.convertTemperature($0) },
                    unit: appModel.settingsStore.temperatureUnit.label,
                    minValue: fmt.convertTemperature(40),
                    maxValue: fmt.convertTemperature(130),
                    warningThreshold: fmt.convertTemperature(HealthCheck.coolantWarnC),
                    criticalThreshold: fmt.convertTemperature(HealthCheck.coolantCriticalC),
                    caption: coolant.map { ReadingText.coolant($0) }
                )
            }

            // Slot 3: Battery (Module voltage -> Adapter ATRV)
            let volts = slot3.flatMap { store.slotValue($0) } ?? store.batteryVoltage
            let running = (store.engineRpm ?? 0) > HealthCheck.engineRunningRpm
            GaugeView(
                title: slot3?.title ?? "Battery",
                value: volts,
                unit: "V",
                minValue: 10.0,
                maxValue: 16.0,
                warningThreshold: running ? HealthCheck.chargingLowV : HealthCheck.batteryLowV,
                isWarningBelow: true,
                decimalPlaces: 1,
                caption: volts.map { ReadingText.battery($0, rpm: store.engineRpm) }
            )

            // Slot 4: Fuel -> Intake air -> Outside
            if let slot4, slot4.readingId == "intake_air" {
                let intake = store.slotValue(slot4)
                GaugeView(
                    title: slot4.title,
                    value: intake.map { fmt.convertTemperature($0) },
                    unit: appModel.settingsStore.temperatureUnit.label,
                    minValue: fmt.convertTemperature(-20),
                    maxValue: fmt.convertTemperature(80),
                    caption: intake.map { $0 >= 60 ? "Warm" : "Normal" }
                )
            } else if let slot4, slot4.readingId == "ambient" {
                let ambient = store.slotValue(slot4)
                GaugeView(
                    title: slot4.title,
                    value: ambient.map { fmt.convertTemperature($0) },
                    unit: appModel.settingsStore.temperatureUnit.label,
                    minValue: fmt.convertTemperature(-30),
                    maxValue: fmt.convertTemperature(55),
                    caption: ambient.map { $0 <= 3 ? "Cold" : "Normal" }
                )
            } else if let slot4, slot4.readingId == nil {
                GaugeView(
                    title: "Extra",
                    value: nil,
                    unit: "",
                    minValue: 0,
                    maxValue: 100,
                    caption: store.isLive ? "Not reported by this car" : nil
                )
            } else {
                let fuel = slot4.flatMap { store.slotValue($0) } ?? store.fuelLevel
                GaugeView(
                    title: slot4?.title ?? "Fuel",
                    value: fuel,
                    unit: "%",
                    minValue: 0,
                    maxValue: 100,
                    warningThreshold: 15,
                    criticalThreshold: 7,
                    isWarningBelow: true,
                    caption: fuel.map { $0 <= 7 ? "Very low" : ($0 <= 15 ? "Low" : "Normal") }
                )
            }
        }
    }

    // MARK: - Not Reported By This Car

    @ViewBuilder
    private var notReportedLine: some View {
        let missing = appModel.vehicleStore.notReported
        if !missing.isEmpty {
            let names = missing.prefix(4).map(readableReadingName)
            let suffix = missing.count > 4 ? ", and \(missing.count - 4) more" : ""
            Button {
                showingNotReportedSheet = true
            } label: {
                HStack(spacing: AutopalTokens.Spacing.s1) {
                    Text("Not reported by this car: \(names.joined(separator: ", "))\(suffix)")
                        .font(.footnote)
                        .foregroundStyle(AutopalTokens.inkMuted)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
                .padding(.horizontal, AutopalTokens.Spacing.s1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Not reported by this car: \(names.joined(separator: ", "))\(suffix)")
            .accessibilityHint("Tap to see all readings this car does not report.")
        }
    }

    private var notReportedSheet: some View {
        NavigationStack {
            List {
                Section {
                    Text("Every car shares a different set of sensors over OBD-II. Obdla adapts to what your car actually reports instead of guessing or showing 0.")
                        .font(.footnote)
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
                Section("Not reported by this car") {
                    ForEach(appModel.vehicleStore.notReported, id: \.self) { id in
                        Text(ReadingRegistry.shared.byId(id)?.label ?? id)
                            .font(.body)
                            .foregroundStyle(AutopalTokens.ink)
                    }
                }
            }
            .navigationTitle("Unsupported readings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showingNotReportedSheet = false }
                }
            }
        }
    }

    private func readableReadingName(_ id: String) -> String {
        let label = ReadingRegistry.shared.byId(id)?.label ?? id
        switch id {
        case "maf": return "airflow (MAF)"
        case "map": return "manifold pressure (MAP)"
        case "stft_b1": return "short-term fuel trim"
        case "ltft_b1": return "long-term fuel trim"
        default:
            return label.prefix(1).lowercased() + label.dropFirst()
        }
    }

    // MARK: - More Readings Section

    private var supportedExtraReadings: [ReadingDef] {
        let store = appModel.vehicleStore
        let slotIds = Set(store.slots.compactMap(\.readingId))
        let supportedMode01 = store.capabilities?.mode01 ?? []
        return ReadingRegistry.shared.readings.filter { def in
            guard def.mode == "01", !slotIds.contains(def.id) else { return false }
            if !supportedMode01.isEmpty {
                return supportedMode01.contains(def.pid)
            }
            if store.values[def.id] != nil { return true }
            if let legacy = PidCatalog.legacyName(forReadingId: def.id), store.readings[legacy] != nil {
                return true
            }
            return false
        }
    }

    @ViewBuilder
    private var moreReadingsSection: some View {
        let extras = supportedExtraReadings
        if !extras.isEmpty {
            VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
                Text("More readings")
                    .font(.caption.bold())
                    .foregroundStyle(AutopalTokens.inkMuted)
                    .padding(.horizontal, AutopalTokens.Spacing.s1)

                VStack(spacing: 0) {
                    let fmt = appModel.settingsStore.unitFormatter
                    ForEach(Array(extras.enumerated()), id: \.element.id) { index, def in
                        readingRow(title: def.label, value: formattedReading(def, formatter: fmt))
                        if index < extras.count - 1 {
                            Divider().padding(.leading, 16)
                        }
                    }
                }
                .background(AutopalTokens.surface)
                .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.md, style: .continuous))
            }
        }
    }

    private func formattedReading(_ def: ReadingDef, formatter fmt: UnitFormatter) -> String {
        let store = appModel.vehicleStore
        let raw = store.values[def.id]
            ?? PidCatalog.legacyName(forReadingId: def.id).flatMap { store.readings[$0] }
        guard let val = raw else { return "—" }

        if def.decode.kind == .enum {
            return ReadingRegistry.shared.enumLabel(def.id, val) ?? "\(Int(val.rounded()))"
        }
        if def.decode.kind == .trimPct {
            return String(format: val > 0 ? "+%.1f %%" : "%.1f %%", val)
        }
        switch def.unit {
        case "C": return fmt.formatTemperature(val)
        case "km/h": return fmt.formatSpeed(val)
        case "km": return fmt.formatDistance(val)
        case "kPa": return fmt.formatPressure(val)
        case "V": return fmt.formatVoltage(val)
        case "rpm": return fmt.formatRpm(val)
        case "%": return fmt.formatPercentage(val)
        case "g/s": return String(format: "%.1f g/s", val)
        case "deg": return String(format: "%.1f°", val)
        case "ratio": return String(format: "%.2f", val)
        case "s": return "\(Int(val.rounded())) s"
        case "min": return "\(Int(val.rounded())) min"
        case "count":
            return (def.id == "warmups_since_clear" && val >= 255) ? "255+" : "\(Int(val.rounded()))"
        default:
            return def.unit.isEmpty ? "\(Int(val.rounded()))" : "\(Int(val.rounded())) \(def.unit)"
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
