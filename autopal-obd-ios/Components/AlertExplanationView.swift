import SwiftUI

/// Home alert card › "What this means": the alert in plain words and what to do now.
public struct AlertExplanationView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    let alert: AlertItem
    
    public init(alert: AlertItem) {
        self.alert = alert
    }
    
    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s4) {
                    Text(alert.displayHeadline(store: appModel.vehicleStore))
                        .font(.title2.bold())
                        .foregroundStyle(alert.severity == .critical ? AutopalTokens.critical : AutopalTokens.warning)
                    Text(alert.advice)
                        .font(.body)
                        .foregroundStyle(AutopalTokens.ink)
                    VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s1) {
                        Text("What to do now")
                            .font(.headline)
                            .foregroundStyle(AutopalTokens.ink)
                        Text(alert.carAdvice)
                            .font(.body)
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                    Text("Obdla does not replace a mechanic. If you are unsure, stop when safe and get the car checked.")
                        .font(.footnote)
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
                .padding(AutopalTokens.Spacing.s4)
            }
            .navigationTitle("What this means")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
