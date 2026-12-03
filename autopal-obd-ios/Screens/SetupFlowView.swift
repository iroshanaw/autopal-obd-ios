import SwiftUI
import UserNotifications
import AutopalCore

/// First-run setup (UI_DESIGN-iOS §5a). Same steps and words as Android `SetupFlow`:
/// Welcome → Plug in (1 of 3) → Find your adapter (2 of 3, Bluetooth permission) →
/// Choose your adapter / Connecting (3 of 3) → Connected to your car (name, fuel, alerts).
public struct SetupFlowView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    @State private var step: SetupStep = .welcome
    @State private var chosenAdapterName: String?
    @State private var sawProgress = false
    @State private var connectStartedAt: Date?
    @State private var carName = ""
    @State private var fuelType = "Petrol"
    @State private var notificationsAsked = false

    public enum SetupStep {
        case welcome
        case plugIn
        case permission
        case chooseAdapter
        case connecting
        case car
    }

    private static let fuelTypes = ["Petrol", "Diesel", "Hybrid"]

    public init(initialStep: SetupStep = .welcome) {
        self._step = State(initialValue: initialStep)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s4) {
                    switch step {
                    case .welcome: welcomeStep
                    case .plugIn: plugInStep
                    case .permission: permissionStep
                    case .chooseAdapter: chooseAdapterStep
                    case .connecting: connectingStep
                    case .car: carStep
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(AutopalTokens.Spacing.s4)
            }
            .background(AutopalTokens.bg)
            .toolbar {
                if let number = stepNumber {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.left") { goBack() }
                    }
                    ToolbarItem(placement: .principal) {
                        Text("Step \(number) of 3")
                            .font(.footnote)
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(step == .plugIn || step == .permission ? "Skip" : "Try demo") { tryDemo() }
                    }
                }
            }
        }
        .onChange(of: appModel.vehicleStore.phase) { _, phase in
            guard step == .connecting else { return }
            if phase != .disconnected { sawProgress = true }
            if phase == .live {
                prepareCarStep()
                withAnimation(AutopalMotion.medium) { step = .car }
            }
        }
    }

    private var stepNumber: Int? {
        switch step {
        case .welcome, .car: return nil
        case .plugIn: return 1
        case .permission: return 2
        case .chooseAdapter, .connecting: return 3
        }
    }

    // MARK: - Welcome

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s4) {
            Image(systemName: "gauge.with.needle.fill")
                .font(.system(size: 56))
                .foregroundStyle(AutopalTokens.primary)
                .padding(.top, AutopalTokens.Spacing.s8)

            title("Know how your car is doing")
            bodyText("Obdla reads your engine through a small adapter in the car's OBD port.")

            VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s3) {
                featureRow("gauge.with.needle", "Live gauges", "Engine, coolant, battery, and more")
                featureRow("exclamationmark.triangle", "Fault codes in plain words", "What the check-engine light means")
                featureRow("bell", "Warnings before damage", "Overheating, charging, fault codes")
            }
            .padding(AutopalTokens.Spacing.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AutopalTokens.surface)
            .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.md))

            primaryButton("Set up adapter") { go(.plugIn) }
            secondaryButton("Try demo first") { tryDemo() }

            Text("No account needed. Obdla does not replace a mechanic.")
                .font(.footnote)
                .foregroundStyle(AutopalTokens.inkMuted)
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: - 1 of 3: Plug in

    private var plugInStep: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s4) {
            title("Plug in the adapter")
            VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s3) {
                numberedStep(1, "Find the port", "Under the dashboard on the driver's side, near your knees. Sometimes behind a small cover.")
                numberedStep(2, "Push the adapter in firmly", "A light on the adapter turns on.")
                numberedStep(3, "Switch the ignition on", "Engine running is best. Park somewhere safe.")
            }
            .padding(AutopalTokens.Spacing.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AutopalTokens.surface)
            .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.md))

            Text("Used this adapter with an Android phone? Unplug it for 5 seconds and plug it back in first.")
                .font(.footnote)
                .foregroundStyle(AutopalTokens.inkMuted)

            primaryButton("It's plugged in") { go(.permission) }
        }
    }

    // MARK: - 2 of 3: Permission

    private var permissionStep: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s4) {
            title("Find your adapter")
            bodyText("iPhone will ask to let Obdla use Bluetooth. It's used only to talk to your adapter, not to track your location.")
            primaryButton("Continue") { go(.chooseAdapter) }
        }
    }

    // MARK: - 3 of 3: Choose adapter

    private var chooseAdapterStep: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s4) {
            title("Choose your adapter")
            bodyText("Keep the ignition on, and make sure no other phone is connected to the adapter.")
            // Creating the scanner here shows the iOS Bluetooth alert (only after the permission step).
            AdapterPickerView(autoConnectSingleVerified: true) { adapter in
                chosenAdapterName = adapter.name
                sawProgress = false
                connectStartedAt = Date()
                appModel.connect(to: adapter)
                go(.connecting)
            }
        }
    }

    // MARK: - 3 of 3: Connecting

    private var connectingStep: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s4) {
                title("Connecting")
                bodyText("Keep the ignition on. This takes about 10 seconds.")

                if let failure = failureText(now: context.date) {
                    VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
                        Text(failure.title)
                            .font(.headline)
                            .foregroundStyle(AutopalTokens.warning)
                        Text(failure.detail)
                            .font(.footnote)
                            .foregroundStyle(AutopalTokens.inkMuted)
                    }
                    .padding(AutopalTokens.Spacing.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AutopalTokens.warningContainer)
                    .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.md))

                    primaryButton("Choose adapter again") {
                        appModel.disconnect()
                        go(.chooseAdapter)
                    }
                    secondaryButton("Try demo") { tryDemo() }
                } else {
                    VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s3) {
                        progressRow(adapterFoundTitle, done: adapterFound, running: !adapterFound)
                        progressRow("Talking to the car", done: carAnswering, running: adapterFound && !carAnswering)
                        progressRow("Reading car data", done: phase == .live, running: carAnswering && phase != .live)
                    }
                    .padding(AutopalTokens.Spacing.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AutopalTokens.surface)
                    .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.md))
                }
            }
        }
    }

    private var phase: ConnectionPhase { appModel.vehicleStore.phase }
    private var adapterFound: Bool { [ConnectionPhase.initializing, .discovering, .live, .noEcu].contains(phase) }
    private var carAnswering: Bool { [ConnectionPhase.discovering, .live].contains(phase) }
    private var adapterFoundTitle: String {
        "Adapter found" + ((appModel.vehicleStore.elmVersion ?? chosenAdapterName).map { " (\($0))" } ?? "")
    }

    private func failureText(now: Date) -> (title: String, detail: String)? {
        if phase == .noEcu {
            return ("Car isn't answering", "Make sure ignition is ON and adapter is pushed in firmly.")
        }
        let timedOut = connectStartedAt.map { now.timeIntervalSince($0) > 35 } ?? false
        if (sawProgress && phase == .disconnected) || (timedOut && phase != .live) {
            return ("Couldn't connect to \(chosenAdapterName ?? "the adapter")",
                    "Check the adapter light is on and no other phone or app is connected to it.")
        }
        return nil
    }

    // MARK: - Your car

    private var carStep: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s4) {
            Text("Connected to your car!")
                .font(.largeTitle.bold())
                .foregroundStyle(AutopalTokens.ink)
                .padding(.top, AutopalTokens.Spacing.s6)
            let details = [chosenAdapterName, appModel.vehicleStore.elmVersion, appModel.vehicleStore.protocolName]
                .compactMap { $0 }
                .joined(separator: " · ")
            Text(details.isEmpty ? "Adapter connected" : details)
                .font(.footnote)
                .foregroundStyle(AutopalTokens.inkMuted)
            if appModel.vehicleStore.vin != nil {
                Label("VIN read", systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.primary)
            } else {
                HStack(alignment: .top, spacing: AutopalTokens.Spacing.s2) {
                    Image(systemName: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(AutopalTokens.inkMuted)
                    Text("This car doesn't report a VIN. Give it a name so Obdla recognises it next time.")
                        .font(.footnote)
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
                .padding(AutopalTokens.Spacing.s3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AutopalTokens.surface)
                .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.sm, style: .continuous))
            }

            VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
                Text("Car name")
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.inkMuted)
                TextField("My car", text: $carName)
                    .textInputAutocapitalization(.words)
                    .padding(AutopalTokens.Spacing.s3)
                    .background(AutopalTokens.surface)
                    .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.sm))
            }

            VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s2) {
                Text("Fuel Type")
                    .font(.body)
                    .foregroundStyle(AutopalTokens.ink)
                Picker("Fuel Type", selection: $fuelType) {
                    ForEach(Self.fuelTypes, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            HStack(alignment: .center, spacing: AutopalTokens.Spacing.s3) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Warn me if something's wrong")
                        .font(.body)
                        .foregroundStyle(AutopalTokens.ink)
                    Text("Allow notifications for critical coolant or battery warnings.")
                        .font(.caption)
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
                Spacer()
                Button(notificationsAsked ? "Asked" : "Allow Notifications") {
                    notificationsAsked = true
                    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
                }
                .disabled(notificationsAsked)
                .font(.footnote.bold())
            }
            .padding(AutopalTokens.Spacing.s3)
            .background(AutopalTokens.surface)
            .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.md))

            primaryButton("Run first health check") {
                saveCar()
                appModel.healthCheckRunner.start()
                appModel.requestedTab = 1
                finish()
            }
            secondaryButton("Go to Home") {
                saveCar()
                finish()
            }
        }
        .onAppear {
            if carName.isEmpty {
                prepareCarStep()
            }
        }
    }

    // MARK: - Actions

    private func go(_ next: SetupStep) {
        withAnimation(AutopalMotion.medium) { step = next }
    }

    private func goBack() {
        switch step {
        case .plugIn: go(.welcome)
        case .permission: go(.plugIn)
        case .chooseAdapter: go(.permission)
        case .connecting:
            appModel.disconnect()
            go(.chooseAdapter)
        case .welcome, .car: break
        }
    }

    private func tryDemo() {
        appModel.connectDemo(scenario: .normal)
        finish()
    }

    private func prepareCarStep() {
        let saved = appModel.settingsStore.vehicleName
        carName = saved == SettingsStore.defaultVehicleName ? "My car" : saved
        fuelType = appModel.settingsStore.fuelType
    }

    private func saveCar() {
        appModel.settingsStore.saveCurrentCar(
            name: carName,
            fuelType: fuelType,
            fingerprint: appModel.vehicleStore.capabilities?.fingerprint,
            vin: appModel.vehicleStore.vin
        )
    }

    private func finish() {
        appModel.settingsStore.setupDone = true
        dismiss()
    }

    // MARK: - Building blocks

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.largeTitle.bold())
            .foregroundStyle(AutopalTokens.ink)
    }

    private func bodyText(_ text: String) -> some View {
        Text(text)
            .font(.body)
            .foregroundStyle(AutopalTokens.inkMuted)
    }

    private func primaryButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.glassProminent)
    }

    private func secondaryButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.glass)
    }

    private func featureRow(_ symbol: String, _ title: String, _ subtitle: String) -> some View {
        HStack(spacing: AutopalTokens.Spacing.s3) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(AutopalTokens.primary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(AutopalTokens.ink)
                Text(subtitle).font(.footnote).foregroundStyle(AutopalTokens.inkMuted)
            }
        }
    }

    private func numberedStep(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: AutopalTokens.Spacing.s3) {
            Text("\(number)")
                .font(.subheadline.bold())
                .frame(width: 26, height: 26)
                .background(AutopalTokens.primary)
                .foregroundStyle(AutopalTokens.onPrimary)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold()).foregroundStyle(AutopalTokens.ink)
                Text(detail).font(.footnote).foregroundStyle(AutopalTokens.inkMuted)
            }
        }
    }

    private func progressRow(_ title: String, done: Bool, running: Bool) -> some View {
        HStack(spacing: AutopalTokens.Spacing.s3) {
            Group {
                if done {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(AutopalTokens.primary)
                } else if running {
                    ProgressView()
                } else {
                    Image(systemName: "circle").foregroundStyle(AutopalTokens.inkMuted)
                }
            }
            .frame(width: 24)
            Text(title)
                .font(.body)
                .foregroundStyle(done || running ? AutopalTokens.ink : AutopalTokens.inkMuted)
        }
    }
}

#Preview("Setup · dark") {
    SetupFlowView()
        .environment(AppModel())
        .preferredColorScheme(.dark)
}
