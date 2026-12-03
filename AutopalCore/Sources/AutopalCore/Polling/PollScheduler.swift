import Foundation

/// Tiered polling (ARCHITECTURE-iOS §5.4, CAPABILITY-MODEL §5). Polls only readings the car supports, with tiers
/// from readings.json; row order in readings.json is the poll order inside a tier, so FAST stays
/// `010C, 010D, 0111, 0104` (fixture `clone_quirks.elm` depends on it). Same rules as Android `PollScheduler.kt`;
/// iOS asks for one batch per cycle instead of one command per step.
///
/// - FAST every cycle; MEDIUM every 2 s (plus `ATRV` when the battery slot is the adapter); SLOW every 30 s (plus `ATIGN`).
/// - `0101` every 30 s; `03`, `07` and Mode `0A` every 60 s; code history (DIAG-tier readings) and the Mode 06
///   misfire MIDs every 5 min; ONCE-tier readings once.
/// - Packing (`010C0D1104`, ≤ 6 PIDs) in FAST and MEDIUM when `multiPidEnabled`; switched off on the first malformed reply.
/// - Below 4 replies/s over a 30 s window, FAST shrinks to RPM + speed.
public struct PollScheduler: Sendable {
    public static let maxPacked = 6
    public static let mediumIntervalMs: Int64 = 2_000
    public static let slowIntervalMs: Int64 = 30_000
    public static let readinessIntervalMs: Int64 = 30_000
    public static let codesIntervalMs: Int64 = 60_000
    public static let diagIntervalMs: Int64 = 5 * 60_000
    public static let rateWindowMs: Int64 = 30_000
    public static let minRateHz = 4.0

    public private(set) var supportedPids: Set<UInt8>
    public private(set) var isCan: Bool
    public private(set) var hintEnabled: Bool
    public private(set) var multiPidEnabled = false
    /// True while FAST is reduced to RPM + speed because the adapter is slow.
    public private(set) var reducedFast = false
    /// Successful replies per second over the last full window; nil until measured.
    public private(set) var measuredRateHz: Double?
    /// Poll the adapter voltage (`ATRV`) in MEDIUM: the battery slot's source when the car has no `0142`.
    public var pollAdapterVoltage = false
    /// Poll `ATIGN` in SLOW (the adapter reports ignition).
    public var pollIgnition = false

    private let registry: ReadingRegistry
    private let fastDefs: [ReadingDef]
    private let mediumDefs: [ReadingDef]
    private let slowDefs: [ReadingDef]

    private struct DiagItem: Sendable {
        let command: String
        /// Nil = once per connection.
        let intervalMs: Int64?
        var lastRunMs: Int64?
    }
    private var diagItems: [DiagItem] = []

    private var noDataCounts: [String: Int] = [:]
    private var droppedPids: Set<String> = []
    private var lastMediumTime: Int64
    private var lastSlowTime: Int64

    private var windowStartMs: Int64?
    private var windowReplies = 0

    public init(
        supportedPids: Set<UInt8>,
        isCan: Bool,
        hintEnabled: Bool = false,
        initialFullCycle: Bool = false,
        registry: ReadingRegistry = .shared
    ) {
        self.supportedPids = supportedPids
        self.isCan = isCan
        self.hintEnabled = hintEnabled
        self.registry = registry

        func supported(_ tier: PollTier) -> [ReadingDef] {
            registry.readings.filter { def in
                def.tier == tier && def.mode == "01" && UInt8(def.pid, radix: 16).map(supportedPids.contains) == true
            }
        }
        fastDefs = supported(.fast)
        mediumDefs = supported(.medium)
        slowDefs = supported(.slow)

        // With an initial full cycle every tier is due at once; otherwise each waits one interval.
        let start: Int64? = initialFullCycle ? nil : 0
        lastMediumTime = initialFullCycle ? -Self.mediumIntervalMs : 0
        lastSlowTime = initialFullCycle ? -Self.slowIntervalMs : 0
        diagItems = [
            DiagItem(command: "0101", intervalMs: Self.readinessIntervalMs, lastRunMs: start),
            DiagItem(command: "03", intervalMs: Self.codesIntervalMs, lastRunMs: start),
            DiagItem(command: "07", intervalMs: Self.codesIntervalMs, lastRunMs: start),
            DiagItem(command: "0A", intervalMs: Self.codesIntervalMs, lastRunMs: start)
        ]
        diagItems += supported(.diag).map { DiagItem(command: $0.command, intervalMs: Self.diagIntervalMs, lastRunMs: start) }
        diagItems += supported(.once).map { DiagItem(command: $0.command, intervalMs: nil, lastRunMs: nil) }
    }

    public mutating func enableHint(_ enable: Bool) {
        hintEnabled = enable
    }

    public mutating func enablePacking() {
        multiPidEnabled = true
    }

    public mutating func disablePacking() {
        multiPidEnabled = false
    }

    /// Adds the Mode 06 misfire requests (MID A1 + one per cylinder), read every 5 min (first read at once).
    public mutating func setMisfireMids(_ mids: [String]) {
        diagItems.removeAll { $0.command.hasPrefix("06") }
        diagItems += mids.map { DiagItem(command: "06" + $0.uppercased(), intervalMs: Self.diagIntervalMs, lastRunMs: nil) }
    }

    public func isDropped(_ command: String) -> Bool {
        droppedPids.contains(Self.baseCommand(command))
    }

    public mutating func nextBatch(elapsedMs: Int64) -> [String] {
        var batch: [String] = []

        let fast = reducedFast ? fastDefs.filter { $0.id == "rpm" || $0.id == "speed" } : fastDefs
        batch += pack(available(fast))

        if elapsedMs - lastMediumTime >= Self.mediumIntervalMs {
            lastMediumTime = elapsedMs
            batch += pack(available(mediumDefs))
            if pollAdapterVoltage && !isDropped("ATRV") { batch.append("ATRV") }
        }

        if elapsedMs - lastSlowTime >= Self.slowIntervalMs {
            lastSlowTime = elapsedMs
            batch += available(slowDefs).map(formatCommand)
            if pollIgnition { batch.append("ATIGN") }
        }

        for i in diagItems.indices {
            let item = diagItems[i]
            let due: Bool
            if let last = item.lastRunMs {
                due = item.intervalMs.map { elapsedMs - last >= $0 } ?? false
            } else {
                due = true
            }
            guard due else { continue }
            diagItems[i].lastRunMs = elapsedMs
            if !isDropped(item.command) { batch.append(formatCommand(item.command)) }
        }
        return batch
    }

    private func available(_ defs: [ReadingDef]) -> [String] {
        defs.map(\.command).filter { !droppedPids.contains($0) }
    }

    private func pack(_ commands: [String]) -> [String] {
        guard multiPidEnabled, commands.count >= 2 else { return commands.map(formatCommand) }
        return stride(from: 0, to: commands.count, by: Self.maxPacked).map { start in
            let chunk = commands[start..<min(start + Self.maxPacked, commands.count)]
            return chunk.count == 1 ? formatCommand(chunk[chunk.startIndex]) : "01" + chunk.map { String($0.dropFirst(2)) }.joined()
        }
    }

    /// Response-count hint only on single Mode 01 data PIDs on CAN (AutopalCore/AGENTS.md), never on ranges,
    /// `0101` or packed requests.
    private func formatCommand(_ command: String) -> String {
        guard isCan, hintEnabled, Self.isHintEligible(command) else { return command }
        return command + "1"
    }

    static func isHintEligible(_ command: String) -> Bool {
        guard command.count == 4, command.hasPrefix("01") else { return false }
        return !["00", "20", "40", "60", "01"].contains(String(command.suffix(2)))
    }

    public mutating func recordResult(command: String, reply: ElmReply) {
        let base = Self.baseCommand(command)
        if reply == .noData {
            let count = (noDataCounts[base] ?? 0) + 1
            noDataCounts[base] = count
            if count >= 3 {
                droppedPids.insert(base)
            }
        } else if case .ok = reply {
            noDataCounts[base] = 0
        }
    }

    /// Feeds the rate measurement: `answered` = the reply carried data (not a timeout, `?` or `NO DATA`).
    /// `nowMs` comes from the injected clock.
    public mutating func recordReply(answered: Bool, nowMs: Int64) {
        let start = windowStartMs ?? nowMs
        if windowStartMs == nil { windowStartMs = nowMs }
        if answered { windowReplies += 1 }
        let elapsed = nowMs - start
        guard elapsed >= Self.rateWindowMs else { return }
        let rate = Double(windowReplies) * 1000.0 / Double(elapsed)
        measuredRateHz = rate
        reducedFast = rate < Self.minRateHz
        windowStartMs = nowMs
        windowReplies = 0
    }

    /// `010C1` → `010C`; other commands unchanged.
    public static func baseCommand(_ command: String) -> String {
        let c = command.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if c.count == 5, c.hasPrefix("01"), c.hasSuffix("1"), isHintEligible(String(c.dropLast())) {
            return String(c.dropLast())
        }
        return c
    }
}
