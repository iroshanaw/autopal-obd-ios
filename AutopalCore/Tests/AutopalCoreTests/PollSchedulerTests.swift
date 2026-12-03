import Testing
import Foundation
@testable import AutopalCore

@Suite("Poll scheduler: tiers from readings.json, packing, rate, DIAG")
struct PollSchedulerTests {
    /// Commands without the DIAG items (0101, 03, 07, 0A, DIAG/ONCE readings).
    private func data(_ batch: [String]) -> [String] {
        batch.filter { !["0101", "03", "07", "0A"].contains($0) && !$0.hasPrefix("06") }
    }

    @Test("FAST tier order comes from readings.json: 010C 010D 0111 0104")
    func fastTierOrder() {
        var scheduler = PollScheduler(supportedPids: [0x0C, 0x0D, 0x11, 0x04], isCan: false)
        #expect(data(scheduler.nextBatch(elapsedMs: 0)) == ["010C", "010D", "0111", "0104"])
        #expect(data(scheduler.nextBatch(elapsedMs: 200)) == ["010C", "010D", "0111", "0104"])
    }

    @Test("Unsupported PIDs are excluded from all batches")
    func unsupportedExcluded() {
        var scheduler = PollScheduler(supportedPids: [0x0C, 0x0D], isCan: false, initialFullCycle: true)
        let batch = scheduler.nextBatch(elapsedMs: 0)
        #expect(data(batch) == ["010C", "010D"])
    }

    @Test("MEDIUM every 2000 ms, SLOW every 30000 ms")
    func tierIntervals() {
        var scheduler = PollScheduler(supportedPids: [0x0C, 0x05, 0x46], isCan: false)
        #expect(data(scheduler.nextBatch(elapsedMs: 0)) == ["010C"])
        #expect(data(scheduler.nextBatch(elapsedMs: 1000)) == ["010C"])
        #expect(data(scheduler.nextBatch(elapsedMs: 2000)) == ["010C", "0105"])
        #expect(!scheduler.nextBatch(elapsedMs: 10000).contains("0146"))
        #expect(scheduler.nextBatch(elapsedMs: 30000).contains("0146"))
    }

    @Test("ATRV is polled in MEDIUM only when the battery slot uses the adapter")
    func adapterVoltageInMedium() {
        var scheduler = PollScheduler(supportedPids: [0x0C], isCan: false, initialFullCycle: true)
        #expect(!scheduler.nextBatch(elapsedMs: 0).contains("ATRV"))
        scheduler.pollAdapterVoltage = true
        #expect(scheduler.nextBatch(elapsedMs: 2000).contains("ATRV"))
    }

    @Test("CAN response hint on single Mode 01 data PIDs only")
    func responseCountHint() {
        var scheduler = PollScheduler(supportedPids: [0x0C, 0x0D, 0x31], isCan: true, hintEnabled: true, initialFullCycle: true)
        let batch = scheduler.nextBatch(elapsedMs: 0)
        #expect(batch.contains("010C1"))
        #expect(batch.contains("010D1"))
        #expect(batch.contains("01311"))
        #expect(batch.contains("0101"))  // readiness is never hinted
        #expect(batch.contains("03"))

        scheduler.enableHint(false)
        let noHint = scheduler.nextBatch(elapsedMs: 100)
        #expect(noHint.contains("010C"))
        #expect(!noHint.contains("010C1"))
    }

    @Test("PID dropped after 3 consecutive NO DATA replies")
    func dropAfterThreeNoData() {
        var scheduler = PollScheduler(supportedPids: [0x0C, 0x05], isCan: false)
        for _ in 0..<3 { scheduler.recordResult(command: "0105", reply: .noData) }
        #expect(scheduler.isDropped("0105"))
        #expect(!scheduler.nextBatch(elapsedMs: 2000).contains("0105"))
    }

    @Test("Packing: at most 6 PIDs per request, never hinted; off again on request")
    func packing() {
        // FAST: 0C 0D 11 04; MEDIUM: 05 0F 42 10 06 07 0B 0E (8 PIDs → 6 + 2)
        let supported: Set<UInt8> = [0x0C, 0x0D, 0x11, 0x04, 0x05, 0x0F, 0x42, 0x10, 0x06, 0x07, 0x0B, 0x0E]
        var scheduler = PollScheduler(supportedPids: supported, isCan: true, hintEnabled: true, initialFullCycle: true)
        scheduler.enablePacking()
        let batch = data(scheduler.nextBatch(elapsedMs: 0))
        #expect(batch.first == "010C0D1104")
        let packed = batch.filter { Discovery.isPackedRequest($0) }
        #expect(packed.allSatisfy { ($0.count - 2) / 2 <= PollScheduler.maxPacked })
        #expect(packed.count == 3)

        scheduler.disablePacking()
        #expect(data(scheduler.nextBatch(elapsedMs: 100)) == ["010C1", "010D1", "01111", "01041"])
    }

    @Test("Below 4 replies/s for 30 s, FAST shrinks to RPM + speed; recovers when faster")
    func rateAdaptive() {
        var scheduler = PollScheduler(supportedPids: [0x0C, 0x0D, 0x11, 0x04], isCan: false)
        // 60 replies in 30 s = 2 per second
        for i in 0...60 { scheduler.recordReply(answered: true, nowMs: Int64(i) * 500) }
        #expect(scheduler.reducedFast)
        #expect((scheduler.measuredRateHz ?? 0) < PollScheduler.minRateHz)
        #expect(data(scheduler.nextBatch(elapsedMs: 0)) == ["010C", "010D"])

        // 300 replies in the next 30 s = 10 per second
        for i in 1...300 { scheduler.recordReply(answered: true, nowMs: 30_000 + Int64(i) * 100) }
        #expect(!scheduler.reducedFast)
        #expect(data(scheduler.nextBatch(elapsedMs: 100)) == ["010C", "010D", "0111", "0104"])
    }

    @Test("DIAG: 0A every 60 s; code history and misfire every 5 min; fuel type once")
    func diagIntervals() {
        // 31 = distance since clear (DIAG), 51 = fuel type (ONCE)
        var scheduler = PollScheduler(supportedPids: [0x0C, 0x31, 0x51], isCan: false, initialFullCycle: true)
        scheduler.setMisfireMids(["A1", "A2"])
        let first = scheduler.nextBatch(elapsedMs: 0)
        #expect(first.contains("0A") && first.contains("0131") && first.contains("0151"))
        #expect(first.contains("06A1") && first.contains("06A2"))

        let at60 = scheduler.nextBatch(elapsedMs: 60_000)
        #expect(at60.contains("0A"))
        #expect(!at60.contains("0131") && !at60.contains("06A1") && !at60.contains("0151"))

        let at300 = scheduler.nextBatch(elapsedMs: 300_000)
        #expect(at300.contains("0131") && at300.contains("06A1"))
        #expect(!at300.contains("0151"))
    }
}
