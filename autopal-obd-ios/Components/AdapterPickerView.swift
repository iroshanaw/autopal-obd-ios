import SwiftUI

/// Shared adapter list for Setup and Settings › Adapter (same content as Android `AdapterPicker`).
/// Programmatically verifies likely OBD-II candidates (`UART service` + `ATZ -> ELM327`),
/// shows verified adapters first, hides unrelated Bluetooth accessories behind a fallback toggle,
/// and optionally auto-connects when a single verified OBD-II adapter is found.
public struct AdapterPickerView: View {
    @State private var scanner = BleScanner()
    @State private var showOtherDevices = false
    @State private var didAutoConnect = false

    private let autoConnectSingleVerified: Bool
    private let onSelect: (DiscoveredBleAdapter) -> Void

    public init(
        autoConnectSingleVerified: Bool = false,
        onSelect: @escaping (DiscoveredBleAdapter) -> Void
    ) {
        self.autoConnectSingleVerified = autoConnectSingleVerified
        self.onSelect = onSelect
    }

    private var primaryAdapters: [DiscoveredBleAdapter] {
        scanner.adapters.filter { adapter in
            switch adapter.verification {
            case .verified, .checking, .pending:
                return true
            case .unverified, .notObd:
                return false
            }
        }
    }

    private var otherAdapters: [DiscoveredBleAdapter] {
        scanner.adapters.filter { adapter in
            switch adapter.verification {
            case .unverified, .notObd:
                return true
            case .verified, .checking, .pending:
                return false
            }
        }
    }

    private var verifiedAdapters: [DiscoveredBleAdapter] {
        scanner.adapters.filter {
            if case .verified = $0.verification { return true }
            return false
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
            Button {
                didAutoConnect = false
                scanner.start()
            } label: {
                HStack(spacing: AutopalTokens.Spacing.s2) {
                    if scanner.scanning || scanner.isProbing {
                        ProgressView()
                        Text(scanner.isProbing && !scanner.scanning ? "Verifying OBD-II adapter…" : "Scanning…")
                    } else {
                        Text("Scan for adapters")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .disabled(scanner.scanning || scanner.isProbing)

            if let error = scanner.error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.warning)
            }

            if primaryAdapters.isEmpty, !scanner.scanning, !scanner.isProbing, scanner.error == nil {
                Text("No OBD-II adapters found. Keep the ignition ON, and make sure no other phone or app is connected to the adapter.")
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.inkMuted)
            }

            ForEach(primaryAdapters) { adapter in
                adapterRow(adapter)
            }

            if !otherAdapters.isEmpty {
                DisclosureGroup(isExpanded: $showOtherDevices) {
                    VStack(spacing: AutopalTokens.Spacing.s2) {
                        ForEach(otherAdapters) { adapter in
                            adapterRow(adapter)
                        }
                    }
                    .padding(.top, AutopalTokens.Spacing.s1)
                } label: {
                    Text("Other Bluetooth devices (\(otherAdapters.count))")
                        .font(.footnote)
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
                .tint(AutopalTokens.inkMuted)
                .padding(.top, AutopalTokens.Spacing.s1)
            }

            if !primaryAdapters.isEmpty {
                Text("One adapter can show two names (e.g. Android-Vlink and IOS-Vlink). Either works.")
                    .font(.caption)
                    .foregroundStyle(AutopalTokens.inkMuted)
            }
        }
        .onAppear {
            didAutoConnect = false
            scanner.start()
        }
        .onDisappear { scanner.stop() }
        .onChange(of: scanner.scanning) { _, _ in evaluateAutoConnect() }
        .onChange(of: scanner.isProbing) { _, _ in evaluateAutoConnect() }
        .onChange(of: scanner.adapters) { _, _ in evaluateAutoConnect() }
    }

    private func evaluateAutoConnect() {
        guard autoConnectSingleVerified, !didAutoConnect else { return }
        guard !scanner.scanning, !scanner.isProbing else { return }
        guard verifiedAdapters.count == 1, let single = verifiedAdapters.first else { return }
        didAutoConnect = true
        scanner.stop()
        onSelect(single)
    }

    private func adapterRow(_ adapter: DiscoveredBleAdapter) -> some View {
        Button {
            didAutoConnect = true
            scanner.stop()
            onSelect(adapter)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(adapter.name)
                        .font(.body)
                        .foregroundStyle(AutopalTokens.ink)
                    subtitleView(for: adapter)
                }
                Spacer()
                if case .checking = adapter.verification {
                    ProgressView()
                } else {
                    Text("Connect")
                        .font(.subheadline.bold())
                        .foregroundStyle(AutopalTokens.primary)
                }
            }
            .padding(AutopalTokens.Spacing.s3)
            .background(AutopalTokens.surface)
            .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.sm))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Connect to \(adapter.name)")
    }

    @ViewBuilder
    private func subtitleView(for adapter: DiscoveredBleAdapter) -> some View {
        switch adapter.verification {
        case .verified(let version):
            Text("OBD-II verified · \(version) · \(adapter.rssi) dBm")
                .font(.caption)
                .foregroundStyle(AutopalTokens.primary)
        case .checking:
            Text("Checking if OBD-II adapter… · \(adapter.rssi) dBm")
                .font(.caption)
                .foregroundStyle(AutopalTokens.inkMuted)
        case .pending:
            Text("Waiting to verify… · \(adapter.rssi) dBm")
                .font(.caption)
                .foregroundStyle(AutopalTokens.inkMuted)
        case .notObd:
            Text("Not an OBD-II adapter · \(adapter.rssi) dBm")
                .font(.caption)
                .foregroundStyle(AutopalTokens.inkMuted)
        case .unverified:
            Text("BLE · \(adapter.rssi) dBm")
                .font(.caption)
                .foregroundStyle(AutopalTokens.inkMuted)
        }
    }
}
