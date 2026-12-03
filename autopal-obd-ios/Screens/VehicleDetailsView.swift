import SwiftUI
import AutopalCore

/// Settings › vehicle card › details: name, fuel type, redline, and what was read from the car (CAPABILITY-MODEL §5).
public struct VehicleDetailsView: View {
    @Environment(AppModel.self) private var appModel

    public init() {}

    public var body: some View {
        @Bindable var settings = appModel.settingsStore
        let fmt = settings.unitFormatter
        let store = appModel.vehicleStore
        let caps = store.capabilities

        Form {
            Section {
                TextField("Car name", text: $settings.vehicleName)
                    .textInputAutocapitalization(.words)
                Picker("Fuel Type", selection: $settings.fuelType) {
                    ForEach(["Petrol", "Diesel", "Hybrid"], id: \.self) { Text($0).tag($0) }
                }
                Stepper(value: $settings.redlineRpm, in: 4500...8000, step: 250) {
                    HStack {
                        Text("Redline")
                        Spacer()
                        Text(fmt.formatRpm(settings.redlineRpm))
                            .font(AutopalFont.rowValue)
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                }
            }

            Section {
                LabeledContent("Engine computer", value: engineComputerText)
                LabeledContent("Calibration ID") {
                    Text(calibrationIdText)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
                LabeledContent("VIN", value: maskedVinText)
                LabeledContent("Protocol", value: protocolText)
                LabeledContent("Readings", value: readingsSupportedText(caps: caps))
                LabeledContent("Adapter", value: settings.savedAdapterName ?? "Not set up")
            } header: {
                Text("FROM THE CAR")
            } footer: {
                Text("Obdla knows your car by what it reports, so no VIN is needed.")
            }
        }
        .navigationTitle("Vehicle details")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var engineComputerText: String {
        appModel.vehicleStore.capabilities?.identity.ecuName ?? "Not reported by this car"
    }

    private var calibrationIdText: String {
        let ids = appModel.vehicleStore.capabilities?.identity.calibrationIds ?? []
        return ids.isEmpty ? "Not reported by this car" : ids.joined(separator: ", ")
    }

    private var maskedVinText: String {
        guard let vin = appModel.vehicleStore.vin, Fingerprint.isValidVin(vin) else {
            return "Not reported by this car"
        }
        return "\(vin.prefix(4))••••••\(vin.suffix(4))"
    }

    private var protocolText: String {
        let raw = appModel.vehicleStore.capabilities?.protocol ?? appModel.vehicleStore.protocolName
        guard let raw, !raw.trimmingCharacters(in: .whitespaces).isEmpty else {
            return "—"
        }
        var code = raw.trimmingCharacters(in: .whitespaces).uppercased()
        if code.hasPrefix("A"), code.count <= 2 {
            code.removeFirst()
        }
        switch code {
        case "6": return "CAN 11-bit, 500 kbps"
        case "7": return "CAN 29-bit, 500 kbps"
        case "8": return "CAN 11-bit, 250 kbps"
        case "9": return "CAN 29-bit, 250 kbps"
        case "3": return "ISO 9141-2"
        case "4": return "KWP2000 (5-baud)"
        case "5": return "KWP2000 (fast init)"
        case "1": return "SAE J1850 PWM"
        case "2": return "SAE J1850 VPW"
        case "A": return "SAE J1939 CAN"
        default: return raw
        }
    }

    private func readingsSupportedText(caps: VehicleCapabilities?) -> String {
        guard let caps, !caps.mode01.isEmpty else { return "—" }
        return "\(caps.mode01.count) readings supported"
    }
}

