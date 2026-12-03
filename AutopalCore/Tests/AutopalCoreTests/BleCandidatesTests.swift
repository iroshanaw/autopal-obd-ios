import Testing
import Foundation
@testable import AutopalCore

@Suite("BLE UART candidates JSON registry")
struct BleCandidatesTests {

    @Test("BleCandidatesRegistry.shared loads ble_candidates.json in priority order")
    func testSharedCandidatesLoad() {
        let candidates = BleCandidatesRegistry.shared
        #expect(candidates.count == 4)

        #expect(candidates[0].name == "Vgate / IOS-VLINK")
        #expect(candidates[0].service.lowercased().hasPrefix("000018f0"))
        #expect(candidates[0].notify.lowercased().hasPrefix("00002af0"))
        #expect(candidates[0].write.lowercased().hasPrefix("00002af1"))

        #expect(candidates[1].name == "Nordic UART")
        #expect(candidates[2].name == "HM-10")
        #expect(candidates[3].name == "Microchip Transparent UART")

        // Ensure vendor-only characteristics are never listed in ble_candidates.json
        for entry in candidates {
            let joined = "\(entry.service) \(entry.notify) \(entry.write)".uppercased()
            #expect(!joined.contains("BEF8D6C9"))
            #expect(!joined.contains("FF15"))
        }
    }

    @Test("BleCandidatesRegistry.parse rejects empty fields and malformed JSON")
    func testParseValidation() {
        #expect(throws: BleCandidatesError.self) {
            try BleCandidatesRegistry.parse(Data("{}".utf8))
        }
        #expect(throws: BleCandidatesError.self) {
            try BleCandidatesRegistry.parse(Data(#"{"version": 1, "candidates": []}"#.utf8))
        }
        #expect(throws: BleCandidatesError.self) {
            try BleCandidatesRegistry.parse(Data(#"{"version": 1, "candidates": [{"name": "", "service": "18F0", "notify": "2AF0", "write": "2AF1"}]}"#.utf8))
        }
        #expect(throws: BleCandidatesError.self) {
            try BleCandidatesRegistry.parse(Data(#"{"version": 0, "candidates": [{"name": "Test", "service": "18F0", "notify": "2AF0", "write": "2AF1"}]}"#.utf8))
        }
    }
}
