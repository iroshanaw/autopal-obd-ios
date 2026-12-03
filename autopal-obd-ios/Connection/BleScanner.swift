import Foundation
import CoreBluetooth
import Observation

/// Lists nearby Bluetooth LE adapters for Setup and Settings › Adapter.
/// Same job as Android `AdapterScanner`: a 10 s scan, named devices only, likely OBD adapters first.
/// Creating the CBCentralManager shows the iOS Bluetooth permission alert, so only start a scan
/// after the Setup permission step (UI_DESIGN-iOS §5a).
@Observable
@MainActor
public final class BleScanner: NSObject {
    public private(set) var adapters: [DiscoveredBleAdapter] = []
    public private(set) var scanning = false
    public private(set) var error: String?

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var stopTask: Task<Void, Never>?
    @ObservationIgnored private var wantsScan = false
    @ObservationIgnored private var scanSeconds: Double = 10

    public func start(seconds: Double = 10) {
        error = nil
        adapters = []
        scanSeconds = seconds
        wantsScan = true
        scanning = true
        if let central {
            if central.state == .poweredOn { beginScan() } else { handleState(central.state) }
        } else {
            central = CBCentralManager(delegate: self, queue: .main)
        }
    }

    public func stop() {
        stopTask?.cancel()
        stopTask = nil
        wantsScan = false
        if central?.state == .poweredOn { central?.stopScan() }
        scanning = false
    }

    private func beginScan() {
        guard wantsScan, let central else { return }
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        stopTask?.cancel()
        let seconds = scanSeconds
        stopTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    fileprivate func handleState(_ state: CBManagerState) {
        switch state {
        case .poweredOn:
            beginScan()
        case .poweredOff:
            error = "Bluetooth is off. Turn it on in Control Center or Settings."
            stop()
        case .unauthorized:
            error = "Obdla isn't allowed to use Bluetooth. Allow it in Settings › Obdla."
            stop()
        case .unsupported:
            error = "This device doesn't support Bluetooth LE."
            stop()
        default:
            break
        }
    }

    fileprivate func handleDiscovery(id: UUID, name: String?, rssi: Int) {
        guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let adapter = DiscoveredBleAdapter(id: id, name: name, rssi: rssi, isPreferred: Self.isLikelyObdAdapter(name))
        if let index = adapters.firstIndex(where: { $0.id == id }) {
            adapters[index] = adapter
        } else {
            adapters.append(adapter)
        }
        adapters.sort { lhs, rhs in
            if lhs.isPreferred != rhs.isPreferred { return lhs.isPreferred }
            return lhs.rssi > rhs.rssi
        }
    }

    /// Names that OBD-II adapters commonly advertise. Others are still listed, lower down.
    nonisolated public static func isLikelyObdAdapter(_ name: String) -> Bool {
        let upper = name.uppercased()
        return ["OBD", "ELM", "VLINK", "V-LINK", "VGATE", "VEEPEAK", "KONNWEI", "CARISTA", "OBDLINK", "OBDLA"]
            .contains { upper.contains($0) }
    }
}

extension BleScanner: CBCentralManagerDelegate {
    nonisolated public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        MainActor.assumeIsolated { self.handleState(state) }
    }

    nonisolated public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
        let id = peripheral.identifier
        let rssi = RSSI.intValue
        MainActor.assumeIsolated { self.handleDiscovery(id: id, name: name, rssi: rssi) }
    }
}
