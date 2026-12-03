import Testing
@testable import AutopalCore

/// Same cases as Android `HealthCheckTest.kt` (docs/PARITY.md).
@Suite("HealthCheck — shared six checks and limits")
struct HealthCheckTests {

    func live(rpm: Double? = 800, speed: Double? = 0, coolant: Double? = 90, volts: Double? = 14.1,
              ltft: Double? = 2, stft: Double? = 0, stored: [String] = [], pending: [String] = [],
              readiness: ReadinessStatus? = nil, drop: [String] = []) -> VehicleSnapshot {
        var r: [String: Double] = [:]
        if let rpm { r["RPM"] = rpm }; if let speed { r["SPEED"] = speed }; if let coolant { r["COOLANT_TEMP"] = coolant }
        if let volts { r["CONTROL_MODULE_VOLTAGE"] = volts }; if let ltft { r["LONG_FUEL_TRIM_B1"] = ltft }
        if let stft { r["SHORT_FUEL_TRIM_B1"] = stft }
        for k in drop { r[k] = nil }
        return VehicleSnapshot(phase: .live, readings: r, readiness: readiness, storedDtcs: stored, pendingDtcs: pending)
    }

    @Test func orderMatchesDesign() {
        #expect(HealthCheck.evaluate([live()]).outcomes.map(\.item) == [.faultCodes, .readiness, .charging, .cooling, .fuelMixture, .sensors])
    }

    @Test func noLiveSamplesIsIncompleteWithNoValues() {
        let r = HealthCheck.evaluate([VehicleSnapshot()])
        #expect(r.verdict == .incomplete)
        #expect(r.outcomes.allSatisfy { $0.level == .unavailable && $0.value == nil })
    }

    @Test func healthy() { #expect(HealthCheck.evaluate(Array(repeating: live(), count: 60)).verdict == .healthy) }

    @Test func storedCodesServiceSoon() {
        let r = HealthCheck.evaluate([live(stored: ["P0420", "P0133"])])
        #expect(r.verdict == .serviceSoon)
        #expect(r.outcome(.faultCodes).items == ["P0420", "P0133"])
        #expect(r.attentionCount == 1)
    }

    @Test func misfireStopSafely() { #expect(HealthCheck.evaluate([live(stored: ["P0302"])]).verdict == .stopSafely) }

    @Test func pendingOnlyIsNotAFault() { #expect(HealthCheck.evaluate([live(pending: ["P0171"])]).outcome(.faultCodes).level == .ok) }

    @Test func readinessXOfY() {
        let rs = ReadinessStatus(milOn: false, dtcCount: 0, engine: .spark,
                                 available: [.misfire, .fuelSystem, .components, .catalyst, .evap, .o2Sensor, .o2Heater, .egr],
                                 incomplete: [.evap])
        let o = HealthCheck.evaluate([live(readiness: rs)]).outcome(.readiness)
        #expect(o.value == 7 && o.total == 8 && o.items == ["EVAP"] && o.level == .ok)
    }

    @Test func chargingSharedLimits() {
        #expect(HealthCheck.evaluate([live(volts: 13.0)]).outcome(.charging).reason == .chargingLow)
        #expect(HealthCheck.evaluate([live(volts: 13.1)]).outcome(.charging).reason == .chargingNormal)
        #expect(HealthCheck.evaluate([live(volts: 15.2)]).outcome(.charging).level == .critical)
        #expect(HealthCheck.evaluate([live(rpm: 0, volts: 12.3)]).outcome(.charging).reason == .batteryOkEngineOff)
    }

    @Test func coolingSharedLimits() {
        #expect(HealthCheck.evaluate([live(coolant: 111)]).outcome(.cooling).level == .ok)
        #expect(HealthCheck.evaluate([live(coolant: 112)]).outcome(.cooling).level == .warning)
        #expect(HealthCheck.evaluate([live(coolant: 118)]).outcome(.cooling).level == .critical)
        #expect(HealthCheck.evaluate([live(coolant: 92), live(coolant: 96)]).outcome(.cooling).reason == .coolantRising)
    }

    @Test func mixtureTenPercentAndColdIgnored() {
        #expect(HealthCheck.evaluate([live(ltft: 10)]).outcome(.fuelMixture).level == .warning)
        #expect(HealthCheck.evaluate([live(ltft: 9.9)]).outcome(.fuelMixture).level == .ok)
        #expect(HealthCheck.evaluate([live(coolant: 60, ltft: 20)]).outcome(.fuelMixture).reason == .engineNotWarm)
    }

    @Test func sensorsRespondingOfSeen() {
        let o = HealthCheck.evaluate([live(), live(drop: ["LONG_FUEL_TRIM_B1"])]).outcome(.sensors)
        #expect(o.total == 6 && o.value == 5 && o.reason == .someNotResponding)
    }

    @Test func missingReadingUnavailableNotDefaulted() {
        let o = HealthCheck.evaluate([live(ltft: nil)]).outcome(.fuelMixture)
        #expect(o.level == .unavailable && o.value == nil)
    }
}
