import Foundation
import CoreBluetooth
import AutopalCore

/// Result of programmatic OBD-II verification (`UART service` + `ATZ -> ELM327`) on a discovered BLE device.
nonisolated public enum BleVerificationStatus: Sendable, Equatable {
    case pending
    case checking
    case verified(elmVersion: String)
    case notObd
    case unverified
}

/// Represents a discovered BLE peripheral matching OBD-II candidate adapters.
nonisolated public struct DiscoveredBleAdapter: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let name: String
    public let rssi: Int
    public let isPreferred: Bool
    public let verification: BleVerificationStatus

    public init(
        id: UUID,
        name: String,
        rssi: Int,
        isPreferred: Bool,
        verification: BleVerificationStatus = .unverified
    ) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.isPreferred = isPreferred
        self.verification = verification
    }
}

/// BLE OBD-II transport communicating over CoreBluetooth UART pipe (ARCHITECTURE §4.2, CAPABILITY-MODEL §7).
/// Probes candidate pipes in order (saved -> `ble_candidates.json` -> heuristic), accepts a pipe only after
/// `ATZ` returns `ELM327`, and writes exclusively to the accepted UART characteristic.
nonisolated public final class BleTransport: NSObject, ObdTransport, @unchecked Sendable {
    public let label: String

    // ObdTransport streams
    public let linkState: AsyncStream<LinkState>
    public let incoming: AsyncStream<Data>

    // Discovered adapters stream for UI
    public let discoveredAdapters: AsyncStream<DiscoveredBleAdapter>

    // Continuations
    private var linkStateContinuation: AsyncStream<LinkState>.Continuation?
    private var incomingContinuation: AsyncStream<Data>.Continuation?
    private var discoveredContinuation: AsyncStream<DiscoveredBleAdapter>.Continuation?

    // Configuration
    private let targetName: String?
    private let targetId: UUID?
    private let bleQueue = DispatchQueue(label: "com.autopal.obd.ble", qos: .userInitiated)
    private static let atzProbeTimeoutSeconds: TimeInterval = 5.0

    // CoreBluetooth state (mutated only on `bleQueue`)
    private var centralManager: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var candidatePipes: [ResolvedBlePipe] = []
    private var acceptedPipe: ResolvedBlePipe?
    private var writeType: CBCharacteristicWriteType = .withoutResponse
    private var pendingWriteChunks: [Data] = []

    private enum ProbePhase {
        case idle
        case enablingNotify(index: Int, timeoutWork: DispatchWorkItem)
        case waitingAtz(index: Int, buffer: Data, timeoutWork: DispatchWorkItem)
        case accepted(ResolvedBlePipe)
    }
    private var probePhase: ProbePhase = .idle

    // Continuations for async operations (mutated only on `bleQueue`)
    private var connectContinuation: CheckedContinuation<Void, any Error>?
    private var writeContinuation: CheckedContinuation<Void, any Error>?
    private var isConnecting = false
    private var isClosed = false

    public init(targetName: String? = nil, targetId: UUID? = nil) {
        self.targetName = targetName
        self.targetId = targetId
        self.label = targetName.map { "BLE (\($0))" } ?? "BLE"

        var lsCont: AsyncStream<LinkState>.Continuation?
        self.linkState = AsyncStream { cont in lsCont = cont }
        self.linkStateContinuation = lsCont

        var inCont: AsyncStream<Data>.Continuation?
        self.incoming = AsyncStream { cont in inCont = cont }
        self.incomingContinuation = inCont

        var discCont: AsyncStream<DiscoveredBleAdapter>.Continuation?
        self.discoveredAdapters = AsyncStream { cont in discCont = cont }
        self.discoveredContinuation = discCont

        super.init()
    }

    deinit {
        linkStateContinuation?.finish()
        incomingContinuation?.finish()
        discoveredContinuation?.finish()
    }

    // MARK: - ObdTransport Implementation

    public func connect() async throws {
        linkStateContinuation?.yield(.connecting)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            bleQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: NSError(domain: "AutopalBLE", code: -1, userInfo: [NSLocalizedDescriptionKey: "Deallocated"]))
                    return
                }
                self.isClosed = false
                self.cancelProbeTimer()
                self.probePhase = .idle
                self.candidatePipes = []
                self.acceptedPipe = nil
                self.pendingWriteChunks = []
                self.connectContinuation = continuation
                self.isConnecting = true

                if self.centralManager == nil {
                    self.centralManager = CBCentralManager(
                        delegate: self,
                        queue: self.bleQueue,
                        options: [
                            CBCentralManagerOptionRestoreIdentifierKey: "com.autopal.obd.central",
                            CBCentralManagerOptionShowPowerAlertKey: true
                        ]
                    )
                } else {
                    self.handleCentralState(self.centralManager!.state)
                }
            }
        }
    }

    public func write(_ bytes: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            bleQueue.async { [weak self] in
                guard let self, !self.isClosed, let peripheral = self.peripheral, let acceptedPipe = self.acceptedPipe else {
                    continuation.resume(throwing: NSError(domain: "AutopalBLE", code: -2, userInfo: [NSLocalizedDescriptionKey: "Not connected"]))
                    return
                }
                guard self.writeContinuation == nil else {
                    continuation.resume(throwing: NSError(domain: "AutopalBLE", code: -6, userInfo: [NSLocalizedDescriptionKey: "Write already in flight"]))
                    return
                }

                let writeChar = acceptedPipe.writeCharacteristic
                let maxChunkSize = max(1, peripheral.maximumWriteValueLength(for: self.writeType))
                var chunks: [Data] = []
                if bytes.count <= maxChunkSize {
                    chunks.append(bytes)
                } else {
                    var offset = 0
                    while offset < bytes.count {
                        let chunkLength = min(maxChunkSize, bytes.count - offset)
                        chunks.append(bytes.subdata(in: offset..<(offset + chunkLength)))
                        offset += chunkLength
                    }
                }

                // Write ONLY to the accepted UART characteristic verified via ATZ -> ELM327.
                if self.writeType == .withoutResponse {
                    for chunk in chunks {
                        peripheral.writeValue(chunk, for: writeChar, type: .withoutResponse)
                    }
                    continuation.resume()
                } else if let first = chunks.first {
                    self.pendingWriteChunks = Array(chunks.dropFirst())
                    self.writeContinuation = continuation
                    peripheral.writeValue(first, for: writeChar, type: .withResponse)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    public func close() async {
        bleQueue.async { [weak self] in
            guard let self else { return }
            self.isClosed = true
            self.isConnecting = false
            self.cancelProbeTimer()
            self.probePhase = .idle
            self.candidatePipes = []
            self.acceptedPipe = nil
            self.pendingWriteChunks = []

            if let central = self.centralManager, central.isScanning {
                central.stopScan()
            }
            if let peripheral = self.peripheral, let central = self.centralManager {
                central.cancelPeripheralConnection(peripheral)
            }
            self.peripheral = nil

            if let cont = self.connectContinuation {
                self.connectContinuation = nil
                cont.resume(throwing: NSError(domain: "AutopalBLE", code: -4, userInfo: [NSLocalizedDescriptionKey: "Connection closed"]))
            }
            if let writeCont = self.writeContinuation {
                self.writeContinuation = nil
                writeCont.resume(throwing: NSError(domain: "AutopalBLE", code: -4, userInfo: [NSLocalizedDescriptionKey: "Connection closed"]))
            }
            self.linkStateContinuation?.yield(.disconnected)
        }
    }

    /// Persists the accepted pipe as verified once `ATZ` returns an `ELM327` response.
    public func confirmPipeVerified() {
        bleQueue.async { [weak self] in
            guard let self, let peripheral = self.peripheral, let accepted = self.acceptedPipe else { return }
            BleUartCandidates.saveVerifiedPipe(accepted.pipe, for: peripheral.identifier)
        }
    }

    // MARK: - Central State & Scanning

    private func handleCentralState(_ state: CBManagerState) {
        switch state {
        case .poweredOn:
            // Check if we can reconnect directly to known peripheral
            if let targetId {
                let peripherals = centralManager?.retrievePeripherals(withIdentifiers: [targetId]) ?? []
                if let matched = peripherals.first {
                    connectToPeripheral(matched)
                    return
                }
            }
            // Otherwise, scan without service filter (clones often don't advertise UART UUID)
            centralManager?.scanForPeripherals(
                withServices: nil,
                options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
            )

            // Set 30-second timeout for discovery
            bleQueue.asyncAfter(deadline: .now() + 30.0) { [weak self] in
                guard let self, self.isConnecting, self.peripheral == nil else { return }
                self.centralManager?.stopScan()
                self.failConnection(message: "No OBD adapter found within 30 seconds. Check power and replug if needed.")
            }

        case .poweredOff:
            failConnection(message: "Bluetooth is powered off. Please enable Bluetooth in Settings.")
        case .unauthorized:
            failConnection(message: "Bluetooth permission denied. Allow Bluetooth access in Settings.")
        case .unsupported:
            failConnection(message: "Bluetooth LE is not supported on this device.")
        default:
            break
        }
    }

    private func connectToPeripheral(_ peripheral: CBPeripheral) {
        centralManager?.stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        centralManager?.connect(peripheral, options: nil)
    }

    private func failConnection(message: String) {
        isConnecting = false
        cancelProbeTimer()
        probePhase = .idle
        candidatePipes = []
        acceptedPipe = nil
        pendingWriteChunks = []

        if let peripheral, let central = centralManager {
            central.cancelPeripheralConnection(peripheral)
        }
        self.peripheral = nil

        linkStateContinuation?.yield(.failed(message))
        if let cont = connectContinuation {
            connectContinuation = nil
            cont.resume(throwing: NSError(domain: "AutopalBLE", code: -3, userInfo: [NSLocalizedDescriptionKey: message]))
        }
    }

    private func isPreferredAdapterName(_ name: String) -> Bool {
        BleScanner.isLikelyObdAdapter(name)
    }

    // MARK: - Candidate Pipe Probing (ATZ -> ELM327)

    private func probeCandidate(at index: Int, on peripheral: CBPeripheral) {
        guard !isClosed, self.peripheral === peripheral else { return }
        guard index < candidatePipes.count else {
            failConnection(message: "No ELM327 adapter responded on BLE UART. Replug adapter if used with Android.")
            return
        }

        let candidate = candidatePipes[index]
        writeType = candidate.writeCharacteristic.properties.contains(.writeWithoutResponse)
            ? .withoutResponse
            : .withResponse

        let timeoutWork = DispatchWorkItem { [weak self] in
            guard let self, let activePeripheral = self.peripheral else { return }
            switch self.probePhase {
            case .enablingNotify(let activeIndex, _), .waitingAtz(let activeIndex, _, _):
                guard activeIndex == index else { return }
                self.rejectCandidateAndProbeNext(at: index, on: activePeripheral)
            default:
                break
            }
        }
        probePhase = .enablingNotify(index: index, timeoutWork: timeoutWork)
        bleQueue.asyncAfter(deadline: .now() + Self.atzProbeTimeoutSeconds, execute: timeoutWork)

        // Subscribe to notifications FIRST and wait for didUpdateNotificationStateFor before writing ATZ.
        peripheral.setNotifyValue(true, for: candidate.notifyCharacteristic)
    }

    private func rejectCandidateAndProbeNext(at index: Int, on peripheral: CBPeripheral) {
        cancelProbeTimer()
        guard index < candidatePipes.count else {
            failConnection(message: "No ELM327 adapter responded on BLE UART. Replug adapter if used with Android.")
            return
        }
        let rejected = candidatePipes[index]
        if rejected.isSaved {
            BleUartCandidates.clearSavedPipe(for: peripheral.identifier)
        }
        probePhase = .idle
        if rejected.notifyCharacteristic.isNotifying {
            peripheral.setNotifyValue(false, for: rejected.notifyCharacteristic)
        }
        probeCandidate(at: index + 1, on: peripheral)
    }

    private func sendAtzProbe(to candidate: ResolvedBlePipe, on peripheral: CBPeripheral) {
        let data = Data("ATZ\r".utf8)
        let maxChunkSize = max(1, peripheral.maximumWriteValueLength(for: writeType))
        if data.count <= maxChunkSize {
            peripheral.writeValue(data, for: candidate.writeCharacteristic, type: writeType)
        } else {
            var offset = 0
            while offset < data.count {
                let len = min(maxChunkSize, data.count - offset)
                peripheral.writeValue(data.subdata(in: offset..<(offset + len)), for: candidate.writeCharacteristic, type: writeType)
                offset += len
            }
        }
    }

    private func cancelProbeTimer() {
        switch probePhase {
        case .enablingNotify(_, let timeoutWork), .waitingAtz(_, _, let timeoutWork):
            timeoutWork.cancel()
        case .idle, .accepted:
            break
        }
    }
}

// MARK: - CBCentralManagerDelegate
extension BleTransport: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        handleCentralState(central.state)
    }

    public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        if let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral],
           let restored = peripherals.first {
            connectToPeripheral(restored)
        }
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Unknown"
        let isPreferred = !BleUartCandidates.isExcludedAdvertisement(advertisementData)
            && (BleUartCandidates.advertisesKnownUartService(advertisementData) || isPreferredAdapterName(name))

        discoveredContinuation?.yield(
            DiscoveredBleAdapter(
                id: peripheral.identifier,
                name: name,
                rssi: RSSI.intValue,
                isPreferred: isPreferred
            )
        )

        // Auto-connect check
        guard isConnecting, self.peripheral == nil else { return }

        var matches = false
        if let targetId, peripheral.identifier == targetId {
            matches = true
        } else if let targetName, name.localizedCaseInsensitiveContains(targetName) {
            matches = true
        } else if targetName == nil && targetId == nil && isPreferred {
            matches = true
        }

        if matches {
            connectToPeripheral(peripheral)
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices(nil)
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        failConnection(message: error?.localizedDescription ?? "Failed to connect to peripheral")
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        cancelProbeTimer()
        probePhase = .idle
        candidatePipes = []
        acceptedPipe = nil
        pendingWriteChunks = []
        self.peripheral = nil

        if let cont = connectContinuation {
            isConnecting = false
            connectContinuation = nil
            cont.resume(throwing: error ?? NSError(domain: "AutopalBLE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Disconnected during connection"]))
        }
        if let writeCont = writeContinuation {
            writeContinuation = nil
            writeCont.resume(throwing: error ?? NSError(domain: "AutopalBLE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Disconnected while writing"]))
        }
        linkStateContinuation?.yield(.disconnected)
    }
}

// MARK: - CBPeripheralDelegate
extension BleTransport: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        if let error {
            failConnection(message: "Service discovery error: \(error.localizedDescription)")
            return
        }
        guard let services = peripheral.services, !services.isEmpty else {
            failConnection(message: "No services found on peripheral")
            return
        }

        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        if let error {
            failConnection(message: "Characteristic discovery error: \(error.localizedDescription)")
            return
        }

        guard let services = peripheral.services else { return }

        // Check if all services have finished discovering characteristics
        let allDiscovered = services.allSatisfy { $0.characteristics != nil }
        guard allDiscovered else { return }

        let candidates = BleUartCandidates.candidatePipes(in: services, for: peripheral.identifier)
        guard !candidates.isEmpty else {
            failConnection(message: "No compatible OBD UART service found. Replug adapter if used with Android.")
            return
        }

        candidatePipes = candidates
        probeCandidate(at: 0, on: peripheral)
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard case .enablingNotify(let index, let timeoutWork) = probePhase,
              index < candidatePipes.count,
              characteristic === candidatePipes[index].notifyCharacteristic else {
            // Ignore notification callbacks for previously rejected characteristics or post-acceptance changes.
            return
        }

        if error != nil || !characteristic.isNotifying {
            rejectCandidateAndProbeNext(at: index, on: peripheral)
            return
        }

        let candidate = candidatePipes[index]
        probePhase = .waitingAtz(index: index, buffer: Data(), timeoutWork: timeoutWork)
        sendAtzProbe(to: candidate, on: peripheral)
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard error == nil, let data = characteristic.value, !data.isEmpty else { return }

        switch probePhase {
        case .waitingAtz(let index, var buffer, let timeoutWork):
            guard index < candidatePipes.count,
                  characteristic === candidatePipes[index].notifyCharacteristic else {
                return
            }
            let filtered = data.filter { $0 != 0x00 }
            guard !filtered.isEmpty else { return }
            buffer.append(filtered)
            probePhase = .waitingAtz(index: index, buffer: buffer, timeoutWork: timeoutWork)

            guard let promptIndex = buffer.firstIndex(of: 0x3E) else { return }
            let replyData = buffer.subdata(in: buffer.startIndex..<promptIndex)
            let replyText = String(decoding: replyData, as: UTF8.self)

            if replyText.localizedCaseInsensitiveContains("ELM327") {
                timeoutWork.cancel()
                let accepted = candidatePipes[index]
                probePhase = .accepted(accepted)
                acceptedPipe = accepted
                candidatePipes = []

                BleUartCandidates.saveVerifiedPipe(accepted.pipe, for: peripheral.identifier)

                isConnecting = false
                linkStateContinuation?.yield(.connected)
                if let cont = connectContinuation {
                    connectContinuation = nil
                    cont.resume()
                }
            } else {
                rejectCandidateAndProbeNext(at: index, on: peripheral)
            }

        case .accepted(let accepted):
            guard characteristic === accepted.notifyCharacteristic else { return }
            incomingContinuation?.yield(data)

        case .idle, .enablingNotify:
            break
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard let cont = writeContinuation else { return }
        if let error {
            pendingWriteChunks = []
            writeContinuation = nil
            cont.resume(throwing: error)
            return
        }
        if !pendingWriteChunks.isEmpty, let acceptedPipe {
            let nextChunk = pendingWriteChunks.removeFirst()
            peripheral.writeValue(nextChunk, for: acceptedPipe.writeCharacteristic, type: .withResponse)
        } else {
            writeContinuation = nil
            cont.resume()
        }
    }
}
