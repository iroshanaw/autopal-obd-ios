import Foundation

/// One adapter session: init, discovery, then polling (ARCHITECTURE-iOS §5, CAPABILITY-MODEL §2).
///
/// Init order is fixed and checked strictly by the fixtures (AutopalCore/AGENTS.md):
/// `ATZ ATE0 ATL0 ATS0 ATH0 ATAT1 ATSP0 ATRV 0100 ATDPN [0120 0140 … while bit set] 0902 0101 03 07`.
/// Every other discovery step runs after LIVE, between poll cycles, so it never delays the first reading:
/// `ATIGN`, `ATH1 0100 ATH0`, `010C0D` (CAN), `0900`→`0904`/`090A`, Mode 06 bitmaps (CAN), Mode 02 bitmaps
/// and frame 0 for stored codes. Same order as Android `ObdClient.kt` (the shared fixtures depend on it).
public actor ObdClient {
    public private(set) var snapshot: VehicleSnapshot
    public let session: ElmSession
    public let trafficLog: TrafficLog
    public let clock: any Clock<Duration>
    public let profile: VehicleProfile
    public let registry: ReadingRegistry

    /// After-LIVE discovery steps, run in this order (CAPABILITY-MODEL §2.1).
    enum BackgroundStep: Sendable, CaseIterable {
        case ignition, responders, multiPid, identity, monitors, freezeFrame
    }
    /// Background steps run after each poll cycle; two per gap keeps each gap short.
    static let backgroundStepsPerCycle = 2

    private var pollScheduler: PollScheduler?
    private var alertEngine: AlertEngine
    private var elapsedMs: Int64 = 0
    private var background: [BackgroundStep] = []
    /// Mode 06 records seen this connection, by MID; misfire counters are rebuilt from them.
    private var mode06Records: [Int: [Mode06Record]] = [:]
    /// True while polling is paused because `ATIGN` reported OFF.
    private var pausedForIgnition = false
    private let nowMs: @Sendable () -> Int64

    public init(
        transport: any ObdTransport,
        clock: any Clock<Duration>,
        profile: VehicleProfile = .petrol6500,
        adapter: String = "ELM327",
        transportType: String = "BLE",
        device: String = "IOS-VLINK",
        appVersion: String = "0.1.0",
        registry: ReadingRegistry = .shared,
        enhancedProfiles: Bool = false
    ) {
        self.clock = clock
        self.profile = profile
        self.registry = registry
        self.snapshot = VehicleSnapshot(phase: .disconnected)
        let log = TrafficLog(
            adapter: adapter,
            transport: transportType,
            device: device,
            appVersion: appVersion,
            clock: clock
        )
        self.trafficLog = log
        self.session = ElmSession(transport: transport, clock: clock, trafficLog: log, enhancedProfiles: enhancedProfiles)
        self.alertEngine = AlertEngine(profile: profile)
        self.nowMs = Self.millisecondProvider(clock)
    }

    /// Milliseconds since creation on the injected clock (used for the reply-rate window).
    private static func millisecondProvider<C: Clock>(_ clock: C) -> @Sendable () -> Int64 where C.Duration == Duration {
        let start = clock.now
        return {
            let d = start.duration(to: clock.now).components
            return d.seconds * 1000 + d.attoseconds / 1_000_000_000_000_000
        }
    }

    public var currentSnapshot: VehicleSnapshot {
        snapshot
    }

    public func trafficLogExport(isoDate: String = "2026-10-29T12:00:00Z") async -> String {
        await trafficLog.export(isoDate: isoDate)
    }

    private func sendCommand(_ command: String) async -> ElmReply {
        do {
            return try await session.send(command)
        } catch {
            return .error(.other("transport error"))
        }
    }

    private func updateCaps(_ change: (inout VehicleCapabilities) -> Void) {
        var caps = snapshot.capabilities ?? VehicleCapabilities()
        change(&caps)
        snapshot.capabilities = caps
    }

    // MARK: - Init and discovery before LIVE

    /// Runs the connection and discovery sequence.
    public func start() async {
        snapshot.phase = .initializing

        // 1. ATZ
        let atzReply = await sendCommand("ATZ")
        if case .ok(let lines) = atzReply {
            for line in lines where line.contains("ELM327") {
                snapshot.adapterVersion = line.trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }

        // 2. ATE0
        _ = await sendCommand("ATE0")

        // 3. Optional setup commands (a "?" reply is tolerated)
        _ = await sendCommand("ATL0")
        _ = await sendCommand("ATS0")
        _ = await sendCommand("ATH0")
        _ = await sendCommand("ATAT1")
        _ = await sendCommand("ATSP0")

        // 4. ATRV
        var adapterVolts: Double?
        if case .ok(let lines) = await sendCommand("ATRV") {
            adapterVolts = PidCatalog.decodeAdapterVoltage(lines: lines)
            if let adapterVolts { snapshot.setValue(adapterVoltageId, adapterVolts) }
        }
        let version = snapshot.adapterVersion
        updateCaps {
            $0.adapter.version = version
            $0.adapter.supportsRV = adapterVolts != nil
        }

        snapshot.phase = .discovering

        // 5. Query 0100
        let reply0100 = await sendCommand("0100")
        guard case .ok(let lines0100) = reply0100 else {
            snapshot.phase = .noEcu
            return
        }

        let supported01_20 = SupportedPids.parseReplyLines(lines0100, range: 0x00)
        guard !supported01_20.isEmpty else {
            snapshot.phase = .noEcu
            return
        }

        var supported = supported01_20

        // 6. ATDPN
        var isCan = false
        var protocolId = ""
        if case .ok(let linesAtdpn) = await sendCommand("ATDPN"), let line = linesAtdpn.first {
            protocolId = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let stripped = protocolId.uppercased().drop(while: { $0 == "A" })
            if let first = stripped.first {
                isCan = ["6", "7", "8", "9", "A", "B"].contains(String(first))
            }
        }
        snapshot.protocolId = protocolId
        snapshot.isCan = isCan
        snapshot.hintEnabled = isCan

        // 7. Ranges 0120, 0140, … while bit 32 is set
        var range: UInt8 = 0x00
        while SupportedPids.isNextRangeSupported(range: range, pids: supported), range < 0xC0 {
            range += 0x20
            guard case .ok(let lines) = await sendCommand(String(format: "01%02X", range)) else { break }
            supported.formUnion(SupportedPids.parseReplyLines(lines, range: range))
        }
        snapshot.supportedPids = supported
        // Range PIDs (20, 40, …) are bitmaps, not readings.
        let mode01 = Set(supported.filter { $0 % 0x20 != 0 }.map { String(format: "%02X", $0) })

        // 8. 0902 (VIN); an all-FF or invalid VIN counts as absent
        if case .ok(let vinLines) = await sendCommand("0902") {
            let vin = Vin.decode(lines: vinLines, isCan: isCan)
            snapshot.vin = Fingerprint.isValidVin(vin) ? vin : nil
        } else {
            snapshot.vin = nil
        }

        // 9. 0101 (Readiness & MIL)
        if case .ok(let l0101) = await sendCommand("0101"), let firstLine = l0101.first {
            snapshot.readiness = Readiness.decode(reply: firstLine)
        }

        // 10. 03 (Stored DTCs)
        if case .ok(let l03) = await sendCommand("03") {
            snapshot.storedDtcs = Dtc.decode(lines: l03, isCan: isCan)
        }

        // 11. 07 (Pending DTCs)
        if case .ok(let l07) = await sendCommand("07") {
            snapshot.pendingDtcs = Dtc.decode(lines: l07, isCan: isCan)
        }

        // Slots are fixed for the whole connection (CAPABILITY-MODEL §4)
        let slots = SlotResolver.resolve(mode01: mode01, registry: registry)
        let vin = snapshot.vin
        updateCaps {
            $0.protocol = protocolId
            $0.isCan = isCan
            $0.mode01 = mode01
            $0.identity.vin = vin
        }
        snapshot.slots = slots
        snapshot.notReported = SlotResolver.notReported(mode01: mode01, registry: registry)
        refreshCodeHistory()

        snapshot.phase = .live

        var scheduler = PollScheduler(supportedPids: supported, isCan: isCan, hintEnabled: isCan,
                                      initialFullCycle: true, registry: registry)
        scheduler.pollAdapterVoltage = slots.first { $0.kind == .battery }?.readingId == adapterVoltageId &&
            snapshot.capabilities?.adapter.supportsRV == true
        self.pollScheduler = scheduler
        mode06Records = [:]
        background = BackgroundStep.allCases.filter { step in
            switch step {
            case .multiPid: return isCan && mode01.contains("0C") && mode01.contains("0D")
            case .monitors: return isCan
            default: return true
            }
        }
        evaluateAlerts()
    }

    // MARK: - Polling

    /// Runs a single poll cycle across scheduled PIDs, then the next after-LIVE discovery steps.
    public func stepPollCycle() async {
        if pausedForIgnition {
            await checkIgnitionResumed()
            return
        }
        guard snapshot.phase == .live, var scheduler = pollScheduler else {
            return
        }

        let batch = scheduler.nextBatch(elapsedMs: elapsedMs)
        for command in batch {
            var actualCmd = command
            if !snapshot.hintEnabled && PollScheduler.baseCommand(actualCmd) != actualCmd {
                actualCmd = PollScheduler.baseCommand(actualCmd)
            }

            var reply = await sendCommand(actualCmd)

            // Quirks: if the response-count hint was rejected with "?", disable it and resend the same PID without it
            let base = PollScheduler.baseCommand(actualCmd)
            if case .unknown = reply, snapshot.isCan, snapshot.hintEnabled, base != actualCmd {
                snapshot.hintEnabled = false
                scheduler.enableHint(false)
                reply = await sendCommand(base)
                actualCmd = base
            } else if case .error(let kind) = reply, kind == .stopped {
                // Quirks: if reply was STOPPED, retry once after 100 ms
                try? await clock.sleep(for: .milliseconds(100))
                reply = await sendCommand(actualCmd)
            }

            await handleCommandReply(command: actualCmd, reply: reply, scheduler: &scheduler)
            scheduler.recordResult(command: actualCmd, reply: reply)
            scheduler.recordReply(answered: Self.hasData(reply), nowMs: nowMs())
            if let rate = scheduler.measuredRateHz, snapshot.capabilities?.adapter.measuredRateHz != rate {
                updateCaps { $0.adapter.measuredRateHz = rate }
            }
            if snapshot.ignitionOn == false { break }
        }

        // After-LIVE discovery, between poll cycles
        var stepsRun = 0
        while stepsRun < Self.backgroundStepsPerCycle, snapshot.ignitionOn != false, !background.isEmpty {
            let step = background.removeFirst()
            await runBackground(step, scheduler: &scheduler)
            stepsRun += 1
        }
        if background.isEmpty, snapshot.capabilities?.discoveryComplete != true {
            finishDiscovery()
        }

        self.pollScheduler = scheduler
        elapsedMs += 2000

        // ATIGN = OFF: NO_ECU at once and stop polling, without waiting for timeouts (CAPABILITY-MODEL §5)
        if snapshot.ignitionOn == false {
            snapshot.phase = .noEcu
            pausedForIgnition = true
            return
        }
        evaluateAlerts()
    }

    /// While paused for ignition: ask `ATIGN` (and `ATRV` for the battery at rest); resume LIVE on ON.
    private func checkIgnitionResumed() async {
        if case .ok(let lines) = await sendCommand("ATIGN"), let on = Self.parseIgnition(lines) {
            snapshot.ignitionOn = on
        }
        if case .ok(let lines) = await sendCommand("ATRV"), let v = PidCatalog.decodeAdapterVoltage(lines: lines) {
            snapshot.setValue(adapterVoltageId, v)
        }
        if snapshot.ignitionOn == true {
            pausedForIgnition = false
            snapshot.phase = .live
        }
    }

    /// Runs N complete poll cycles.
    public func runCycles(count: Int) async {
        await start()
        for _ in 0..<count {
            await stepPollCycle()
        }
    }

    // MARK: - Replies

    private static func hasData(_ reply: ElmReply) -> Bool {
        if case .ok(let lines) = reply { return !lines.isEmpty }
        return false
    }

    private static func parseIgnition(_ lines: [String]) -> Bool? {
        switch lines.last?.trimmingCharacters(in: .whitespaces).uppercased() {
        case "ON": return true
        case "OFF": return false
        default: return nil
        }
    }

    /// Decodes one Mode 01 PID; an implausible value is logged and shown as "—" (removed), never as a number.
    private func applyReading(_ def: ReadingDef, _ data: [UInt8]) async {
        guard let raw = registry.decodeRaw(def, data) else { return }
        if registry.isPlausible(def, raw) {
            snapshot.setValue(def.id, raw)
        } else {
            await trafficLog.logInfo("IMPLAUSIBLE \(def.id)=\(raw)")
            snapshot.clearValue(def.id)
        }
        if def.tier == .diag { refreshCodeHistory() }
    }

    private func refreshCodeHistory() {
        snapshot.codeHistory = CodeHistory.from(values: snapshot.values, readiness: snapshot.readiness,
                                                permanentDtcs: snapshot.permanentDtcs)
    }

    private func handleCommandReply(command: String, reply: ElmReply, scheduler: inout PollScheduler) async {
        let base = PollScheduler.baseCommand(command)

        // Mode 0A: NO DATA means "none" (as for 07 on older protocols); "?" or a timeout leaves it unknown.
        if base == "0A" {
            if reply == .noData {
                snapshot.permanentDtcs = []
                refreshCodeHistory()
            } else if case .ok(let lines) = reply {
                snapshot.permanentDtcs = Dtc.decode(lines: lines, isCan: snapshot.isCan)
                refreshCodeHistory()
            }
            return
        }

        guard case .ok(let lines) = reply else { return }

        if base == "0101" {
            if let first = lines.first, let r = Readiness.decode(reply: first) {
                snapshot.readiness = r
                refreshCodeHistory()
            }
        } else if base == "03" {
            snapshot.storedDtcs = Dtc.decode(lines: lines, isCan: snapshot.isCan)
        } else if base == "07" {
            snapshot.pendingDtcs = Dtc.decode(lines: lines, isCan: snapshot.isCan)
        } else if base == "ATRV" {
            if let v = PidCatalog.decodeAdapterVoltage(lines: lines) { snapshot.setValue(adapterVoltageId, v) }
        } else if base == "ATIGN" {
            if let on = Self.parseIgnition(lines) { snapshot.ignitionOn = on }
        } else if base.hasPrefix("06") {
            let records = Mode06.parse(lines: lines)
            if let mid = Int(base.dropFirst(2), radix: 16), !records.isEmpty {
                mode06Records[mid] = records
                if let n = snapshot.capabilities?.cylinders {
                    snapshot.misfire = Mode06.misfire(records: mode06Records.values.flatMap { $0 }, cylinders: n)
                }
            }
        } else if Discovery.isPackedRequest(base) {
            // Packed request: one reply carries several PIDs
            if let values = Discovery.parseMultiPid(lines: lines, registry: registry) {
                await applyPacked(values)
            } else if Self.hasData(reply) {
                await trafficLog.logInfo("MULTI-PID OFF after malformed reply to \(base)")
                scheduler.disablePacking()
            }
        } else if base.hasPrefix("01"), let def = registry.byCommand(base), let pid = UInt8(def.pid, radix: 16) {
            // Tolerate clone firmware / legacy-fixture quirk where 0107 returns 4106
            let msg = ObdMessages.withPrefix(lines, [0x41, pid]).first
                ?? (pid == 0x07 ? ObdMessages.withPrefix(lines, [0x41, 0x06]).first : nil)
            if let msg {
                await applyReading(def, Array(msg.dropFirst(2)))
            }
        }
    }

    private func applyPacked(_ values: [String: [UInt8]]) async {
        for (pid, data) in values.sorted(by: { $0.key < $1.key }) {
            if let def = registry.byMode01Pid(pid) { await applyReading(def, data) }
        }
    }

    // MARK: - Discovery after LIVE

    private func runBackground(_ step: BackgroundStep, scheduler: inout PollScheduler) async {
        let isCan = snapshot.isCan
        switch step {
        case .ignition:
            if case .ok(let lines) = await sendCommand("ATIGN"), let on = Self.parseIgnition(lines) {
                updateCaps { $0.adapter.supportsIGN = true }
                snapshot.ignitionOn = on
                scheduler.pollIgnition = true
            }

        case .responders:
            // Headers on for one request, always switched off again
            if case .ok = await sendCommand("ATH1") {
                var ids: [String] = []
                if case .ok(let lines) = await sendCommand("0100") {
                    ids = Discovery.responderIds(lines: lines, isCan: isCan)
                }
                _ = await sendCommand("ATH0")
                updateCaps {
                    $0.ecuCount = ids.count
                    $0.responderIds = ids
                }
            }

        case .multiPid:
            if case .ok(let lines) = await sendCommand("010C0D"),
               Discovery.multiPidAnswered(pids: ["0C", "0D"], lines: lines, registry: registry) {
                updateCaps { $0.adapter.supportsMultiPid = true }
                scheduler.enablePacking()
                if let values = Discovery.parseMultiPid(lines: lines, registry: registry) {
                    await applyPacked(values)
                }
            }

        case .identity:
            // Mode 09 bitmap, calibration IDs, ECU name (VIN was read during init)
            var mode09: Set<String> = []
            if case .ok(let lines) = await sendCommand("0900") {
                mode09 = Discovery.parseBitmap(mode: 0x09, base: 0x00, lines: lines)?.ids ?? []
            }
            var calIds: [String] = []
            if mode09.contains("04"), case .ok(let lines) = await sendCommand("0904") {
                calIds = VehicleIdentityDecoder.calibrationIds(lines: lines)
            }
            var ecuName: String?
            if mode09.contains("0A"), case .ok(let lines) = await sendCommand("090A") {
                ecuName = VehicleIdentityDecoder.ecuName(lines: lines)
            }
            updateCaps {
                $0.mode09 = mode09
                $0.identity.calibrationIds = calIds
                $0.identity.ecuName = ecuName
            }

        case .monitors:
            // Mode 06 bitmaps → cylinders → misfire MIDs (CAN record format only)
            let mids = await readBitmaps(mode: 0x06, bases: Discovery.bitmapBases) { String(format: "06%02X", $0) }
            let cylinders = Discovery.cylinders(mode06: mids)
            updateCaps {
                $0.mode06 = mids
                $0.cylinders = cylinders
            }
            if cylinders != nil {
                scheduler.setMisfireMids((["A1"] + Discovery.cylinderMids).filter { mids.contains($0) })
            }

        case .freezeFrame:
            // Mode 02 bitmaps, then frame 0 when a code is stored
            let mode02 = await readBitmaps(mode: 0x02, bases: Array(Discovery.bitmapBases.prefix(4))) {
                String(format: "02%02X00", $0)
            }
            updateCaps { $0.mode02 = mode02 }
            guard !snapshot.storedDtcs.isEmpty, mode02.contains("02"),
                  case .ok(let dtcLines) = await sendCommand(FreezeFrameDecoder.request(pid: "02")),
                  let dtc = FreezeFrameDecoder.parseDtc(lines: dtcLines) else { return }
            var values: [String: Double] = [:]
            for id in FreezeFrameDecoder.shown {
                guard let def = registry.byId(id), mode02.contains(def.pid),
                      case .ok(let lines) = await sendCommand(FreezeFrameDecoder.request(pid: def.pid)) else { continue }
                if let v = FreezeFrameDecoder.parseValue(def, lines: lines, registry: registry) { values[id] = v }
            }
            snapshot.freezeFrames = [FreezeFrame(dtc: dtc, values: values)]
        }
    }

    /// Reads `<mode><base>` bitmaps while bit 32 says the next range exists.
    private func readBitmaps(mode: Int, bases: [Int], request: (Int) -> String) async -> Set<String> {
        var ids = Set<String>()
        for b in bases {
            guard case .ok(let lines) = await sendCommand(request(b)),
                  let parsed = Discovery.parseBitmap(mode: mode, base: b, lines: lines) else { break }
            ids.formUnion(parsed.ids)
            if !parsed.hasNext { break }
        }
        return ids
    }

    private func finishDiscovery() {
        updateCaps { c in
            c.fingerprint = Fingerprint.of(vin: c.identity.vin, protocol: c.protocol, responderIds: c.responderIds,
                                           mode01: c.mode01, calibrationIds: c.identity.calibrationIds)
            c.discoveryComplete = true
        }
    }

    // MARK: - Alerts

    private func evaluateAlerts() {
        let fuelSourceActive = snapshot.slots.first { $0.kind == .fuel }?.isFuelSource ?? false
        let input = AlertInput(
            timestampMs: elapsedMs,
            rpm: snapshot.readings["RPM"],
            speed: snapshot.readings["SPEED"],
            coolant: snapshot.readings["COOLANT_TEMP"],
            voltage: snapshot.readings["CONTROL_MODULE_VOLTAGE"] ?? snapshot.readings["ADAPTER_VOLTAGE"],
            fuel: snapshot.readings["FUEL_LEVEL"],
            stft: snapshot.readings["SHORT_FUEL_TRIM_B1"],
            ltft: snapshot.readings["LONG_FUEL_TRIM_B1"],
            dtcsStored: snapshot.storedDtcs,
            dtcsPending: snapshot.pendingDtcs,
            fuelSourceActive: fuelSourceActive
        )

        let result = alertEngine.evaluate(input: input)
        snapshot.activeAlerts = result.active
        snapshot.timestampMs = elapsedMs
    }
}
