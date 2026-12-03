import Testing
import Foundation
@testable import AutopalCore

@Suite("Universal-car Phase 1 capability model")
struct UniversalCarTests {

    @Test("CAPABILITY-MODEL §8 assertions on petrol-can11-nofuel-novin.elm including second-connect fingerprint")
    func testRecordedNoFuelNoVinFullAssertions() async {
        func runOnce() async -> (VehicleSnapshot, String) {
            let content = AllFixturesTests.loadFixture(named: "recorded/petrol-can11-nofuel-novin")
            let script = FixtureTransport.parse(content: content)
            let clock = TestClock(autoAdvanceThreshold: .milliseconds(300))
            let transport = FixtureTransport(script: script, clock: clock)
            let client = ObdClient(transport: transport, clock: clock)
            await client.runCycles(count: script.cycles)
            return (await client.currentSnapshot, await client.trafficLogExport())
        }

        let (first, log1) = await runOnce()
        let (second, _) = await runOnce()

        // 1. Slot 4 -> Intake air; notReported lists fuel_level and maf
        #expect(first.slots.first { $0.kind == .fuel } == Slot(kind: .fuel, readingId: "intake_air", title: "Intake air"))
        #expect(first.notReported.prefix(2) == ["fuel_level", "maf"])

        // 2. Fingerprint uses SHA-256 hash path (no VIN) and matches on a second connect
        let fp1 = first.capabilities?.fingerprint ?? ""
        #expect(fp1.count == 64)
        #expect(fp1.unicodeScalars.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) })
        #expect(fp1 == second.capabilities?.fingerprint)

        // 3. Code history: 7,934 km, 255+ warm-ups, not flagged recent
        #expect(first.codeHistory?.distanceSinceClearKm == 7934)
        #expect(first.codeHistory?.warmupsAtLeast255 == true)
        #expect(first.codeHistory?.clearedRecently == false)

        // 4. Cylinders == 3; HealthCheck row 6 (Misfires) is OK
        #expect(first.capabilities?.cylinders == 3)
        let check = HealthCheck.evaluate([first])
        #expect(check.outcomes.map(\.item) == [.faultCodes, .readiness, .charging, .cooling, .fuelMixture, .misfires])
        #expect(check.outcome(.misfires).level == .ok)
        #expect(check.outcome(.misfires).secondaryValue == 3)

        // 5. ECU name & 3 calibration IDs
        #expect(first.capabilities?.identity.ecuName == "ECM-EngineControl")
        #expect(first.capabilities?.identity.calibrationIds == ["97R13400", "A2001000", "D42HC42"])

        // 6. Traffic log has no refused / forbidden commands
        #expect(!log1.contains("REFUSED"))
    }

    @Test("ReadingRegistry decodes u32_scale, bitfield, enum, ascii and rejects implausible values")
    func testReadingRegistryKindsAndPlausibility() throws {
        let json = """
        {
          "version": 1,
          "readings": [
            {"id": "u32_test", "source": {"mode": "01", "pid": "A0"}, "decode": {"kind": "u32_scale", "k": 0.5}, "unit": "m", "tier": "SLOW", "label": "U32", "plausible": [0, 1000], "group": "test"},
            {"id": "bf_test", "source": {"mode": "01", "pid": "A1"}, "decode": {"kind": "bitfield", "bytes": 2}, "unit": "", "tier": "SLOW", "label": "BF", "plausible": [0, 65535], "group": "test"},
            {"id": "ascii_test", "source": {"mode": "01", "pid": "A2"}, "decode": {"kind": "ascii", "bytes": 4}, "unit": "", "tier": "ONCE", "label": "ASC", "plausible": [0, 0], "group": "test"}
          ]
        }
        """
        let reg = try ReadingRegistry.parse(Data(json.utf8))
        let u32Def = try #require(reg.byId("u32_test"))
        #expect(reg.decode(u32Def, [0x00, 0x00, 0x01, 0x00]) == 128.0)
        // Out of plausible [0, 1000]: 0x00001000 * 0.5 = 2048 -> nil
        #expect(reg.decode(u32Def, [0x00, 0x00, 0x10, 0x00]) == nil)

        let bfDef = try #require(reg.byId("bf_test"))
        #expect(reg.decode(bfDef, [0x12, 0x34]) == Double(0x1234))

        let ascDef = try #require(reg.byId("ascii_test"))
        #expect(reg.decodeText(ascDef, Array("TEST".utf8)) == "TEST")

        // Real registry plausibility & enum label
        let coolantDef = try #require(ReadingRegistry.shared.byId("coolant"))
        #expect(ReadingRegistry.shared.decode(coolantDef, [0xFF]) == nil) // 215 C > 150 C plausible max
        #expect(ReadingRegistry.shared.enumLabel("fuel_type", 1) == "Petrol")
    }

    @Test("HealthCheck row 2 (code history) and row 6 (misfires) thresholds")
    func testHealthCheckUniversalRows() {
        var caps = VehicleCapabilities()
        caps.cylinders = 3

        let cleanMisfire = MisfireCounters(cylinders: [
            CylinderMisfire(cylinder: 1, last10DrivesAverage: 0, thisDrive: 0),
            CylinderMisfire(cylinder: 2, last10DrivesAverage: 0, thisDrive: 0),
            CylinderMisfire(cylinder: 3, last10DrivesAverage: 0, thisDrive: 0)
        ])
        let incompleteRs = ReadinessStatus(
            milOn: false, dtcCount: 0, engine: .spark,
            available: [.misfire, .catalyst, .evap], incomplete: [.catalyst, .evap]
        )

        // Cleared recently + complete monitors -> OK (information only)
        let recentComplete = VehicleSnapshot(
            phase: .live,
            readings: ["RPM": 800, "COOLANT_TEMP": 90, "CONTROL_MODULE_VOLTAGE": 14.1],
            readiness: ReadinessStatus(milOn: false, dtcCount: 0, engine: .spark, available: [.catalyst], incomplete: []),
            capabilities: caps,
            codeHistory: CodeHistory(distanceSinceClearKm: 40, warmupsSinceClear: 2, incompleteMonitors: 0),
            misfire: cleanMisfire
        )
        #expect(HealthCheck.evaluate([recentComplete]).outcome(.readiness).level == .ok)
        #expect(HealthCheck.evaluate([recentComplete]).outcome(.misfires).level == .ok)

        // Cleared recently + incomplete monitors -> warning
        let recentIncomplete = VehicleSnapshot(
            phase: .live,
            readings: ["RPM": 800, "COOLANT_TEMP": 90, "CONTROL_MODULE_VOLTAGE": 14.1],
            readiness: incompleteRs,
            capabilities: caps,
            codeHistory: CodeHistory(distanceSinceClearKm: 40, warmupsSinceClear: 2, incompleteMonitors: 2),
            misfire: cleanMisfire
        )
        #expect(HealthCheck.evaluate([recentIncomplete]).outcome(.readiness).level == .warning)

        // Misfire 10-drive average > 0 -> warning
        let someMisfires = MisfireCounters(cylinders: [
            CylinderMisfire(cylinder: 1, last10DrivesAverage: 0, thisDrive: 0),
            CylinderMisfire(cylinder: 2, last10DrivesAverage: 4, thisDrive: 1),
            CylinderMisfire(cylinder: 3, last10DrivesAverage: 0, thisDrive: 0)
        ])
        let misfireWarn = VehicleSnapshot(
            phase: .live,
            readings: ["RPM": 800, "COOLANT_TEMP": 90, "CONTROL_MODULE_VOLTAGE": 14.1],
            capabilities: caps,
            misfire: someMisfires
        )
        let warnOutcome = HealthCheck.evaluate([misfireWarn]).outcome(.misfires)
        #expect(warnOutcome.level == .warning)
        #expect(warnOutcome.items == ["2"])

        // Stored misfire code P0302 -> critical
        let misfireCrit = VehicleSnapshot(
            phase: .live,
            readings: ["RPM": 800, "COOLANT_TEMP": 90, "CONTROL_MODULE_VOLTAGE": 14.1],
            storedDtcs: ["P0302"],
            capabilities: caps,
            misfire: someMisfires
        )
        #expect(HealthCheck.evaluate([misfireCrit]).outcome(.misfires).level == .critical)
    }

    @Test("Fuel alerts are suppressed when slot 4 is not a fuel source")
    func testFuelAlertsDisabledWithoutFuelSource() {
        var engine = AlertEngine(profile: .petrol6500)
        let input0 = AlertInput(timestampMs: 0, rpm: 800, coolant: 90, voltage: 14.0, fuel: 3.0, fuelSourceActive: false)
        let input1 = AlertInput(timestampMs: 15_000, rpm: 800, coolant: 90, voltage: 14.0, fuel: 3.0, fuelSourceActive: false)
        _ = engine.evaluate(input: input0)
        let res = engine.evaluate(input: input1)
        #expect(!res.active.contains(.fuelLow))
        #expect(!res.active.contains(.fuelCritical))
    }

    @Test("Mode 0A permanent DTCs, FreezeFrameDecoder, and all-FF VIN rejection")
    func testMode0AFreezeFrameAndInvalidVin() {
        #expect(Dtc.decode(lines: ["4A010420"], isCan: true) == ["P0420"])
        #expect(Dtc.decode(lines: ["4A00"], isCan: true).isEmpty)

        #expect(FreezeFrameDecoder.parseDtc(lines: ["4202000302"]) == "P0302")
        #expect(FreezeFrameDecoder.parseDtc(lines: ["4202000000"]) == nil)
        if let rpmDef = ReadingRegistry.shared.byId("rpm") {
            #expect(FreezeFrameDecoder.parseValue(rpmDef, lines: ["420C001AF8"], registry: .shared) == 1726.0)
        }

        let ffVin = String(repeating: Character(UnicodeScalar(0xFF)), count: 17)
        #expect(!Fingerprint.isValidVin(ffVin))
        #expect(!Fingerprint.isValidVin("1HGCM82633I004352")) // 'I' invalid in VIN
        #expect(Fingerprint.isValidVin("1HGCM82633A004352"))
    }
}
