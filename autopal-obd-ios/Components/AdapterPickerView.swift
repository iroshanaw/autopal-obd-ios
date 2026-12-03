import SwiftUI

/// Shared adapter list for Setup and Settings › Adapter (same content as Android `AdapterPicker`).
public struct AdapterPickerView: View {
    @State private var scanner = BleScanner()
    private let onSelect: (DiscoveredBleAdapter) -> Void

    public init(onSelect: @escaping (DiscoveredBleAdapter) -> Void) {
        self.onSelect = onSelect
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
            Button {
                scanner.start()
            } label: {
                HStack(spacing: AutopalTokens.Spacing.s2) {
                    if scanner.scanning {
                        ProgressView()
                        Text("Scanning…")
                    } else {
                        Text("Scan for adapters")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .disabled(scanner.scanning)

            if let error = scanner.error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.warning)
            }

            if scanner.adapters.isEmpty, !scanner.scanning, scanner.error == nil {
                Text("No BLE adapters found. Keep the ignition ON, and make sure no other phone or app is connected to the adapter.")
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.inkMuted)
            }

            ForEach(scanner.adapters) { adapter in
                Button {
                    scanner.stop()
                    onSelect(adapter)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(adapter.name)
                                .font(.body)
                                .foregroundStyle(AutopalTokens.ink)
                            Text("BLE · \(adapter.rssi) dBm")
                                .font(.caption)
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
                .accessibilityLabel("Connect to \(adapter.name)")
            }

            if !scanner.adapters.isEmpty {
                Text("One adapter can show two names (e.g. Android-Vlink and IOS-Vlink). Either works.")
                    .font(.caption)
                    .foregroundStyle(AutopalTokens.inkMuted)
            }
        }
        .onAppear { scanner.start() }
        .onDisappear { scanner.stop() }
    }
}
