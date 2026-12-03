import SwiftUI

/// Settings › vehicle card › details: name and fuel type (set in Setup) and what was read from the car.
public struct VehicleDetailsView: View {
    @Environment(AppModel.self) private var appModel
    
    public init() {}
    
    public var body: some View {
        @Bindable var settings = appModel.settingsStore
        Form {
            Section {
                TextField("Car name", text: $settings.vehicleName)
                    .textInputAutocapitalization(.words)
                Picker("Fuel Type", selection: $settings.fuelType) {
                    ForEach(["Petrol", "Diesel", "Hybrid"], id: \.self) { Text($0).tag($0) }
                }
            }
            Section("READ FROM THE CAR") {
                LabeledContent("VIN", value: appModel.vehicleStore.vin ?? "Not read yet")
                LabeledContent("Protocol", value: appModel.vehicleStore.protocolName ?? "—")
                LabeledContent("Adapter", value: appModel.settingsStore.savedAdapterName ?? "Not set up")
            }
        }
        .navigationTitle("Your car")
        .navigationBarTitleDisplayMode(.inline)
    }
}
