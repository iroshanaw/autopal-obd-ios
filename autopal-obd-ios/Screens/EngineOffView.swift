import SwiftUI
import AutopalCore

/// Displayed when the adapter responds but the vehicle ECU is off (UI_DESIGN-iOS §5).
public struct EngineOffView: View {
    @Environment(AppModel.self) private var appModel
    
    public init() {}
    
    private var batteryVoltageText: String {
        if let v = appModel.vehicleStore.batteryVoltage {
            return String(format: "%.1f", v)
        }
        return "—"
    }
    
    public var body: some View {
        ScrollView {
            VStack(spacing: AutopalTokens.Spacing.s4) {
                // Warning Hero Card
                VStack(spacing: AutopalTokens.Spacing.s3) {
                    Image(systemName: "key.horizontal.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(AutopalTokens.warning)
                        .padding(.top, AutopalTokens.Spacing.s2)
                    
                    Text("Turn the ignition on")
                        .font(.title2.bold())
                        .foregroundStyle(AutopalTokens.ink)
                    
                    Text("The adapter works, but your car isn't answering.")
                        .font(.subheadline)
                        .foregroundStyle(AutopalTokens.inkMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, AutopalTokens.Spacing.s2)
                }
                .padding(AutopalTokens.Spacing.s4)
                .frame(maxWidth: .infinity)
                .background(AutopalTokens.warningContainer)
                .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.lg))
                
                // Battery at Rest
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Battery at rest")
                            .font(.caption.bold())
                            .foregroundStyle(AutopalTokens.inkMuted)
                        Text("Read by the adapter")
                            .font(.footnote)
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                    
                    Spacer()
                    
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(batteryVoltageText)
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AutopalTokens.ink)
                        Text("V")
                            .font(.caption.bold())
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                }
                .padding(AutopalTokens.Spacing.s3)
                .background(AutopalTokens.surface)
                .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.md))
                
                // Troubleshooting Steps
                VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s3) {
                    Text("Check these")
                        .font(.caption.bold())
                        .foregroundStyle(AutopalTokens.inkMuted)
                    
                    VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
                        troubleshootRow(icon: "1.circle.fill", text: "Key turned to ON (dashboard lights on)")
                        troubleshootRow(icon: "2.circle.fill", text: "Adapter pushed firmly into the OBD port")
                        troubleshootRow(icon: "3.circle.fill", text: "Light on the adapter is on")
                    }
                }
                .padding(AutopalTokens.Spacing.s3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AutopalTokens.surface)
                .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.md))
                
                // Battery protection notice
                HStack(spacing: AutopalTokens.Spacing.s2) {
                    Image(systemName: "battery.100.bolt")
                        .foregroundStyle(AutopalTokens.primary)
                    Text("Leaving the ignition on without the engine running drains the battery.")
                        .font(.caption)
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
                .padding(AutopalTokens.Spacing.s2)
                
                // Actions
                VStack(spacing: AutopalTokens.Spacing.s2) {
                    Button("Retry") {
                        appModel.connectBle()
                    }
                    .buttonStyle(.glassProminent)
                    if !appModel.settingsStore.isDemoMode {
                        Button("Try demo") {
                            appModel.connectDemo(scenario: .normal)
                        }
                        .buttonStyle(.glass)
                    }
                }
            }
            .padding(AutopalTokens.Spacing.s4)
        }
        .background(AutopalTokens.bg)
    }
    
    private func troubleshootRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: AutopalTokens.Spacing.s2) {
            Image(systemName: icon)
                .foregroundStyle(AutopalTokens.primary)
            Text(text)
                .font(.footnote)
                .foregroundStyle(AutopalTokens.ink)
        }
    }
}
