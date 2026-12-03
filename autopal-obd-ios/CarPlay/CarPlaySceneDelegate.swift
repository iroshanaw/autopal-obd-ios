import CarPlay
import UIKit
import AutopalCore

/// CarPlay scene delegate managing the in-car driving-task templates (UI_DESIGN-iOS §7).
///
/// Rules (AGENTS.md & autopal-carplay/SKILL.md):
/// - Template hierarchy depth <= 3 (`CPTabBarTemplate` -> `CPListTemplate`).
/// - Strictly uses driving-task templates only (no navigation templates).
/// - No realtime engine needles/gauges (RPM/speed omitted).
/// - No settings, Demo, or setup on CarPlay; if setup isn't done, show "Open Obdla on your iPhone to set up".
/// - Telemetry updates throttled via `CarPlayThrottle` (<= 1 update / 10 s).
/// - Row titles never change (Health, Coolant, Battery, Fuel, Faults); only detail text updates.
/// - Day and night follows the car's appearance, not the app's Settings.
@MainActor
public final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    public static private(set) var shared: CarPlaySceneDelegate?

    private var interfaceController: CPInterfaceController?
    
    /// The car screen's traits (light/dark, scale): gauge images follow the car, not the phone (UI_DESIGN-iOS §8a).
    private var carTraits: UITraitCollection {
        interfaceController?.carTraitCollection ?? UITraitCollection(userInterfaceStyle: .dark)
    }
    private var healthListTemplate: CPListTemplate?
    private var faultsListTemplate: CPListTemplate?
    private var rootTabBarTemplate: CPTabBarTemplate?
    private var setupPromptTemplate: CPListTemplate?

    private var throttle: CarPlayThrottle<VehicleStore>?
    private var lastPresentedCriticalAlertId: AlertId?
    private var currentAlertTemplate: CPAlertTemplate?
    private var isDisplayingSetupPrompt: Bool = false

    override public init() {
        super.init()
        CarPlaySceneDelegate.shared = self
    }

    // MARK: - CPTemplateApplicationSceneDelegate

    public func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController
        CarPlaySceneDelegate.shared = self

        setupThrottle()
        evaluateRootTemplate()

        if let store = AppModel.shared?.vehicleStore {
            update(from: store)
        }
    }

    public func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        self.interfaceController = nil
        self.throttle = nil
        self.lastPresentedCriticalAlertId = nil
        self.currentAlertTemplate = nil
        self.isDisplayingSetupPrompt = false
        if CarPlaySceneDelegate.shared === self {
            CarPlaySceneDelegate.shared = nil
        }
    }

    // MARK: - Template Hierarchy Management

    private var isSetupDone: Bool {
        AppModel.shared?.settingsStore.setupDone ?? SettingsStore().setupDone
    }

    private func evaluateRootTemplate() {
        guard let interfaceController else { return }

        if !isSetupDone {
            showSetupPrompt(on: interfaceController)
        } else {
            showMainTabs(on: interfaceController)
        }
    }

    private func showSetupPrompt(on interfaceController: CPInterfaceController) {
        isDisplayingSetupPrompt = true
        let item = CPListItem(
            text: "Setup required",
            detailText: "Open Obdla on your iPhone to set up"
        )
        item.setImage(UIImage(systemName: "iphone.badge.play"))
        let list = CPListTemplate(title: "Obdla", sections: [CPListSection(items: [item])])
        list.emptyViewTitleVariants = ["Setup required"]
        list.emptyViewSubtitleVariants = ["Open Obdla on your iPhone to set up"]
        self.setupPromptTemplate = list
        interfaceController.setRootTemplate(list, animated: false, completion: nil)
    }

    private func showMainTabs(on interfaceController: CPInterfaceController) {
        isDisplayingSetupPrompt = false

        if rootTabBarTemplate == nil {
            // Tab 1: Health List Template
            let initialHealthSection = CPListSection(items: makeHealthItems(from: nil))
            let healthList = CPListTemplate(title: "Health", sections: [initialHealthSection])
            healthList.tabImage = UIImage(systemName: "cross.case.fill")
            self.healthListTemplate = healthList

            // Tab 2: Faults List Template
            let initialFaultsSection = CPListSection(items: makeFaultsItems(from: nil))
            let faultsList = CPListTemplate(title: "Faults", sections: [initialFaultsSection])
            faultsList.tabImage = UIImage(systemName: "exclamationmark.triangle.fill")
            self.faultsListTemplate = faultsList

            let tabBar = CPTabBarTemplate(templates: [healthList, faultsList])
            self.rootTabBarTemplate = tabBar
        }

        if let tabBar = rootTabBarTemplate {
            interfaceController.setRootTemplate(tabBar, animated: false, completion: nil)
        }
    }

    private func setupThrottle() {
        self.throttle = CarPlayThrottle<VehicleStore>(minInterval: 10.0) { [weak self] store in
            self?.applyStoreUpdate(store)
        }
    }

    // MARK: - Public Update Entry

    /// Called by `AppModel` when vehicle telemetry or alert state changes.
    public func update(from store: VehicleStore) {
        // If setup transitioned from incomplete to complete, update root template
        if isDisplayingSetupPrompt && isSetupDone, let interfaceController {
            showMainTabs(on: interfaceController)
        }

        let isAlertTransition = (store.primaryAlert?.id != lastPresentedCriticalAlertId)
        throttle?.submit(store, isAlertTransition: isAlertTransition)
    }

    // MARK: - Throttled Update Application

    private func applyStoreUpdate(_ store: VehicleStore) {
        guard !isDisplayingSetupPrompt else { return }

        // 1. Update Health List items
        let healthSection = CPListSection(items: makeHealthItems(from: store))
        healthListTemplate?.updateSections([healthSection])

        // 2. Update Faults List items
        let faultsSection = CPListSection(items: makeFaultsItems(from: store))
        faultsListTemplate?.updateSections([faultsSection])

        // 3. Handle Critical/High alerts (UI_DESIGN-iOS §7)
        handleAlerts(from: store)
    }

    // MARK: - Item Builders

    private func makeHealthItems(from store: VehicleStore?) -> [CPListItem] {
        guard let store else {
            // Constant titles even when connecting
            return [
                CPListItem(text: "Health", detailText: "Connecting to vehicle…"),
                CPListItem(text: "Coolant", detailText: "Connecting…"),
                CPListItem(text: "Battery", detailText: "Connecting…"),
                CPListItem(text: "Fuel", detailText: "Connecting…"),
                CPListItem(text: "Faults", detailText: "Connecting…")
            ]
        }

        var items: [CPListItem] = []

        // 1. Overall verdict + when the last full check ran (ios-carplay-Health-Night.png: "Healthy · checked 2 days ago")
        let verdictTitle = store.verdict.title
        // One-touch health check from the car (same HealthCheckRunner as the phone and Android Auto).
        var healthDetail: String
        if store.phase == .disconnected || store.phase == .noEcu {
            healthDetail = "\(verdictTitle) · not connected"
        } else {
            healthDetail = "\(verdictTitle) · tap to check"
        }
        if let runner = AppModel.shared?.healthCheckRunner {
            switch runner.state {
            case .running(let progress):
                healthDetail = "Checking… \(Int(progress * 100))%"
            case .done(let result, let finishedAt, let wasDemo, _) where Date().timeIntervalSince(finishedAt) < 30 * 60:
                healthDetail = "\(wasDemo ? "DEMO · " : "")Check: \(HealthCheckText.verdict(result.verdict))"
            case .done(_, let finishedAt, _, _):
                healthDetail = "\(verdictTitle) · checked \(RelativeTime.ago(finishedAt))"
            case .unavailable(.vehicleMoving):
                healthDetail = "Park the car to run a check"
            default:
                break
            }
        }
        let verdictItem = CPListItem(text: "Health", detailText: healthDetail)
        verdictItem.accessoryType = .disclosureIndicator
        verdictItem.handler = { _, completion in
            // CarPlay calls list handlers on the main thread.
            MainActor.assumeIsolated {
                if let runner = AppModel.shared?.healthCheckRunner {
                    if case .running = runner.state {} else { runner.start() }
                }
            }
            completion()
        }
        switch store.verdict.severity {
        case .healthy:
            verdictItem.setImage(CarPlayGaugeImage.symbol("checkmark.circle", level: .normal, traits: carTraits))
        case .attention:
            verdictItem.setImage(CarPlayGaugeImage.symbol("exclamationmark.triangle", level: .warning, traits: carTraits))
        case .critical:
            verdictItem.setImage(CarPlayGaugeImage.symbol("xmark.octagon", level: .critical, traits: carTraits))
        case .notConnected:
            verdictItem.setImage(CarPlayGaugeImage.symbol("bolt.slash", level: .normal, traits: carTraits))
        }
        items.append(verdictItem)

        // 2. Coolant Temperature (Title constant: "Coolant")
        let coolantDetail: String
        let coolantIcon: String
        if let c = store.coolantTempC {
            let word = ReadingText.coolant(c)
            coolantDetail = "\(Int(c.rounded())) °C · \(word)"
            coolantIcon = c >= HealthCheck.coolantWarnC ? "thermometer.high" : (c < HealthCheck.engineWarmC ? "thermometer.low" : "thermometer.medium")
        } else {
            coolantDetail = "Not available"
            coolantIcon = "thermometer"
        }
        let coolantItem = CPListItem(text: "Coolant", detailText: coolantDetail)
        coolantItem.setImage(store.coolantTempC.map { CarPlayGaugeImage.coolant($0, traits: carTraits) }
            ?? CarPlayGaugeImage.symbol(coolantIcon, level: .normal, traits: carTraits))
        items.append(coolantItem)

        // 3. Battery Voltage (Title constant: "Battery")
        let batteryDetail: String
        let batteryIcon: String
        if let v = store.batteryVoltage {
            let word = ReadingText.battery(v, rpm: store.engineRpm)
            batteryDetail = String(format: "%.1f V · ", v) + word
            batteryIcon = word == "Charging" ? "battery.100.bolt" : (word == "Low" || word == "Not charging" ? "battery.25" : "battery.100")
        } else {
            batteryDetail = "Not available"
            batteryIcon = "bolt.fill"
        }
        let batteryItem = CPListItem(text: "Battery", detailText: batteryDetail)
        batteryItem.setImage(store.batteryVoltage.map {
            CarPlayGaugeImage.battery($0, word: ReadingText.battery($0, rpm: store.engineRpm), traits: carTraits)
        } ?? CarPlayGaugeImage.symbol(batteryIcon, level: .normal, traits: carTraits))
        items.append(batteryItem)

        // 4. Fuel Level (Title constant: "Fuel")
        let fuelDetail: String
        if let f = store.fuelLevel {
            fuelDetail = "\(Int(f)) %"
        } else {
            // Live but no fuel reading: this car doesn't report PID 2F (e.g. Toyota Wigo). Say so, never "0 %".
            fuelDetail = store.isLive ? "Not reported by this car" : "Not available"
        }
        let fuelItem = CPListItem(text: "Fuel", detailText: fuelDetail)
        fuelItem.setImage(store.fuelLevel.map { CarPlayGaugeImage.fuel($0, traits: carTraits) }
            ?? CarPlayGaugeImage.symbol("fuelpump", level: .normal, traits: carTraits))
        items.append(fuelItem)

        // 5. Faults Summary (Title constant: "Faults", matching UI_DESIGN-iOS §7)
        let faultsDetail: String
        let faultsImage: UIImage
        if store.storedDtcs.isEmpty {
            faultsDetail = "No codes"
            faultsImage = CarPlayGaugeImage.symbol("checkmark.circle", level: .normal, traits: carTraits)
        } else {
            let count = store.storedDtcs.count
            faultsDetail = "\(count) code\(count == 1 ? "" : "s")"
            let critical = store.storedDtcs.contains { ReadingText.dtcInfo($0).critical }
            faultsImage = CarPlayGaugeImage.symbol("exclamationmark.triangle", level: critical ? .critical : .warning, traits: carTraits)
        }
        let faultsItem = CPListItem(text: "Faults", detailText: faultsDetail)
        faultsItem.setImage(faultsImage)
        // Opens the Faults tab, so it gets a chevron (Coolant / Battery / Fuel don't open anything).
        faultsItem.accessoryType = .disclosureIndicator
        faultsItem.handler = { [weak self] _, completion in
            MainActor.assumeIsolated {
                if let self, let tabBar = self.rootTabBarTemplate, let faults = self.faultsListTemplate {
                    tabBar.select(faults)
                }
            }
            completion()
        }
        items.append(faultsItem)

        return items
    }

    private func makeFaultsItems(from store: VehicleStore?) -> [CPListItem] {
        guard let store else {
            return [CPListItem(text: "No fault codes", detailText: "Connect to your vehicle to scan")]
        }

        let allCodes = store.storedDtcs + store.pendingDtcs.filter { pending in
            !store.storedDtcs.contains(pending)
        }

        if allCodes.isEmpty {
            let clearItem = CPListItem(
                text: "No fault codes",
                // Only what the car said: no codes. Readiness monitors are shown on the phone's Faults tab.
                detailText: "No stored or pending codes"
            )
            clearItem.setImage(CarPlayGaugeImage.symbol("checkmark.circle", level: .normal, traits: carTraits))
            return [clearItem]
        }

        return allCodes.map { code in
            let info = describeDtc(code)
            let severityLabel = info.isCritical ? "Stop and check" : "Service soon"
            let item = CPListItem(
                text: info.title,
                detailText: "\(code) · \(severityLabel)"
            )
            item.setImage(info.isCritical
                ? CarPlayGaugeImage.symbol("xmark.octagon", level: .critical, traits: carTraits)
                : CarPlayGaugeImage.symbol("exclamationmark.triangle", level: .warning, traits: carTraits))
            return item
        }
    }

    /// Shared table (ReadingText.dtcInfo = Android).
    private func describeDtc(_ code: String) -> (title: String, isCritical: Bool) {
        let info = ReadingText.dtcInfo(code)
        return (info.name, info.critical)
    }

    // MARK: - Alert Presentation

    private func handleAlerts(from store: VehicleStore) {
        guard let interfaceController else { return }

        guard let alert = store.primaryAlert,
              alert.severity == .critical || alert.severity == .warning else {
            // If alert cleared, reset tracker
            lastPresentedCriticalAlertId = nil
            return
        }

        // Only present once per unique alert ID
        guard lastPresentedCriticalAlertId != alert.id else { return }
        lastPresentedCriticalAlertId = alert.id

        // UI_DESIGN-iOS §7: "Coolant hot · 114 °C", "Ease off and switch the A/C off", one action "OK"
        let headline = alert.displayHeadline(store: store)
        let titleVariants = [
            "\(headline) — \(alert.carAdvice)",
            headline
        ]

        let okAction = CPAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
            self?.currentAlertTemplate = nil
        }

        let alertTemplate = CPAlertTemplate(titleVariants: titleVariants, actions: [okAction])
        self.currentAlertTemplate = alertTemplate

        interfaceController.presentTemplate(alertTemplate, animated: true, completion: nil)
    }
}
