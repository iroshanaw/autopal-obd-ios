import SwiftUI
import AutopalCore

/// Displays active Diagnostic Trouble Codes and emissions readiness (UI_DESIGN-iOS §5).
public struct FaultsView: View {
    @Environment(AppModel.self) private var appModel
    
    public init() {}
    
    private var storedDtcs: [String] {
        appModel.vehicleStore.storedDtcs
    }
    
    private var pendingDtcs: [String] {
        appModel.vehicleStore.pendingDtcs
    }
    
    private var milOn: Bool {
        appModel.vehicleStore.readiness?.milOn ?? !storedDtcs.isEmpty
    }
    
    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s4) {
                    // Design (ios-Faults-*.png) = Android FaultsScreen
                    Text(checkedLine)
                        .font(.footnote)
                        .foregroundStyle(AutopalTokens.inkMuted)
                    
                    chips
                    
                    if storedDtcs.isEmpty && pendingDtcs.isEmpty {
                        emptyFaultsCard
                    } else {
                        faultList
                    }
                    
                    readinessCard
                    
                    Text("Obdla reads codes but never clears them. Clearing hides problems and resets the emissions monitors.")
                        .font(.footnote)
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
                .padding(AutopalTokens.Spacing.s4)
            }
            .background(AutopalTokens.bg)
            .navigationTitle("Faults")
        }
    }
    
    private var checkedLine: String {
        guard appModel.vehicleStore.isLive, let updated = appModel.vehicleStore.lastUpdated else {
            return "Not checked yet"
        }
        let seconds = max(0, Int(Date().timeIntervalSince(updated)))
        let ago = seconds < 60 ? "\(seconds) s ago" : "\(seconds / 60) min ago"
        return "Checked \(ago) · rechecks every minute"
    }
    
    // MARK: - Chips
    
    private var chips: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AutopalTokens.Spacing.s2) { milChip; countChip }
            VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) { milChip; countChip }
        }
    }
    
    private var milChip: some View {
        Label(milOn ? "Check-engine light on" : "Check-engine light off",
              systemImage: milOn ? "bell" : "checkmark")
            .font(.subheadline.bold())
            .foregroundStyle(milOn ? AutopalTokens.warning : AutopalTokens.ink)
            .padding(.horizontal, AutopalTokens.Spacing.s3)
            .frame(minHeight: 32)
            .background(milOn ? AutopalTokens.warningContainer : AutopalTokens.surface)
            .clipShape(Capsule())
    }
    
    private var countChip: some View {
        Text("\(storedDtcs.count) stored · \(pendingDtcs.count) pending")
            .font(.subheadline.bold())
            .foregroundStyle(AutopalTokens.ink)
            .padding(.horizontal, AutopalTokens.Spacing.s3)
            .frame(minHeight: 32)
            .background(AutopalTokens.surface)
            .clipShape(Capsule())
    }
    
    // MARK: - Fault list (stored first, then pending as INFO)
    
    private var faultList: some View {
        VStack(spacing: 0) {
            let rows = storedDtcs.map { ($0, false) } + pendingDtcs.map { ($0, true) }
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                faultRow(code: row.0, isPending: row.1)
                if index < rows.count - 1 {
                    Divider().overlay(AutopalTokens.outline)
                }
            }
        }
        .padding(.horizontal, AutopalTokens.Spacing.s4)
        .background(AutopalTokens.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    
    private func faultRow(code: String, isPending: Bool) -> some View {
        let info = ReadingText.dtcInfo(code)
        let tag = isPending ? "INFO" : (info.critical ? "STOP" : "SOON")
        let title = isPending ? "\(info.name) (pending)" : info.name
        return HStack(spacing: AutopalTokens.Spacing.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(AutopalTokens.ink)
                Text("\(Text(code).bold()) · \(isPending ? "not confirmed yet" : info.advice)")
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.inkMuted)
                    .lineLimit(2)
            }
            Spacer()
            Text(tag)
                .font(.caption.bold())
                .padding(.horizontal, 10)
                .frame(minHeight: 26)
                .foregroundStyle(isPending ? AutopalTokens.inkMuted : (info.critical ? AutopalTokens.onPrimary : AutopalTokens.ink))
                .background(isPending ? AutopalTokens.bg : (info.critical ? AutopalTokens.critical : AutopalTokens.warning))
                .clipShape(Capsule())
        }
        .padding(.vertical, AutopalTokens.Spacing.s3)
        .accessibilityElement(children: .combine)
    }
    
    // MARK: - Empty State
    
    private var emptyFaultsCard: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s1) {
            Text("No fault codes")
                .font(.headline)
                .foregroundStyle(AutopalTokens.ink)
            Text("The car reports no stored or pending codes.")
                .font(.footnote)
                .foregroundStyle(AutopalTokens.inkMuted)
        }
        .padding(AutopalTokens.Spacing.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AutopalTokens.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    
    // MARK: - Readiness
    
    private var readinessCard: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s3) {
            if let readiness = appModel.vehicleStore.readiness {
                let ready = readiness.available.filter { !readiness.incomplete.contains($0) }.count
                Text("Emissions readiness · \(ready) of \(readiness.available.count)")
                    .font(.subheadline.bold())
                    .foregroundStyle(AutopalTokens.inkMuted)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: AutopalTokens.Spacing.s3) {
                    ForEach(readiness.available, id: \.self) { monitor in
                        let isReady = !readiness.incomplete.contains(monitor)
                        HStack(spacing: 6) {
                            Image(systemName: isReady ? "checkmark" : "exclamationmark")
                                .foregroundStyle(isReady ? AutopalTokens.primary : AutopalTokens.warning)
                            Text(friendlyMonitorName(monitor))
                                .foregroundStyle(AutopalTokens.ink)
                            if !isReady {
                                Text("· testing")
                                    .foregroundStyle(AutopalTokens.warning)
                            }
                        }
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                Text("Emissions readiness")
                    .font(.subheadline.bold())
                    .foregroundStyle(AutopalTokens.inkMuted)
                Text("Connect to the car to read the emissions monitors.")
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.inkMuted)
            }
        }
        .padding(AutopalTokens.Spacing.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AutopalTokens.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    
    // MARK: - Helpers
    
    private func friendlyMonitorName(_ monitor: MonitorType) -> String {
        switch monitor {
        case .misfire: return "Misfire"
        case .fuelSystem: return "Fuel system"
        case .components: return "Components"
        case .catalyst: return "Catalyst"
        case .heatedCatalyst: return "Heated catalyst"
        case .evap: return "EVAP"
        case .secondaryAir: return "Secondary air"
        case .acRefrigerant: return "A/C"
        case .o2Sensor: return "O2 sensor"
        case .o2Heater: return "O2 heater"
        case .egr: return "EGR"
        case .nmhcCatalyst: return "NMHC catalyst"
        case .noxScr: return "NOx / SCR"
        case .boostPressure: return "Boost pressure"
        case .exhaustGasSensor: return "Exhaust sensor"
        case .pmFilter: return "Particulate filter"
        case .egrVvt: return "EGR / VVT"
        }
    }
}
