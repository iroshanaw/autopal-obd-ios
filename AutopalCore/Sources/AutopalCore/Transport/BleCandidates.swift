import Foundation

/// One known BLE UART pipe entry decoded from `Resources/ble_candidates.json` (CAPABILITY-MODEL §7).
public struct BleCandidateEntry: Codable, Sendable, Equatable, Hashable {
    public let name: String
    public let service: String
    public let notify: String
    public let write: String

    public init(name: String, service: String, notify: String, write: String) {
        self.name = name
        self.service = service
        self.notify = notify
        self.write = write
    }
}

public enum BleCandidatesError: Error, Equatable {
    case invalid(String)
}

/// Loader for `Resources/ble_candidates.json` (shared byte-for-byte with Android).
/// Exposed publicly from `AutopalCore` because `Bundle.module` is internal to the package.
public enum BleCandidatesRegistry: Sendable {
    private struct FilePayload: Decodable {
        let version: Int
        let candidates: [BleCandidateEntry]
    }

    public static let shared: [BleCandidateEntry] = {
        guard let url = Bundle.module.url(forResource: "ble_candidates", withExtension: "json")
                ?? Bundle.module.url(forResource: "ble_candidates", withExtension: "json", subdirectory: "Resources"),
              let data = try? Data(contentsOf: url) else {
            fatalError("AutopalCore resource ble_candidates.json is missing from the package bundle")
        }
        do {
            return try parse(data)
        } catch {
            fatalError("Resources/ble_candidates.json is invalid: \(error)")
        }
    }()

    public static func parse(_ data: Data) throws -> [BleCandidateEntry] {
        let payload: FilePayload
        do {
            payload = try JSONDecoder().decode(FilePayload.self, from: data)
        } catch {
            throw BleCandidatesError.invalid("ble_candidates.json: \(error.localizedDescription)")
        }
        guard payload.version >= 1 else {
            throw BleCandidatesError.invalid("ble_candidates.json: unsupported version \(payload.version)")
        }
        guard !payload.candidates.isEmpty else {
            throw BleCandidatesError.invalid("ble_candidates.json: candidates list is empty")
        }
        return try payload.candidates.map { entry in
            let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let service = entry.service.trimmingCharacters(in: .whitespacesAndNewlines)
            let notify = entry.notify.trimmingCharacters(in: .whitespacesAndNewlines)
            let write = entry.write.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !service.isEmpty, !notify.isEmpty, !write.isEmpty else {
                throw BleCandidatesError.invalid("ble_candidates.json: candidate entry has empty field")
            }
            return BleCandidateEntry(name: name, service: service, notify: notify, write: write)
        }
    }
}
