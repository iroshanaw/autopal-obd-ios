import Foundation
import CoreBluetooth
import AutopalCore

/// Represents a candidate BLE UART pipe consisting of a service, notify, and write characteristic.
nonisolated public struct BleUartPipe: Sendable, Equatable, Hashable, Codable {
    public let serviceUUID: String
    public let notifyUUID: String
    public let writeUUID: String
    public let name: String

    public init(serviceUUID: String, notifyUUID: String, writeUUID: String, name: String) {
        self.serviceUUID = serviceUUID
        self.notifyUUID = notifyUUID
        self.writeUUID = writeUUID
        self.name = name
    }

    public init(entry: BleCandidateEntry) {
        self.serviceUUID = entry.service
        self.notifyUUID = entry.notify
        self.writeUUID = entry.write
        self.name = entry.name
    }

    public var serviceCBUUID: CBUUID { CBUUID(string: serviceUUID) }
    public var notifyCBUUID: CBUUID { CBUUID(string: notifyUUID) }
    public var writeCBUUID: CBUUID { CBUUID(string: writeUUID) }

    public func matchesUUIDs(of other: BleUartPipe) -> Bool {
        serviceCBUUID == other.serviceCBUUID
            && notifyCBUUID == other.notifyCBUUID
            && writeCBUUID == other.writeCBUUID
    }
}

/// Resolved pair of CoreBluetooth characteristics for OBD communication.
nonisolated public struct ResolvedBlePipe: @unchecked Sendable {
    public let pipe: BleUartPipe
    public let notifyCharacteristic: CBCharacteristic
    public let writeCharacteristic: CBCharacteristic
    public let isSaved: Bool

    public init(
        pipe: BleUartPipe,
        notifyCharacteristic: CBCharacteristic,
        writeCharacteristic: CBCharacteristic,
        isSaved: Bool = false
    ) {
        self.pipe = pipe
        self.notifyCharacteristic = notifyCharacteristic
        self.writeCharacteristic = writeCharacteristic
        self.isSaved = isSaved
    }
}

/// The ONLY file in the project where BLE UUID helpers live (ARCHITECTURE §4.3, CAPABILITY-MODEL §7).
/// Known pipe candidates come from `AutopalCore`'s shared `ble_candidates.json`; no adapter UUIDs are hardcoded.
/// A pipe is accepted only when `ATZ` returns text containing `ELM327`.
nonisolated public enum BleUartCandidates: Sendable {

    /// Standard Bluetooth SIG utility services ignored by the heuristic fallback (GAP, GATT, Device Info, Battery).
    private static let ignoredStandardServiceStrings: [String] = ["1800", "1801", "180A", "180F"]

    /// Non-OBD Bluetooth SIG consumer services (HID, Heart Rate, Cycling, Fast Pair) excluded from OBD candidate probing.
    private static let excludedConsumerServiceStrings: [String] = ["1812", "180D", "1816", "FE2C"]

    /// Candidate pipes decoded from the shared `ble_candidates.json` resource via `AutopalCore`.
    public static var standardCandidates: [BleUartPipe] {
        BleCandidatesRegistry.shared.map(BleUartPipe.init(entry:))
    }

    /// True when the peripheral's advertisement packet lists a service UUID from `ble_candidates.json`.
    public static func advertisesKnownUartService(_ advertisementData: [String: Any]) -> Bool {
        let advertised = advertisedServices(from: advertisementData)
        guard !advertised.isEmpty else { return false }
        let known = Set(standardCandidates.map(\.serviceCBUUID))
        return !known.isDisjoint(with: advertised)
    }

    /// True when advertisement metadata clearly identifies a non-OBD consumer device (e.g. Apple Continuity, HID, wearable).
    public static func isExcludedAdvertisement(_ advertisementData: [String: Any]) -> Bool {
        if advertisesKnownUartService(advertisementData) {
            return false
        }
        // Apple Bluetooth SIG company identifier 0x004C (little-endian) — phones, Macs, AirPods, Watches.
        if let mfg = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
           mfg.count >= 2, mfg[0] == 0x4C, mfg[1] == 0x00 {
            return true
        }
        let advertised = advertisedServices(from: advertisementData)
        let excluded = Set(excludedConsumerServiceStrings.map { CBUUID(string: $0) })
        return !excluded.isDisjoint(with: advertised)
    }

    private static func advertisedServices(from advertisementData: [String: Any]) -> Set<CBUUID> {
        var out = Set<CBUUID>()
        if let primary = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] {
            out.formUnion(primary)
        }
        if let overflow = advertisementData[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] {
            out.formUnion(overflow)
        }
        return out
    }

    // MARK: - Pipe Persistence

    private static let defaultsKeyPrefix = "autopal_ble_verified_pipe_"

    /// Returns the verified pipe saved for this peripheral identifier, if any.
    public static func savedPipe(for peripheralId: UUID, suiteName: String = "group.com.obdla.app") -> BleUartPipe? {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        let key = defaultsKeyPrefix + peripheralId.uuidString
        guard let data = defaults.data(forKey: key),
              let pipe = try? JSONDecoder().decode(BleUartPipe.self, from: data) else {
            return nil
        }
        return pipe
    }

    /// Saves a confirmed pipe after `ATZ` returns text containing `ELM327`.
    public static func saveVerifiedPipe(_ pipe: BleUartPipe, for peripheralId: UUID, suiteName: String = "group.com.obdla.app") {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        let key = defaultsKeyPrefix + peripheralId.uuidString
        if let data = try? JSONEncoder().encode(pipe) {
            defaults.set(data, forKey: key)
        }
    }

    /// Removes a saved pipe if it fails `ATZ` verification on a later connection.
    public static func clearSavedPipe(for peripheralId: UUID, suiteName: String = "group.com.obdla.app") {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        let key = defaultsKeyPrefix + peripheralId.uuidString
        defaults.removeObject(forKey: key)
    }

    // MARK: - Pipe Resolution

    /// Returns all candidate pipes in priority order for `ATZ` verification:
    /// 1. Saved verified pipe for this peripheral identifier
    /// 2. Known pipes from `ble_candidates.json` (in JSON order)
    /// 3. Heuristic: non-standard services offering notify/indicate + write/writeWithoutResponse
    public static func candidatePipes(
        in services: [CBService],
        for peripheralId: UUID,
        suiteName: String = "group.com.obdla.app"
    ) -> [ResolvedBlePipe] {
        var resolved: [ResolvedBlePipe] = []

        func appendIfNew(_ item: ResolvedBlePipe) {
            let duplicate = resolved.contains { existing in
                existing.notifyCharacteristic.uuid == item.notifyCharacteristic.uuid
                    && existing.writeCharacteristic.uuid == item.writeCharacteristic.uuid
                    && existing.pipe.serviceCBUUID == item.pipe.serviceCBUUID
            }
            if !duplicate {
                resolved.append(item)
            }
        }

        func matchKnown(_ pipe: BleUartPipe, isSaved: Bool) -> ResolvedBlePipe? {
            guard let service = services.first(where: { $0.uuid == pipe.serviceCBUUID }),
                  let characteristics = service.characteristics,
                  let notifyChar = characteristics.first(where: {
                      $0.uuid == pipe.notifyCBUUID && supportsNotify($0)
                  }),
                  let writeChar = characteristics.first(where: {
                      $0.uuid == pipe.writeCBUUID && supportsWrite($0)
                  }) else {
                return nil
            }
            return ResolvedBlePipe(
                pipe: pipe,
                notifyCharacteristic: notifyChar,
                writeCharacteristic: writeChar,
                isSaved: isSaved
            )
        }

        // 1. Saved verified pipe
        if let saved = savedPipe(for: peripheralId, suiteName: suiteName),
           let match = matchKnown(saved, isSaved: true) {
            appendIfNew(match)
        }

        // 2. Shared candidates from ble_candidates.json
        for candidate in standardCandidates {
            if let match = matchKnown(candidate, isSaved: false) {
                appendIfNew(match)
            }
        }

        // 3. Heuristic: non-standard service offering notify/indicate + write
        let ignoredServices = Set(ignoredStandardServiceStrings.map { CBUUID(string: $0) })
        for service in services {
            if ignoredServices.contains(service.uuid) {
                continue
            }
            guard let characteristics = service.characteristics else { continue }
            let notifyChars = characteristics.filter { supportsNotify($0) }
            let writeChars = characteristics.filter { supportsWrite($0) }
            guard !notifyChars.isEmpty, !writeChars.isEmpty else { continue }

            // Prefer distinct notify/write characteristics if available, then fall back to shared characteristic
            let notifyChar = notifyChars.first(where: { n in writeChars.contains(where: { $0.uuid != n.uuid }) })
                ?? notifyChars[0]
            let writeChar = writeChars.first(where: { $0.uuid != notifyChar.uuid })
                ?? writeChars[0]

            let heuristicPipe = BleUartPipe(
                serviceUUID: service.uuid.uuidString,
                notifyUUID: notifyChar.uuid.uuidString,
                writeUUID: writeChar.uuid.uuidString,
                name: "Heuristic (\(service.uuid.uuidString))"
            )
            appendIfNew(
                ResolvedBlePipe(
                    pipe: heuristicPipe,
                    notifyCharacteristic: notifyChar,
                    writeCharacteristic: writeChar,
                    isSaved: false
                )
            )
        }

        return resolved
    }

    /// Resolves the highest-priority candidate pipe from discovered services.
    public static func resolvePipe(
        in services: [CBService],
        for peripheralId: UUID,
        suiteName: String = "group.com.obdla.app"
    ) -> ResolvedBlePipe? {
        candidatePipes(in: services, for: peripheralId, suiteName: suiteName).first
    }

    private static func supportsNotify(_ characteristic: CBCharacteristic) -> Bool {
        characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate)
    }

    private static func supportsWrite(_ characteristic: CBCharacteristic) -> Bool {
        characteristic.properties.contains(.writeWithoutResponse) || characteristic.properties.contains(.write)
    }
}
