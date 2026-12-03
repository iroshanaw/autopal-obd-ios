import Foundation
@testable import AutopalCore

/// Replays an `.elm` script (format: Resources/elm-sessions/README.md). Same rules as Android `FixtureTransport.kt`.
///
/// `legacyCompat` is for the six fixtures written before the universal-car discovery (3 Dec 2026), whose lines
/// may not change (AGENTS.md rule 6). For them only, a command the script doesn't list is answered the way an
/// adapter/car without that feature would answer: `?` for the new AT probes (`ATIGN`, `ATH1`, `ATH0`) and
/// `NO DATA` for the new OBD requests (Modes 02, 06, 09, 0A, the headers-on `0100`, packed Mode 01 requests and
/// Mode 01 PIDs outside the original 14). Any other unscripted command still fails, so "never poll an
/// unsupported PID" stays enforced for the original readings.
///
/// In every non-legacy fixture, a packed Mode 01 request (`010C0D1104`) with no entry of its own is answered by
/// joining the single-PID entries (`010C`, `010D`, …) into one reply, multi-frame when longer than 7 bytes.
final class FixtureTransport: ObdTransport, @unchecked Sendable {
    /// The Mode 01 readings that existed when the legacy fixtures were written, plus readiness (01).
    static let legacyPids: Set<String> = ["01", "0C", "0D", "11", "04", "05", "0F", "42", "10", "06", "07", "0A", "2F", "46", "5C"]

    struct LiveEntry {
        let reply: String
        let delayMs: Int?
        let isOnce: Bool
    }

    struct SessionScript {
        var name: String = ""
        var chunkSize: Int? = nil
        var cycles: Int = 2
        var expectations: [(key: String, value: String)] = []
        var initSteps: [(tx: String, rx: String)] = []
        var liveEntries: [String: [LiveEntry]] = [:]
    }

    let label: String = "FixtureTransport"
    let script: SessionScript
    let clock: any Clock<Duration>
    let legacyCompat: Bool

    private let stream: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation

    private let linkStream: AsyncStream<LinkState>
    private let linkContinuation: AsyncStream<LinkState>.Continuation

    private var initIndex = 0
    private var liveTable: [String: [LiveEntry]] = [:]

    var sentCommands: [String] = []
    var unscriptedCommands: [String] = []
    var initMismatches: [String] = []

    init(script: SessionScript, clock: any Clock<Duration>, legacyCompat: Bool = false) {
        self.script = script
        self.clock = clock
        self.legacyCompat = legacyCompat
        self.liveTable = script.liveEntries

        var cont: AsyncStream<Data>.Continuation!
        self.stream = AsyncStream<Data> { c in
            cont = c
        }
        self.continuation = cont

        var lCont: AsyncStream<LinkState>.Continuation!
        self.linkStream = AsyncStream<LinkState> { c in
            lCont = c
        }
        self.linkContinuation = lCont
        lCont.yield(.connected)
    }

    var incoming: AsyncStream<Data> {
        stream
    }

    var linkState: AsyncStream<LinkState> {
        linkStream
    }

    func connect() async throws {}

    func close() async {
        continuation.finish()
        linkContinuation.finish()
    }

    func write(_ bytes: Data) async throws {
        guard let cmdStr = String(data: bytes, encoding: .utf8) else {
            return
        }
        let trimmedCmd = cmdStr.trimmingCharacters(in: .whitespacesAndNewlines)
        sentCommands.append(trimmedCmd)

        if initIndex < script.initSteps.count {
            let expectedTx = script.initSteps[initIndex].tx
            let rx = script.initSteps[initIndex].rx
            if trimmedCmd != expectedTx {
                initMismatches.append("Expected TX '\(expectedTx)', got '\(trimmedCmd)' at step \(initIndex)")
            }
            initIndex += 1
            await emitReply(rx)
        } else {
            // Live table lookup (a hinted `010C1` falls back to the `010C` entry, as on Android)
            let key = liveKey(for: trimmedCmd)
            if let key, var entries = liveTable[key], !entries.isEmpty {
                let entry = entries.removeFirst()
                if !entry.isOnce {
                    // Put back recurring entry
                    entries.append(entry)
                }
                liveTable[key] = entries

                if entry.delayMs != nil {
                    let replyToEmit = entry.reply
                    Task { [weak self, clock] in
                        guard let self else { return }
                        let testClock = clock as? TestClock

                        // Wait for timeout sleep to register in ElmSession
                        while (testClock?.sleeperCount ?? 0) == 0 {
                            try? await Task.sleep(nanoseconds: 1_000_000)
                        }

                        // Advance clock past the 2500ms timeout
                        testClock?.advance(by: .milliseconds(2501))

                        // Brief pause to allow handleTimeout to execute and enter drain
                        try? await Task.sleep(nanoseconds: 5_000_000)

                        // Emit late reply during drain window
                        await self.emitReply(replyToEmit)
                    }
                } else {
                    await emitReply(entry.reply)
                }
            } else if !legacyCompat, let packed = packedReply(trimmedCmd) {
                await emitReply(packed)
            } else if let compat = compatReply(trimmedCmd) {
                await emitReply(compat)
            } else {
                unscriptedCommands.append(trimmedCmd)
                await emitReply("?")
            }
        }
    }

    private func liveKey(for cmd: String) -> String? {
        if let entries = liveTable[cmd], !entries.isEmpty { return cmd }
        if cmd.count == 5, cmd.hasPrefix("01"), cmd.hasSuffix("1") {
            let base = String(cmd.dropLast())
            if let entries = liveTable[base], !entries.isEmpty { return base }
        }
        return nil
    }

    /// Packed Mode 01 request built from the single-PID entries; nil if it isn't packed or an entry is missing.
    private func packedReply(_ cmd: String) -> String? {
        let c = cmd.uppercased()
        guard c.hasPrefix("01"), c.count > 5, c.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = [0x41]
        var i = c.index(c.startIndex, offsetBy: 2)
        while i < c.endIndex {
            let next = c.index(i, offsetBy: 2)
            let pid = String(c[i..<next])
            guard let entry = script.liveEntries["01" + pid]?.last?.reply else { return nil }
            let lines = entry.replacingOccurrences(of: "\\r", with: "\r").components(separatedBy: "\r")
                .map { $0.replacingOccurrences(of: " ", with: "").uppercased() }
            guard let line = lines.first(where: { $0.hasPrefix("41" + pid) }),
                  let data = Hex.decode(String(line.dropFirst(4))), let pidByte = UInt8(pid, radix: 16) else { return nil }
            bytes += [pidByte] + data
            i = next
        }
        if bytes.count <= 7 { return Hex.encode(bytes) }
        // ISO-TP as the ELM327 shows it with headers off: byte count, then 0: (6 bytes), 1:, 2: … (7 bytes each)
        var lines = [String(format: "%03X", bytes.count), "0:" + Hex.encode(bytes.prefix(6))]
        var rest = Array(bytes.dropFirst(6))
        var n = 1
        while !rest.isEmpty {
            let chunk = Array(rest.prefix(7))
            rest.removeFirst(chunk.count)
            lines.append(String(format: "%X:", n % 16) + Hex.encode(chunk))
            n += 1
        }
        return lines.joined(separator: "\\r")
    }

    /// Replies for commands added after a legacy fixture was written (see the type comment).
    private func compatReply(_ cmd: String) -> String? {
        guard legacyCompat else { return nil }
        let c = cmd.uppercased()
        if ["ATIGN", "ATH1", "ATH0"].contains(c) { return "?" }
        if c.hasPrefix("AT") { return nil }
        let service = String(c.prefix(2))
        if ["02", "06", "09", "0A"].contains(service) { return "NO DATA" }
        if service == "01" {
            let base = c.count == 5 ? String(c.dropLast()) : c
            if base == "0100" || base.count > 4 { return "NO DATA" }
            if !Self.legacyPids.contains(String(base.dropFirst(2))) { return "NO DATA" }
        }
        return nil
    }

    private func emitReply(_ rawReply: String) async {
        let unescaped = rawReply.replacingOccurrences(of: "\\r", with: "\r")
        let fullReply = unescaped + "\r\r>"
        let data = Data(fullReply.utf8)

        if let chunk = script.chunkSize, chunk > 0 {
            var offset = 0
            while offset < data.count {
                let nextOffset = min(offset + chunk, data.count)
                let slice = data.subdata(in: offset..<nextOffset)
                continuation.yield(slice)
                offset = nextOffset
            }
        } else {
            continuation.yield(data)
        }
    }

    static func parse(content: String) -> SessionScript {
        var script = SessionScript()
        var currentSection = "header"

        let lines = content.components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            i += 1

            if line.isEmpty || line.hasPrefix("#") {
                continue
            }

            if line.hasPrefix("[init]") {
                currentSection = "init"
                continue
            } else if line.hasPrefix("[live]") {
                currentSection = "live"
                continue
            }

            if currentSection == "header" {
                if line.hasPrefix("@name") {
                    script.name = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                } else if line.hasPrefix("@chunk") {
                    let str = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                    script.chunkSize = Int(str)
                } else if line.hasPrefix("@cycles") {
                    let str = line.dropFirst(7).trimmingCharacters(in: .whitespaces)
                    script.cycles = Int(str) ?? 2
                } else if line.hasPrefix("@expect") {
                    let rest = line.dropFirst(7).trimmingCharacters(in: .whitespaces)
                    if let firstSpace = rest.firstIndex(of: " ") {
                        let key = String(rest[..<firstSpace])
                        let val = String(rest[rest.index(after: firstSpace)...]).trimmingCharacters(in: .whitespaces)
                        script.expectations.append((key, val))
                    }
                }
            } else if currentSection == "init" {
                if line.hasPrefix("TX ") {
                    let tx = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    // Next non-comment line must be RX
                    while i < lines.count {
                        let rxLine = lines[i].trimmingCharacters(in: .whitespaces)
                        i += 1
                        if rxLine.isEmpty || rxLine.hasPrefix("#") {
                            continue
                        }
                        if rxLine.hasPrefix("RX ") {
                            let rx = String(rxLine.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                            script.initSteps.append((tx: tx, rx: rx))
                            break
                        }
                    }
                }
            } else if currentSection == "live" {
                let isOnce = line.contains("=>1")
                let arrow = isOnce ? "=>1" : "=>"
                if let arrowIdx = line.range(of: arrow) {
                    let cmd = String(line[..<arrowIdx.lowerBound]).trimmingCharacters(in: .whitespaces)
                    var afterArrow = String(line[arrowIdx.upperBound...]).trimmingCharacters(in: .whitespaces)

                    var delayMs: Int? = nil
                    if afterArrow.hasPrefix("@delay=") {
                        let delayPart = afterArrow.dropFirst(7)
                        if let spaceIdx = delayPart.firstIndex(of: " ") {
                            let delayStr = String(delayPart[..<spaceIdx])
                            delayMs = Int(delayStr)
                            afterArrow = String(delayPart[delayPart.index(after: spaceIdx)...]).trimmingCharacters(in: .whitespaces)
                        }
                    }

                    let entry = LiveEntry(reply: afterArrow, delayMs: delayMs, isOnce: isOnce)
                    script.liveEntries[cmd, default: []].append(entry)
                }
            }
        }

        return script
    }
}
