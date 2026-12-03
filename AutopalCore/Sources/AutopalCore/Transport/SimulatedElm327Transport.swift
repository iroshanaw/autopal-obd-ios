import Foundation

/// An in-memory ELM327 transport that simulates realistic vehicle behavior across multiple scenarios.
/// Powers Demo mode, SwiftUI previews, CarPlay Simulator work, and unit tests.
public final class SimulatedElm327Transport: ObdTransport, @unchecked Sendable {
    public enum Scenario: String, Sendable, CaseIterable {
        case normal
        case ignitionOff
        case overheat
        case chargingFault
        case vacuumLeak
        case misfire
        case dropout
        /// A car like the 3 Dec 2026 test car: no fuel level, no MAF, no VIN (all FF), 3 cylinders.
        case noFuelLevelNoVin
        /// Fault codes were cleared 40 km ago: few warm-ups, monitors still incomplete.
        case codesCleared
    }

    public let label: String = "SimulatedElm327"

    private let lock = NSLock()
    private var _scenario: Scenario
    private let clock: (any Clock<Duration>)?

    private let stream: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation

    private let linkStream: AsyncStream<LinkState>
    private let linkContinuation: AsyncStream<LinkState>.Continuation

    private var tickCount: Int = 0
    private var headersOn = false
    private var isConnected: Bool = false
    private var isClosed: Bool = false

    public init(scenario: Scenario = .normal, clock: (any Clock<Duration>)? = nil) {
        self._scenario = scenario
        self.clock = clock

        var inCont: AsyncStream<Data>.Continuation!
        self.stream = AsyncStream { cont in inCont = cont }
        self.continuation = inCont

        var lCont: AsyncStream<LinkState>.Continuation!
        self.linkStream = AsyncStream { cont in lCont = cont }
        self.linkContinuation = lCont
    }

    public var scenario: Scenario {
        lock.withLock { _scenario }
    }

    public func setScenario(_ newScenario: Scenario) {
        lock.withLock {
            _scenario = newScenario
            tickCount = 0
        }
    }

    public var incoming: AsyncStream<Data> {
        stream
    }

    public var linkState: AsyncStream<LinkState> {
        linkStream
    }

    public func connect() async throws {
        lock.withLock {
            isConnected = true
            tickCount = 0
        }
        linkContinuation.yield(.connected)
    }

    public func close() async {
        lock.withLock {
            isConnected = false
            isClosed = true
        }
        linkContinuation.yield(.disconnected)
        linkContinuation.finish()
        continuation.finish()
    }

    public func write(_ bytes: Data) async throws {
        guard let rawStr = String(data: bytes, encoding: .utf8) else {
            return
        }

        let cmd = rawStr.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = cmd.uppercased().replacingOccurrences(of: " ", with: "")

        let (reply, shouldDisconnect) = lock.withLock {
            generateReply(for: normalized)
        }

        if shouldDisconnect {
            linkContinuation.yield(.disconnected)
            continuation.yield(Data("STOPPED\r\r>".utf8))
            return
        }

        if let reply {
            let formatted = reply + "\r\r>"
            continuation.yield(Data(formatted.utf8))
        }
    }

    // MARK: - Reply Generation (Called within lock)

    private func generateReply(for cmd: String) -> (reply: String?, disconnect: Bool) {
        // Mode 01 PID with optional CAN hint '1' (e.g. 010C1 -> 010C)
        var cleanCmd = cmd
        if cleanCmd.count == 5 && cleanCmd.hasPrefix("01") && cleanCmd.hasSuffix("1") {
            cleanCmd = String(cleanCmd.prefix(4))
        }

        // Advance simulation tick on primary RPM poll (single 010C or packed FAST request carrying 0C)
        if Self.pollsRpm(cleanCmd) {
            tickCount += 1
        }

        // Dropout scenario: disconnect after 3 cycles
        if _scenario == .dropout && tickCount >= 3 {
            return (nil, true)
        }

        // AT commands
        if cleanCmd == "ATZ" {
            return ("ELM327 v1.5", false)
        }
        if cleanCmd.hasPrefix("AT") {
            return (handleAtCommand(cleanCmd), false)
        }

        // Mode 01 Supported PIDs discovery
        let noFuel = _scenario == .noFuelLevelNoVin
        if cleanCmd == "0100" {
            if _scenario == .ignitionOff {
                return ("UNABLE TO CONNECT", false)
            }
            let bitmap = noFuel ? "BE3EA813" : "BE3FA813"
            // With headers on (ATH1) the engine answers as 7E8 with the CAN length byte
            return (headersOn ? "7E8064100" + bitmap : "4100" + bitmap, false)
        }
        if cleanCmd == "0120" {
            return (noFuel ? "41209005B015" : "41209007B015", false)
        }
        if cleanCmd == "0140" {
            return (noFuel ? "41405ADC8000" : "4140FED08000", false)
        }
        if cleanCmd == "0160" {
            return ("NO DATA", false)
        }

        // Mode 09: VIN
        if cleanCmd == "0902" {
            if _scenario == .ignitionOff {
                return ("NO DATA", false)
            }
            if noFuel {
                // VIN not programmed: 17 x FF (counts as absent)
                return (Self.multiFrame([0x49, 0x02, 0x01] + [UInt8](repeating: 0xFF, count: 17)), false)
            }
            // Multi-frame CAN format for 1HGCM82633A004352
            return ("014\r0:490201314847\r1:434D3832363333\r2:41303034333532", false)
        }

        // Mode 01: Readiness
        if cleanCmd == "0101" {
            if _scenario == .ignitionOff {
                return ("NO DATA", false)
            }
            if _scenario == .misfire {
                // MIL on, 1 DTC, spark engine, misfire monitor active/incomplete
                return ("41018107E501", false)
            }
            if _scenario == .codesCleared {
                // MIL off, 0 DTCs; catalyst, O2 sensor and O2 heater still incomplete
                return ("41010007E161", false)
            }
            // MIL off, 0 DTCs, spark engine, all complete
            return ("41010007E500", false)
        }

        // Mode 03: Stored DTCs
        if cleanCmd == "03" {
            if _scenario == .ignitionOff {
                return ("NO DATA", false)
            }
            if _scenario == .misfire {
                return ("43010300", false) // P0300
            }
            return ("4300", false)
        }

        // Mode 07: Pending DTCs
        if cleanCmd == "07" {
            if _scenario == .ignitionOff {
                return ("NO DATA", false)
            }
            return ("4700", false)
        }

        // In ignitionOff, any subsequent OBD poll fails
        if _scenario == .ignitionOff {
            return ("UNABLE TO CONNECT", false)
        }

        // Mode 0A: permanent codes
        if cleanCmd == "0A" {
            return ("4A00", false)
        }
        if cleanCmd.hasPrefix("09") {
            return (handleMode09(cleanCmd), false)
        }
        if cleanCmd.hasPrefix("06") {
            return (handleMode06(cleanCmd), false)
        }
        if cleanCmd.hasPrefix("02") {
            return (handleMode02(cleanCmd), false)
        }
        // Packed Mode 01 request (010C0D1104): one reply carrying every PID
        if cleanCmd.hasPrefix("01"), cleanCmd.count > 5, cleanCmd.count % 2 == 0 {
            return (handlePacked(cleanCmd), false)
        }

        // Mode 01 Telemetry PIDs
        let reply = handleMode01Pid(cleanCmd)
        return (reply, false)
    }

    private static func pollsRpm(_ cmd: String) -> Bool {
        if cmd == "010C" { return true }
        guard Discovery.isPackedRequest(cmd), cmd != "010C0D" else { return false }
        let hex = cmd.dropFirst(2)
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            if hex[idx..<next] == "0C" { return true }
            idx = next
        }
        return false
    }

    private func handleAtCommand(_ cmd: String) -> String {
        switch cmd {
        case "ATH1":
            headersOn = true
            return "OK"
        case "ATH0":
            headersOn = false
            return "OK"
        case "ATIGN":
            return _scenario == .ignitionOff ? "OFF" : "ON"
        case "ATE0", "ATE1", "ATL0", "ATL1", "ATS0", "ATS1", "ATAT1", "ATAT0", "ATAT2":
            return "OK"
        case "ATSP0", "ATSP6", "ATSP7", "ATSP8":
            return "OK"
        case "ATDPN":
            return "A6" // ISO 15765-4 CAN 11/500
        case "ATRV":
            return formatAdapterVoltage()
        default:
            return "OK"
        }
    }

    private func formatAdapterVoltage() -> String {
        switch _scenario {
        case .ignitionOff:
            return "12.4V"
        case .chargingFault:
            return "11.6V"
        default:
            return "14.1V"
        }
    }

    private func handleMode01Pid(_ pid: String) -> String {
        let t = Double(tickCount)

        switch pid {
        case "010C": // RPM
            return encodeRpm(computeRpm(t: t))

        case "010D": // Speed
            return encodeSpeed(computeSpeed(t: t))

        case "0105": // Coolant Temp
            return encodeTemp(pid: "05", computeCoolant(t: t))

        case "0111": // Throttle
            let thr = 18.0 + 8.0 * sin(t * 0.2)
            return encodePercentage(pid: "11", thr)

        case "0104": // Engine Load
            let load = 30.0 + 10.0 * sin(t * 0.2)
            return encodePercentage(pid: "04", load)

        case "010F": // Intake Air Temp
            return encodeTemp(pid: "0F", 35.0)

        case "015C": // Engine Oil Temp
            let oil = (_scenario == .overheat) ? 121.0 : 92.0
            return encodeTemp(pid: "5C", oil)

        case "0142": // Control Module Voltage
            let v = computeVoltage(t: t)
            return encodeVoltage(v)

        case "0110": // MAF Air Flow
            let maf = 5.0 + 3.0 * sin(t * 0.2)
            return encodeMaf(maf)

        case "0106": // Short Term Fuel Trim
            let stft = computeStft(t: t)
            return encodeTrim(pid: "06", stft)

        case "0107": // Long Term Fuel Trim
            let ltft = computeLtft(t: t)
            return encodeTrim(pid: "07", ltft)

        case "012F": // Fuel Tank Level
            return encodePercentage(pid: "2F", 65.0)

        case "010A": // Fuel Pressure
            return encodeFuelPressure(300.0)

        case "0146": // Ambient Air Temp
            return encodeTemp(pid: "46", 25.0)

        // Readings added with readings.json (values from the 3 Dec 2026 scan at idle)
        case "010B": return "410B21"        // MAP 33 kPa
        case "010E": return "410E82"        // timing 1 °
        case "011F": return "411F0241"      // run time 577 s
        case "0121": return "41210000"      // distance with MIL on
        case "0130": return _scenario == .codesCleared ? "413003" : "4130FF"     // warm-ups since clear
        case "0131": return _scenario == .codesCleared ? "41310028" : "41311EFE" // km since clear: 40 / 7934
        case "0133": return "41335C"        // barometric 92 kPa
        case "013C": return "413C135D"      // catalyst B1S1 455.7 °C
        case "013E": return "413E0846"      // catalyst B1S2 171.8 °C
        case "0144": return "41448000"      // commanded λ 1.0
        case "0145": return "414500"        // relative throttle
        case "0149": return "414929"        // pedal
        case "014D": return "414D0000"      // time with MIL on
        case "014E": return _scenario == .codesCleared ? "414E003C" : "414E4F80" // minutes since clear
        case "0151": return "415101"        // fuel type: petrol

        default:
            return "NO DATA"
        }
    }

    // MARK: - Scenario-Specific Value Computations

    private func computeRpm(t: Double) -> Double {
        switch _scenario {
        case .normal, .overheat, .chargingFault, .vacuumLeak, .dropout, .noFuelLevelNoVin, .codesCleared:
            // Warm idle: the demo car is parked so the health check can run in every scenario
            return 800.0 + 30.0 * sin(t * 0.25)
        case .misfire:
            // Stumbling idle with roughness
            return 750.0 + 150.0 * sin(t * 0.8)
        case .ignitionOff:
            return 0.0
        }
    }

    /// Parked in every scenario, same as the Android demo (`initialSpeed = 0.0`); the health check refuses to run while moving.
    private func computeSpeed(t: Double) -> Double {
        0.0
    }

    private func computeCoolant(t: Double) -> Double {
        switch _scenario {
        case .overheat:
            return 119.0
        default:
            return 90.0
        }
    }

    private func computeVoltage(t: Double) -> Double {
        switch _scenario {
        case .chargingFault:
            return 11.6
        default:
            return 14.1
        }
    }

    private func computeStft(t: Double) -> Double {
        switch _scenario {
        case .vacuumLeak:
            return 18.0
        default:
            return 0.5 * sin(t * 0.3)
        }
    }

    private func computeLtft(t: Double) -> Double {
        switch _scenario {
        case .vacuumLeak:
            return 10.0
        default:
            return 1.0
        }
    }

    // MARK: - OBD Encoding Helpers

    private func encodeRpm(_ rpm: Double) -> String {
        let raw = min(65535, max(0, Int(rpm * 4.0)))
        let a = (raw >> 8) & 0xFF
        let b = raw & 0xFF
        return String(format: "410C%02X%02X", a, b)
    }

    private func encodeSpeed(_ kmh: Double) -> String {
        let val = min(255, max(0, Int(kmh)))
        return String(format: "410D%02X", val)
    }

    private func encodePercentage(pid: String, _ pct: Double) -> String {
        let val = min(255, max(0, Int(pct * 255.0 / 100.0)))
        return String(format: "41%@%02X", pid, val)
    }

    private func encodeTemp(pid: String, _ c: Double) -> String {
        let val = min(255, max(0, Int(c + 40.0)))
        return String(format: "41%@%02X", pid, val)
    }

    private func encodeVoltage(_ v: Double) -> String {
        let mv = min(65535, max(0, Int(v * 1000.0)))
        let a = (mv >> 8) & 0xFF
        let b = mv & 0xFF
        return String(format: "4142%02X%02X", a, b)
    }

    private func encodeTrim(pid: String, _ pct: Double) -> String {
        let val = min(255, max(0, Int((pct * 1.28) + 128.0)))
        return String(format: "41%@%02X", pid, val)
    }

    private func encodeMaf(_ gs: Double) -> String {
        let raw = min(65535, max(0, Int(gs * 100.0)))
        let a = (raw >> 8) & 0xFF
        let b = raw & 0xFF
        return String(format: "4110%02X%02X", a, b)
    }

    private func encodeFuelPressure(_ kpa: Double) -> String {
        let val = min(255, max(0, Int(kpa / 3.0)))
        return String(format: "410A%02X", val)
    }

    // MARK: - Modes 02, 06, 09 and packed requests

    /// Number of cylinders the simulated car reports through Mode 06.
    private var cylinderCount: Int { _scenario == .noFuelLevelNoVin ? 3 : 4 }

    private func handleMode09(_ cmd: String) -> String {
        switch cmd {
        case "0900":
            return "490054400000" // 02, 04, 06, 0A
        case "0904":
            let calId = Array("OBDLA-DEMO-0001".utf8) + [0]
            return Self.multiFrame([0x49, 0x04, 0x01] + calId)
        case "0906":
            return Self.multiFrame([0x49, 0x06, 0x01, 0x12, 0x34, 0x56, 0x78])
        case "090A":
            var name = Array("ECM".utf8) + [0] + Array("-EngineControl".utf8)
            name += [UInt8](repeating: 0, count: max(0, 20 - name.count))
            return Self.multiFrame([0x49, 0x0A, 0x01] + name)
        default:
            return "NO DATA"
        }
    }

    private func handleMode06(_ cmd: String) -> String {
        guard cmd.count == 4, let mid = UInt8(cmd.suffix(2), radix: 16) else { return "NO DATA" }
        switch mid {
        case 0x00, 0x20, 0x40, 0x60:
            return String(format: "46%02X00000001", mid) // nothing in this range, next range listed
        case 0x80:
            return "468000000001"
        case 0xA0:
            // A1 (all cylinders) plus one MID per cylinder
            let bits = (0...cylinderCount).reduce(UInt32(0)) { $0 | (UInt32(1) << UInt32(31 - $1)) }
            return String(format: "46A0%08X", bits)
        case 0xA1...0xAD where Int(mid) - 0xA1 <= cylinderCount:
            // Misfire scenario: cylinder 2 misfires (10-drive average 12, this drive 30)
            let cylinder = Int(mid) - 0xA1
            let misfiring = _scenario == .misfire && (cylinder == 2 || cylinder == 0)
            let last10 = misfiring ? 12 : 0
            let thisDrive = misfiring ? 30 : 0
            func record(_ tid: UInt8, _ value: Int) -> [UInt8] {
                [mid, tid, 0x24, UInt8(value >> 8), UInt8(value & 0xFF), 0x00, 0x00, 0xFF, 0xFF]
            }
            return Self.multiFrame([0x46] + record(0x0B, last10) + record(0x0C, thisDrive))
        default:
            return "NO DATA"
        }
    }

    private func handleMode02(_ cmd: String) -> String {
        guard cmd.count == 6, cmd.hasSuffix("00") else { return "NO DATA" }
        let pid = String(cmd.dropFirst(2).prefix(2))
        switch pid {
        case "00": return "4200005E180001" // frame 0 lists 02, 04-07, 0C, 0D (+ next range)
        case "20": return "42200000000000"
        case "02": return _scenario == .misfire ? "4202000300" : "4202000000" // code that stored the frame
        default:
            let reply = handleMode01Pid("01" + pid)
            guard reply.hasPrefix("41" + pid) else { return "NO DATA" }
            return "42" + pid + "00" + reply.dropFirst(4)
        }
    }

    private func handlePacked(_ cmd: String) -> String {
        var bytes: [UInt8] = [0x41]
        var i = cmd.index(cmd.startIndex, offsetBy: 2)
        while i < cmd.endIndex {
            let next = cmd.index(i, offsetBy: 2)
            let pid = String(cmd[i..<next])
            let reply = handleMode01Pid("01" + pid)
            if reply.hasPrefix("41" + pid), let data = Hex.decode(String(reply.dropFirst(4))) {
                bytes += [UInt8(pid, radix: 16) ?? 0] + data
            }
            i = next
        }
        return bytes.count > 1 ? Self.multiFrame(bytes) : "NO DATA"
    }

    /// A CAN reply as the ELM327 shows it with headers off: one line up to 7 bytes, otherwise
    /// byte count, then `0:` (6 bytes), `1:`, `2:` … (7 bytes each).
    static func multiFrame(_ bytes: [UInt8]) -> String {
        if bytes.count <= 7 { return Hex.encode(bytes) }
        var lines = [String(format: "%03X", bytes.count), "0:" + Hex.encode(bytes.prefix(6))]
        var rest = Array(bytes.dropFirst(6))
        var n = 1
        while !rest.isEmpty {
            let chunk = Array(rest.prefix(7))
            rest.removeFirst(chunk.count)
            lines.append(String(format: "%X:", n % 16) + Hex.encode(chunk + [UInt8](repeating: 0, count: 7 - chunk.count)))
            n += 1
        }
        return lines.joined(separator: "\r")
    }
}
