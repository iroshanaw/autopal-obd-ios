import Foundation
import CoreBluetooth
import Observation

/// Lists nearby Bluetooth LE adapters for Setup and Settings › Adapter.
/// Filters out obvious non-OBD consumer accessories and programmatically probes likely OBD candidates
/// (`UART service` + `ATZ -> ELM327`) so the picker highlights verified OBD-II adapters.
/// Creating the CBCentralManager shows the iOS Bluetooth permission alert, so only start a scan
/// after the Setup permission step (UI_DESIGN-iOS §5a).
@Observable
@MainActor
public final class BleScanner: NSObject {
    public private(set) var adapters: [DiscoveredBleAdapter] = []
    public private(set) var scanning = false
    public private(set) var isProbing = false
    public private(set) var error: String?

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var stopTask: Task<Void, Never>?
    @ObservationIgnored private var probeTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var wantsScan = false
    @ObservationIgnored private var wantsProbe = false
    @ObservationIgnored private var scanSeconds: Double = 6

    @ObservationIgnored private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var advertisedUartIds: Set<UUID> = []

    @ObservationIgnored private var probingId: UUID?
    @ObservationIgnored private var probeCandidates: [ResolvedBlePipe] = []
    @ObservationIgnored private var probeCandidateIndex = 0
    @ObservationIgnored private var probeWaitingAtz = false
    @ObservationIgnored private var probeBuffer = Data()

    private static let probeTimeoutSeconds: Double = 4.5

    public func start(seconds: Double = 6) {
        stop()
        error = nil
        adapters = []
        discoveredPeripherals = [:]
        advertisedUartIds = []
        scanSeconds = seconds
        wantsScan = true
        wantsProbe = true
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
        wantsProbe = false
        if central?.state == .poweredOn { central?.stopScan() }
        scanning = false
        cancelActiveProbe()
    }

    private func finishScanWindow() {
        stopTask?.cancel()
        stopTask = nil
        wantsScan = false
        if central?.state == .poweredOn { central?.stopScan() }
        scanning = false
        // Let any remaining `.pending` OBD candidates finish their ATZ probe unless stop() is called.
        probeNextIfNeeded()
    }

    private func beginScan() {
        guard wantsScan, let central else { return }
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        stopTask?.cancel()
        let seconds = scanSeconds
        stopTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.finishScanWindow()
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

    fileprivate func handleDiscovery(
        peripheral: CBPeripheral,
        name: String?,
        rssi: Int,
        advertisesUart: Bool,
        isExcluded: Bool
    ) {
        guard wantsScan else { return }
        guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }

        let id = peripheral.identifier
        discoveredPeripherals[id] = peripheral
        if advertisesUart {
            advertisedUartIds.insert(id)
        }

        let isPreferred = !isExcluded && (advertisesUart || advertisedUartIds.contains(id) || Self.isLikelyObdAdapter(name))

        let existing = adapters.first(where: { $0.id == id })
        let verification: BleVerificationStatus
        if let existing {
            switch existing.verification {
            case .unverified where isPreferred:
                verification = .pending
            default:
                verification = existing.verification
            }
        } else if isExcluded {
            verification = .notObd
        } else if isPreferred {
            verification = .pending
        } else {
            verification = .unverified
        }

        let adapter = DiscoveredBleAdapter(
            id: id,
            name: name,
            rssi: rssi,
            isPreferred: isPreferred,
            verification: verification
        )

        if let index = adapters.firstIndex(where: { $0.id == id }) {
            adapters[index] = adapter
        } else {
            adapters.append(adapter)
        }
        sortAdapters()
        probeNextIfNeeded()
    }

    private func sortAdapters() {
        adapters.sort { lhs, rhs in
            let lRank = verificationRank(lhs.verification)
            let rRank = verificationRank(rhs.verification)
            if lRank != rRank { return lRank < rRank }
            let lUart = advertisedUartIds.contains(lhs.id)
            let rUart = advertisedUartIds.contains(rhs.id)
            if lUart != rUart { return lUart }
            if lhs.isPreferred != rhs.isPreferred { return lhs.isPreferred }
            return lhs.rssi > rhs.rssi
        }
    }

    private func verificationRank(_ status: BleVerificationStatus) -> Int {
        switch status {
        case .verified: return 0
        case .checking: return 1
        case .pending: return 2
        case .unverified: return 3
        case .notObd: return 4
        }
    }

    // MARK: - Sequential OBD-II Candidate Probe (UART + ATZ -> ELM327)

    private func probeNextIfNeeded() {
        guard wantsProbe, probingId == nil, let central, central.state == .poweredOn else {
            if probingId == nil { isProbing = false }
            return
        }
        guard let next = adapters.first(where: { $0.verification == .pending }),
              let peripheral = discoveredPeripherals[next.id] else {
            isProbing = false
            return
        }

        probingId = next.id
        isProbing = true
        updateVerification(for: next.id, status: .checking)

        probeCandidates = []
        probeCandidateIndex = 0
        probeWaitingAtz = false
        probeBuffer = Data()

        probeTimeoutTask?.cancel()
        let targetId = next.id
        probeTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.probeTimeoutSeconds))
            guard !Task.isCancelled, let self, self.probingId == targetId else { return }
            self.finishProbe(for: targetId, status: .notObd)
        }

        peripheral.delegate = self
        central.connect(peripheral, options: nil)
    }

    private func cancelActiveProbe() {
        probeTimeoutTask?.cancel()
        probeTimeoutTask = nil
        if let activeId = probingId {
            if let peripheral = discoveredPeripherals[activeId] {
                peripheral.delegate = nil
                central?.cancelPeripheralConnection(peripheral)
            }
            updateVerification(for: activeId, status: .pending)
        }
        probingId = nil
        probeCandidates = []
        probeCandidateIndex = 0
        probeWaitingAtz = false
        probeBuffer = Data()
        isProbing = false
    }

    private func finishProbe(for id: UUID, status: BleVerificationStatus) {
        guard probingId == id else { return }
        probeTimeoutTask?.cancel()
        probeTimeoutTask = nil

        if let peripheral = discoveredPeripherals[id] {
            peripheral.delegate = nil
            central?.cancelPeripheralConnection(peripheral)
        }

        updateVerification(for: id, status: status)
        probingId = nil
        probeCandidates = []
        probeCandidateIndex = 0
        probeWaitingAtz = false
        probeBuffer = Data()

        probeNextIfNeeded()
    }

    private func updateVerification(for id: UUID, status: BleVerificationStatus) {
        guard let index = adapters.firstIndex(where: { $0.id == id }) else { return }
        let old = adapters[index]
        adapters[index] = DiscoveredBleAdapter(
            id: old.id,
            name: old.name,
            rssi: old.rssi,
            isPreferred: old.isPreferred,
            verification: status
        )
        sortAdapters()
    }

    private func probeCurrentPipe(at index: Int, on peripheral: CBPeripheral) {
        guard probingId == peripheral.identifier else { return }
        guard index < probeCandidates.count else {
            finishProbe(for: peripheral.identifier, status: .notObd)
            return
        }
        probeCandidateIndex = index
        probeWaitingAtz = false
        probeBuffer = Data()
        peripheral.setNotifyValue(true, for: probeCandidates[index].notifyCharacteristic)
    }

    fileprivate func handleConnected(id: UUID) {
        guard id == probingId, let peripheral = discoveredPeripherals[id] else { return }
        peripheral.discoverServices(nil)
    }

    fileprivate func handleFailedToConnect(id: UUID) {
        guard id == probingId else { return }
        finishProbe(for: id, status: .notObd)
    }

    fileprivate func handleDisconnected(id: UUID) {
        guard id == probingId else { return }
        finishProbe(for: id, status: .notObd)
    }

    fileprivate func handleDiscoveredServices(id: UUID, hasError: Bool) {
        guard id == probingId, let peripheral = discoveredPeripherals[id] else { return }
        guard !hasError, let services = peripheral.services, !services.isEmpty else {
            finishProbe(for: id, status: .notObd)
            return
        }
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    fileprivate func handleDiscoveredCharacteristics(id: UUID, hasError: Bool) {
        guard id == probingId, let peripheral = discoveredPeripherals[id] else { return }
        if hasError {
            finishProbe(for: id, status: .notObd)
            return
        }
        guard let services = peripheral.services,
              services.allSatisfy({ $0.characteristics != nil }) else {
            return
        }

        let candidates = BleUartCandidates.candidatePipes(in: services, for: id)
        guard !candidates.isEmpty else {
            finishProbe(for: id, status: .notObd)
            return
        }

        probeCandidates = candidates
        probeCurrentPipe(at: 0, on: peripheral)
    }

    fileprivate func handleNotificationState(id: UUID, characteristicUUID: String, isNotifying: Bool, hasError: Bool) {
        guard id == probingId,
              let peripheral = discoveredPeripherals[id],
              !probeWaitingAtz,
              probeCandidateIndex < probeCandidates.count else {
            return
        }
        let candidate = probeCandidates[probeCandidateIndex]
        guard candidate.notifyCharacteristic.uuid.uuidString == characteristicUUID else { return }

        if hasError || !isNotifying {
            if candidate.isSaved {
                BleUartCandidates.clearSavedPipe(for: id)
            }
            probeCurrentPipe(at: probeCandidateIndex + 1, on: peripheral)
            return
        }

        probeWaitingAtz = true
        probeBuffer = Data()
        let writeType: CBCharacteristicWriteType = candidate.writeCharacteristic.properties.contains(.writeWithoutResponse)
            ? .withoutResponse
            : .withResponse
        peripheral.writeValue(Data("ATZ\r".utf8), for: candidate.writeCharacteristic, type: writeType)
    }

    fileprivate func handleIncomingValue(id: UUID, characteristicUUID: String, data: Data?) {
        guard id == probingId,
              let peripheral = discoveredPeripherals[id],
              probeWaitingAtz,
              probeCandidateIndex < probeCandidates.count,
              let data, !data.isEmpty else {
            return
        }
        let candidate = probeCandidates[probeCandidateIndex]
        guard candidate.notifyCharacteristic.uuid.uuidString == characteristicUUID else { return }

        let filtered = data.filter { $0 != 0x00 }
        guard !filtered.isEmpty else { return }
        probeBuffer.append(filtered)

        guard let promptIndex = probeBuffer.firstIndex(of: 0x3E) else { return }
        let replyText = String(decoding: probeBuffer.subdata(in: probeBuffer.startIndex..<promptIndex), as: UTF8.self)

        if replyText.localizedCaseInsensitiveContains("ELM327") {
            let version = replyText
                .components(separatedBy: CharacterSet.newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { $0.localizedCaseInsensitiveContains("ELM327") }
                ?? "ELM327"
            BleUartCandidates.saveVerifiedPipe(candidate.pipe, for: id)
            finishProbe(for: id, status: .verified(elmVersion: version))
        } else {
            if candidate.isSaved {
                BleUartCandidates.clearSavedPipe(for: id)
            }
            if candidate.notifyCharacteristic.isNotifying {
                peripheral.setNotifyValue(false, for: candidate.notifyCharacteristic)
            }
            probeCurrentPipe(at: probeCandidateIndex + 1, on: peripheral)
        }
    }

    /// Names that OBD-II adapters commonly advertise. Others are still accessible under "Other Bluetooth devices".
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
        let rssi = RSSI.intValue
        let advertisesUart = BleUartCandidates.advertisesKnownUartService(advertisementData)
        let isExcluded = BleUartCandidates.isExcludedAdvertisement(advertisementData)
        // `central` is created with `queue: .main`, so this callback already executes on the main queue.
        nonisolated(unsafe) let mainThreadPeripheral = peripheral
        MainActor.assumeIsolated {
            self.handleDiscovery(
                peripheral: mainThreadPeripheral,
                name: name,
                rssi: rssi,
                advertisesUart: advertisesUart,
                isExcluded: isExcluded
            )
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let id = peripheral.identifier
        MainActor.assumeIsolated { self.handleConnected(id: id) }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        let id = peripheral.identifier
        MainActor.assumeIsolated { self.handleFailedToConnect(id: id) }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        let id = peripheral.identifier
        MainActor.assumeIsolated { self.handleDisconnected(id: id) }
    }
}

extension BleScanner: CBPeripheralDelegate {
    nonisolated public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        let id = peripheral.identifier
        let hasError = (error != nil)
        MainActor.assumeIsolated { self.handleDiscoveredServices(id: id, hasError: hasError) }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        let id = peripheral.identifier
        let hasError = (error != nil)
        MainActor.assumeIsolated { self.handleDiscoveredCharacteristics(id: id, hasError: hasError) }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        let id = peripheral.identifier
        let charUUID = characteristic.uuid.uuidString
        let isNotifying = characteristic.isNotifying
        let hasError = (error != nil)
        MainActor.assumeIsolated {
            self.handleNotificationState(id: id, characteristicUUID: charUUID, isNotifying: isNotifying, hasError: hasError)
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard error == nil else { return }
        let id = peripheral.identifier
        let charUUID = characteristic.uuid.uuidString
        let data = characteristic.value
        MainActor.assumeIsolated {
            self.handleIncomingValue(id: id, characteristicUUID: charUUID, data: data)
        }
    }
}
