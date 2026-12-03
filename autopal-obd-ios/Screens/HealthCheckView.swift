import SwiftUI
import AutopalCore

/// Health check (UI_DESIGN-iOS §5, ios-HealthCheck PNGs). Same content as Android `HealthCheckScreen.kt`:
/// six checks from AutopalCore `HealthCheck`, driven by the shared `HealthCheckRunner`.
/// Shows only real readings: a missing value is "—", never a default (docs/PARITY.md).
public struct HealthCheckView: View {
    @Environment(AppModel.self) private var appModel
    private let onDetails: () -> Void

    public init(onDetails: @escaping () -> Void = {}) {
        self.onDetails = onDetails
    }

    private var runner: HealthCheckRunner { appModel.healthCheckRunner }
    private var formatter: UnitFormatter { appModel.settingsStore.unitFormatter }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AutopalTokens.Spacing.s4) {
                    switch runner.state {
                    case .running(let progress):
                        runningCard(progress: progress)
                        // Same as Android: rows finish in order as the single progress value advances.
                        let items = HealthCheck.rows(cylinders: appModel.vehicleStore.capabilities?.cylinders)
                        let doneCount = min(items.count, max(0, Int(progress * Double(items.count))))
                        rows(items.enumerated().map { index, item in
                            if index < doneCount {
                                return CheckRow(title: HealthCheckText.title(item), detail: "Done", status: .pass)
                            } else if index == doneCount {
                                return CheckRow(title: HealthCheckText.title(item), detail: "Measuring…", status: .running)
                            } else {
                                return CheckRow(title: HealthCheckText.title(item), detail: "Waiting", status: .pending)
                            }
                        })
                    case .done(let result, let finishedAt, let wasDemo, let duration):
                        VerdictCard(
                            verdict: appVerdict(result.verdict),
                            title: (wasDemo ? "DEMO · " : "") + HealthCheckText.verdict(result.verdict),
                            advice: HealthCheckText.verdictAdvice(result),
                            caption: HealthCheckText.caption(finishedAt: finishedAt, duration: duration),
                            showsAction: false
                        )
                        rows(result.outcomes.map { o in
                            CheckRow(
                                title: HealthCheckText.title(o.item),
                                detail: HealthCheckText.detail(o, formatter: formatter),
                                value: HealthCheckText.value(o, formatter: formatter) ?? "—",
                                status: status(o.level)
                            )
                        })
                        resultButtons(result: result, finishedAt: finishedAt, wasDemo: wasDemo)
                    case .idle, .unavailable:
                        startCard
                    }
                }
                .padding(AutopalTokens.Spacing.s4)
            }
            .background(AutopalTokens.bg)
            .navigationTitle("Health check")
        }
    }

    // MARK: - States

    private var startCard: some View {
        let reason: HealthCheckState.Reason? = {
            if case .unavailable(let r) = runner.state { return r }
            return nil
        }()
        let notConnected = reason == .notConnected
        return VerdictCard(
            verdict: notConnected ? .notConnected : .healthy,
            actionTitle: "Run health check",
            title: notConnected ? "Not connected" : (reason == .vehicleMoving ? "Park the car first" : "Ready to check"),
            advice: notConnected
                ? "Connect your OBD-II adapter, start the engine, then run the check."
                : (reason == .vehicleMoving
                   ? "The check needs the car parked with the engine idling."
                   : "Park, keep the engine idling, and tap Run. It takes about \(HealthCheck.sampleWindowMs / 1000) seconds."),
            action: { runner.start() }
        )
    }

    private func runningCard(progress: Double) -> some View {
        let secondsLeft = Int((1 - progress) * Double(HealthCheck.sampleWindowMs) / 1000)
        return VStack(spacing: AutopalTokens.Spacing.s3) {
            ZStack {
                Circle().stroke(AutopalTokens.gaugeTrack, lineWidth: 12)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(AutopalTokens.primary, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(AutopalMotion.medium, value: progress)
                VStack(spacing: 2) {
                    Text("\(Int(progress * 100))%")
                        .font(AutopalFont.number(40))
                        .foregroundStyle(AutopalTokens.ink)
                    Text("\(secondsLeft)s left")
                        .font(.caption)
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
            }
            .frame(width: 180, height: 180)

            Text("Keep the engine idling and the car parked.")
                .font(.headline)
                .foregroundStyle(AutopalTokens.ink)

            Button("Cancel") { runner.cancel() }
                .font(.subheadline.bold())
                .foregroundStyle(AutopalTokens.critical)
        }
        .padding(AutopalTokens.Spacing.s4)
        .frame(maxWidth: .infinity)
        .background(AutopalTokens.surface)
        .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.lg, style: .continuous))
    }

    private func rows(_ items: [CheckRow]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, row in
                row
                if index < items.count - 1 { Divider().padding(.leading, 54) }
            }
        }
        .background(AutopalTokens.surface)
        .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.md, style: .continuous))
    }

    private func resultButtons(result: HealthCheckResult, finishedAt: Date, wasDemo: Bool) -> some View {
        VStack(spacing: AutopalTokens.Spacing.s2) {
            HStack(spacing: AutopalTokens.Spacing.s2) {
                ShareLink(item: report(result: result, finishedAt: finishedAt, wasDemo: wasDemo)) {
                    Label("Share with mechanic", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(AutopalTokens.primary)
                        .foregroundStyle(AutopalTokens.onPrimary)
                        .clipShape(Capsule())
                }
                Button(action: onDetails) {
                    Text("Details")
                        .font(.headline)
                        .padding(.vertical, 14)
                        .padding(.horizontal, AutopalTokens.Spacing.s4)
                        .foregroundStyle(AutopalTokens.ink)
                        .overlay(Capsule().stroke(AutopalTokens.outline, lineWidth: 1))
                }
            }
            // Not in the design or on Android yet (docs/PARITY.md open list)
            Button("Run again") { runner.start() }
                .font(.headline)
                .foregroundStyle(AutopalTokens.primary)
                .padding(.vertical, AutopalTokens.Spacing.s2)
        }
        .padding(.top, AutopalTokens.Spacing.s2)
    }

    // MARK: - Mapping

    private func appVerdict(_ v: HealthCheckVerdict) -> HealthVerdict {
        switch v {
        case .healthy: return .healthy
        case .serviceSoon: return .serviceSoon
        case .stopSafely: return .stopAndCheck
        case .incomplete: return .notConnected
        }
    }

    private func status(_ l: CheckLevel) -> CheckRow.Status {
        switch l {
        case .ok: return .pass
        case .warning: return .warning
        case .critical: return .critical
        case .unavailable: return .unavailable
        }
    }

    private func report(result: HealthCheckResult, finishedAt: Date, wasDemo: Bool) -> String {
        var lines = ["--- Obdla Health Report ---"]
        if wasDemo { lines.append("DEMO DATA — not from a real vehicle") }
        let vehicleDesc = [appModel.settingsStore.vehicleYear, appModel.settingsStore.vehicleName]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        lines.append("Vehicle: \(vehicleDesc)")
        lines.append("VIN: \(appModel.vehicleStore.vin ?? "Not reported by this car")")
        lines.append("Checked: \(finishedAt.formatted())")
        lines.append("Result: \(HealthCheckText.verdict(result.verdict))")
        lines.append("---------------------------------")
        for o in result.outcomes {
            let value = HealthCheckText.value(o, formatter: formatter).map { " (\($0))" } ?? ""
            lines.append("\(HealthCheckText.title(o.item)): \(HealthCheckText.level(o.level)) · \(HealthCheckText.detail(o, formatter: formatter))\(value)")
        }
        lines.append("Stored codes: \(appModel.vehicleStore.storedDtcs.isEmpty ? "None" : appModel.vehicleStore.storedDtcs.joined(separator: ", "))")
        return lines.joined(separator: "\n")
    }
}
