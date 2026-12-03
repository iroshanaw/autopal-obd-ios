import ActivityKit
import WidgetKit
import SwiftUI

/// Drive Monitor Live Activity for Lock Screen, Dynamic Island, and CarPlay (UI_DESIGN-iOS §8).
public struct DriveLiveActivity: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        ActivityConfiguration(for: DriveActivityAttributes.self) { context in
            // Lock Screen and CarPlay (.small supplemental family) presentation
            DriveLiveActivityRootView(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                // Expanded Leading
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Image(systemName: "car.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(AutopalTokens.primary)
                        Text(context.attributes.vehicleName)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AutopalTokens.ink)
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                }

                // Expanded Trailing
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(context.state.verdictTitle.uppercased())
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(severityColor(context.state.verdictSeverity))

                        if let coolant = context.state.coolantTempC {
                            Text(SharedSnapshot.formatTemperature(coolant))
                                .font(AutopalFont.number(11))
                                .foregroundStyle(severityColor(context.state.verdictSeverity))
                        }
                    }
                    .padding(.trailing, 4)
                }

                // Expanded Bottom
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        if let alert = context.state.alertHeadline {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(severityColor(context.state.verdictSeverity))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(alert)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(severityColor(context.state.verdictSeverity))
                                    if let advice = context.state.alertAdvice {
                                        Text(advice)
                                            .font(.caption2)
                                            .foregroundStyle(AutopalTokens.inkMuted)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            HStack(spacing: 12) {
                                if let v = context.state.batteryVoltage {
                                    Label(String(format: "%.1f V", v), systemImage: "bolt.fill")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(AutopalTokens.ink)
                                }
                                if let slot4Title = context.state.slot4Title, context.state.slot4Id != nil {
                                    let valueText = formattedSlot4Value(context.state) ?? "—"
                                    Label(context.state.slot4IsFuel ? valueText : "\(slot4Title) \(valueText)",
                                          systemImage: slot4SystemImage(context.state.slot4Id))
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(AutopalTokens.ink)
                                }
                                if let rpm = context.state.engineRpm {
                                    Label("\(Int(rpm)) rpm", systemImage: "gauge.with.needle")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(AutopalTokens.ink)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                // Compact Leading: Mini gauge indicator
                HStack(spacing: 3) {
                    Circle()
                        .fill(severityColor(context.state.verdictSeverity))
                        .frame(width: 8, height: 8)
                    if let coolant = context.state.coolantTempC {
                        Text(SharedSnapshot.formatTemperature(coolant, compact: true))
                            .font(AutopalFont.number(11))
                            .foregroundStyle(severityColor(context.state.verdictSeverity))
                    }
                }
            } compactTrailing: {
                // Compact Trailing: Status word
                Text(context.state.verdictSeverity == "healthy" ? "OK" : context.state.verdictTitle)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(severityColor(context.state.verdictSeverity))
            } minimal: {
                // Minimal: Status circle
                Circle()
                    .fill(severityColor(context.state.verdictSeverity))
                    .frame(width: 10, height: 10)
            }
        }
        .supplementalActivityFamilies([.small])
    }
}

// MARK: - Activity Root View (Adapts between Lock Screen .medium and CarPlay .small)

private struct DriveLiveActivityRootView: View {
    @Environment(\.activityFamily) private var activityFamily
    let context: ActivityViewContext<DriveActivityAttributes>

    var body: some View {
        switch activityFamily {
        case .small:
            CarPlaySmallLiveActivityView(context: context)
        default:
            LockScreenLiveActivityView(context: context)
                .preferredColorScheme(SharedSnapshot.preferredColorScheme)
        }
    }
}

// MARK: - CarPlay Small Family View

private struct CarPlaySmallLiveActivityView: View {
    let context: ActivityViewContext<DriveActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "gauge.open.with.lines.needle.33percent")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(AutopalTokens.primary)
                Text(context.attributes.vehicleName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AutopalTokens.ink)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(context.state.verdictTitle.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(severityContainer(context.state.verdictSeverity))
                    .foregroundStyle(severityColor(context.state.verdictSeverity))
                    .clipShape(Capsule())
            }

            if let alert = context.state.alertHeadline {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(severityColor(context.state.verdictSeverity))
                    Text(alert)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(severityColor(context.state.verdictSeverity))
                        .lineLimit(1)
                }
            }

            HStack(spacing: 10) {
                HStack(spacing: 3) {
                    Image(systemName: "thermometer.medium")
                        .font(.caption2)
                        .foregroundStyle(severityColor(context.state.verdictSeverity))
                    if let c = context.state.coolantTempC {
                        Text(SharedSnapshot.formatTemperature(c))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(AutopalTokens.ink)
                    } else {
                        Text("—")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                }

                HStack(spacing: 3) {
                    Image(systemName: "bolt.fill")
                        .font(.caption2)
                        .foregroundStyle(AutopalTokens.inkMuted)
                    if let v = context.state.batteryVoltage {
                        Text(String(format: "%.1f V", v))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(AutopalTokens.ink)
                    } else {
                        Text("—")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                }
            }
        }
        .padding(10)
        .activityBackgroundTint(AutopalTokens.surface)
    }
}

// MARK: - Lock Screen View

private struct LockScreenLiveActivityView: View {
    let context: ActivityViewContext<DriveActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header Row: Vehicle name, verdict chip, and live timestamp
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "gauge.open.with.lines.needle.33percent")
                        .font(.subheadline)
                        .foregroundStyle(AutopalTokens.primary)

                    Text(context.attributes.vehicleName)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AutopalTokens.ink)
                }

                Spacer()

                HStack(spacing: 6) {
                    Text(context.state.verdictTitle.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(severityContainer(context.state.verdictSeverity))
                        .foregroundStyle(severityColor(context.state.verdictSeverity))
                        .clipShape(Capsule())

                    Text(context.state.timestamp, style: .timer)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
            }

            // Middle Content: Alert or Active Readings
            if let alert = context.state.alertHeadline {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(severityColor(context.state.verdictSeverity))
                        Text(alert)
                            .font(.body.weight(.bold))
                            .foregroundStyle(severityColor(context.state.verdictSeverity))
                    }

                    if let advice = context.state.alertAdvice {
                        Text(advice)
                            .font(.caption)
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                }
            }

            // Bottom Metrics Bar: Coolant, Battery, Fuel, Engine RPM
            HStack(spacing: 16) {
                // Coolant Temp
                HStack(spacing: 4) {
                    Image(systemName: "thermometer.medium")
                        .font(.caption)
                        .foregroundStyle(severityColor(context.state.verdictSeverity))
                    if let c = context.state.coolantTempC {
                        Text(SharedSnapshot.formatTemperature(c))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(AutopalTokens.ink)
                    } else {
                        Text("—")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                }

                // Battery Voltage
                HStack(spacing: 4) {
                    Image(systemName: "bolt.fill")
                        .font(.caption)
                        .foregroundStyle(AutopalTokens.inkMuted)
                    if let v = context.state.batteryVoltage {
                        Text(String(format: "%.1f V", v))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(AutopalTokens.ink)
                    } else {
                        Text("—")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                }

                // Slot 4 (Fuel or substitute such as Intake air / Outside)
                if let slot4Title = context.state.slot4Title, context.state.slot4Id != nil {
                    HStack(spacing: 4) {
                        Image(systemName: slot4SystemImage(context.state.slot4Id))
                            .font(.caption)
                            .foregroundStyle(AutopalTokens.inkMuted)
                        if let valText = formattedSlot4Value(context.state) {
                            Text(context.state.slot4IsFuel ? valText : "\(slot4Title) \(valText)")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(AutopalTokens.ink)
                                .lineLimit(1)
                        } else {
                            Text(context.state.slot4IsFuel ? "—" : "\(slot4Title) —")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AutopalTokens.inkMuted)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer()
            }
        }
        .padding(14)
        .activityBackgroundTint(AutopalTokens.surface)
    }
}

// MARK: - Color Helpers

private func severityColor(_ severity: String) -> Color {
    switch severity {
    case "critical": return AutopalTokens.critical
    case "warning": return AutopalTokens.warning
    case "healthy": return AutopalTokens.primary
    default: return AutopalTokens.inkMuted
    }
}

private func severityContainer(_ severity: String) -> Color {
    switch severity {
    case "critical": return AutopalTokens.criticalContainer
    case "warning": return AutopalTokens.warningContainer
    case "healthy": return AutopalTokens.primaryContainer
    default: return AutopalTokens.surfaceHigh
    }
}

private func slot4SystemImage(_ slot4Id: String?) -> String {
    switch slot4Id {
    case "fuel_level": return "fuelpump.fill"
    case "intake_air": return "wind"
    case "ambient": return "sun.max.fill"
    default: return "gauge.with.needle"
    }
}

private func formattedSlot4Value(_ state: DriveActivityAttributes.ContentState) -> String? {
    guard let value = state.slot4Value ?? (state.slot4IsFuel ? state.fuelLevel : nil) else { return nil }
    switch state.slot4Id {
    case "fuel_level":
        return "\(Int(value.rounded()))%"
    case "intake_air", "ambient":
        return SharedSnapshot.formatTemperature(value)
    default:
        return String(format: "%.0f %@", value, state.slot4Unit ?? "").trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Previews (UI_DESIGN-iOS §8)

#Preview("Lock Screen · Healthy", as: .content, using: DriveActivityAttributes(vehicleName: "My car", vehicleEngine: "")) {
    DriveLiveActivity()
} contentStates: {
    DriveActivityAttributes.ContentState(
        verdictTitle: "Healthy",
        verdictSeverity: "healthy",
        coolantTempC: 88.0,
        batteryVoltage: 14.1,
        engineRpm: 1650,
        fuelLevel: 72.0,
        slot4Id: "fuel_level",
        slot4Title: "Fuel",
        slot4Value: 72.0,
        slot4Unit: "%",
        slot4IsFuel: true,
        alertHeadline: nil,
        alertAdvice: nil,
        timestamp: .now
    )
    DriveActivityAttributes.ContentState(
        verdictTitle: "Healthy",
        verdictSeverity: "healthy",
        coolantTempC: 88.0,
        batteryVoltage: 14.1,
        engineRpm: 1650,
        fuelLevel: nil,
        slot4Id: "intake_air",
        slot4Title: "Intake air",
        slot4Value: 34.0,
        slot4Unit: "C",
        slot4IsFuel: false,
        alertHeadline: nil,
        alertAdvice: nil,
        timestamp: .now
    )
    DriveActivityAttributes.ContentState(
        verdictTitle: "Stop and check",
        verdictSeverity: "critical",
        coolantTempC: 114.0,
        batteryVoltage: 13.8,
        engineRpm: 2100,
        fuelLevel: 65.0,
        slot4Id: "fuel_level",
        slot4Title: "Fuel",
        slot4Value: 65.0,
        slot4Unit: "%",
        slot4IsFuel: true,
        alertHeadline: "Coolant hot · 114 °C",
        alertAdvice: "Ease off and switch the A/C off",
        timestamp: .now
    )
}
