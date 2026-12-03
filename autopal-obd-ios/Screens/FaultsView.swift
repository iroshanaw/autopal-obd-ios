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

    private var permanentDtcs: [String] {
        appModel.vehicleStore.permanentDtcs ?? []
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

                    codeHistoryView
                    
                    if storedDtcs.isEmpty && pendingDtcs.isEmpty && permanentDtcs.isEmpty {
                        emptyFaultsCard
                    } else {
                        faultList
                    }

                    misfireCountersCard
                    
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
        Text("\(storedDtcs.count) stored · \(pendingDtcs.count) pending · \(permanentDtcs.count) permanent")
            .font(.subheadline.bold())
            .foregroundStyle(AutopalTokens.ink)
            .padding(.horizontal, AutopalTokens.Spacing.s3)
            .frame(minHeight: 32)
            .background(AutopalTokens.surface)
            .clipShape(Capsule())
    }

    // MARK: - Code History

    @ViewBuilder
    private var codeHistoryView: some View {
        if let hist = appModel.vehicleStore.codeHistory {
            let fmt = appModel.settingsStore.unitFormatter
            if hist.clearedRecently {
                let title = hist.distanceSinceClearKm.map {
                    "Cleared recently · \(fmt.formatDistance($0)) ago"
                } ?? "Cleared recently"
                let detailParts: [String] = [
                    hist.warmupsSinceClear.map { w in
                        hist.warmupsAtLeast255 ? "255+ warm-ups" : "\(w) warm-up\(w == 1 ? "" : "s")"
                    },
                    hist.incompleteMonitors.flatMap { inc in
                        inc > 0 ? "\(inc) monitor\(inc == 1 ? "" : "s") still testing" : nil
                    }
                ].compactMap { $0 }

                VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s1) {
                    Label(title, systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(AutopalTokens.warning)
                    Text(detailParts.isEmpty ? "Some emissions monitors are still testing." : detailParts.joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(AutopalTokens.ink)
                }
                .padding(AutopalTokens.Spacing.s4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AutopalTokens.warningContainer)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            } else if let km = hist.distanceSinceClearKm {
                Text("Codes last cleared \(fmt.formatDistance(km)) ago")
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.inkMuted)
            }
        }
    }
    
    // MARK: - Fault list (stored, then pending as INFO, then permanent)
    
    private var faultList: some View {
        VStack(spacing: 0) {
            let rows: [(code: String, kind: FaultKind)] =
                storedDtcs.map { ($0, .stored) }
                + pendingDtcs.map { ($0, .pending) }
                + permanentDtcs.map { ($0, .permanent) }
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                NavigationLink {
                    FaultDetailView(code: row.code, kind: row.kind)
                } label: {
                    faultRow(code: row.code, kind: row.kind)
                }
                .buttonStyle(.plain)
                if index < rows.count - 1 {
                    Divider().overlay(AutopalTokens.outline)
                }
            }
        }
        .padding(.horizontal, AutopalTokens.Spacing.s4)
        .background(AutopalTokens.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    
    private func faultRow(code: String, kind: FaultKind) -> some View {
        let info = ReadingText.dtcInfo(code)
        let tag: String
        let title: String
        let detail: String
        let tagForeground: Color
        let tagBackground: Color

        switch kind {
        case .stored:
            tag = info.critical ? "STOP" : "SOON"
            title = info.name
            detail = info.advice
            tagForeground = info.critical ? AutopalTokens.onCritical : AutopalTokens.ink
            tagBackground = info.critical ? AutopalTokens.critical : AutopalTokens.warning
        case .pending:
            tag = "INFO"
            title = "\(info.name) (pending)"
            detail = "not confirmed yet"
            tagForeground = AutopalTokens.inkMuted
            tagBackground = AutopalTokens.bg
        case .permanent:
            tag = "PERMANENT"
            title = "\(info.name) (permanent)"
            detail = "stays until self-checks finish"
            tagForeground = AutopalTokens.inkMuted
            tagBackground = AutopalTokens.surfaceHigh
        }

        return HStack(spacing: AutopalTokens.Spacing.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(AutopalTokens.ink)
                Text("\(Text(code).bold()) · \(detail)")
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.inkMuted)
                    .lineLimit(2)
            }
            Spacer()
            Text(tag)
                .font(.caption.bold())
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 10)
                .frame(minHeight: 26)
                .foregroundStyle(tagForeground)
                .background(tagBackground)
                .clipShape(Capsule())
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AutopalTokens.inkMuted)
        }
        .padding(.vertical, AutopalTokens.Spacing.s3)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
    
    // MARK: - Empty State
    
    private var emptyFaultsCard: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s1) {
            Text("No fault codes")
                .font(.headline)
                .foregroundStyle(AutopalTokens.ink)
            Text("The car reports no stored, pending or permanent codes.")
                .font(.footnote)
                .foregroundStyle(AutopalTokens.inkMuted)
        }
        .padding(AutopalTokens.Spacing.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AutopalTokens.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: - Misfire Counters (Mode 06, CAPABILITY-MODEL §5)

    @ViewBuilder
    private var misfireCountersCard: some View {
        if let misfire = appModel.vehicleStore.misfire, !misfire.cylinders.isEmpty {
            let maxCount = max(1, misfire.cylinders.compactMap(\.last10DrivesAverage).max() ?? 1)
            VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s3) {
                HStack {
                    Text("Misfire counters · last 10 drives")
                        .font(.subheadline.bold())
                        .foregroundStyle(AutopalTokens.inkMuted)
                    Spacer()
                    if let total = misfire.last10DrivesTotal {
                        Text("Total: \(total)")
                            .font(.caption.bold())
                            .monospacedDigit()
                            .foregroundStyle(total > 0 ? AutopalTokens.warning : AutopalTokens.inkMuted)
                    }
                }

                VStack(spacing: AutopalTokens.Spacing.s2) {
                    ForEach(misfire.cylinders, id: \.cylinder) { cyl in
                        let avg = cyl.last10DrivesAverage
                        let fraction = avg.map { min(1.0, max(0.0, Double($0) / Double(maxCount))) } ?? 0.0
                        let hasMisfire = (avg ?? 0) > 0

                        HStack(spacing: AutopalTokens.Spacing.s3) {
                            Text("Cylinder \(cyl.cylinder)")
                                .font(.body)
                                .foregroundStyle(AutopalTokens.ink)
                                .frame(minWidth: 88, alignment: .leading)

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(AutopalTokens.gaugeTrack)
                                    if fraction > 0 {
                                        Capsule()
                                            .fill(hasMisfire ? AutopalTokens.warning : AutopalTokens.primary)
                                            .frame(width: max(8, geo.size.width * fraction))
                                    }
                                }
                            }
                            .frame(height: 8)

                            Text(avg.map { "\($0)" } ?? "—")
                                .font(AutopalFont.rowValue)
                                .foregroundStyle(hasMisfire ? AutopalTokens.warning : AutopalTokens.ink)
                                .frame(minWidth: 32, alignment: .trailing)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(AutopalTokens.Spacing.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AutopalTokens.surface)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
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
