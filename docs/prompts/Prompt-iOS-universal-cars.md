Implement the universal-car capability model in this iOS repo (autopal-obd-ios). Do it in phases; stop after each phase so I can build and test in Xcode.

## Read first (all in this repo)
1. AGENTS.md — especially the new rule 0 (no car, make, ECU address or adapter UUID in code), rules 1–3 and the honesty rules.
2. docs/CAPABILITY-MODEL.md — the spec. It is identical in the Android repo; do not change it without telling me.
3. The "3 Dec 2026 — universal-car addendum" at the top of docs/ARCHITECTURE-iOS.md and docs/UI_DESIGN-iOS.md.
4. docs/PARITY.md, section "Universal-car changes", is the checklist. Tick iOS items as you finish them.
5. docs/evidence/2026-12-03-device-scan/: obd_full_report.json, CAR-CAPABILITY-MAP.md and BLE-VALIDATION.md, from the first test car (no fuel level, no MAF, no VIN, 3 cylinders, 9 ECUs).
6. docs/TESTING-iOS.md before writing tests.

The repo has uncommitted work from 3 Dec (CarPlaySceneDelegate, SettingsView, Info.plist, AppLinks, the new CarPlayGaugeImage.swift, the project file, and evidence photos). Keep it and build on it. Never revert it.

**Shared files with Android:** `readings.json`, `ble_candidates.json`, `profiles/` and the `.elm` fixture `petrol-can11-nofuel-novin.elm` must be byte-identical in both repos.
- If they already exist in `/Users/iroshana/Applications Working/AutopalOBD/core/src/main/resources/shared-data/` and `.../core/src/test/resources/elm-sessions/recorded/`, copy them unchanged.
- If not, create them here exactly as CAPABILITY-MODEL §3 and §8 describe, and tell me so they can be copied to Android.

**Plan first:** before editing any file, write the plan for the requested phase as a numbered list (files to add or change, tests to add, risks) and stop. Do not create or edit files until I reply "OK". Then work one phase at a time.

## Phase 1: AutopalCore only (pure Swift + Foundation)
1. Add the shared data files as package resources (`AutopalCore/Sources/AutopalCore/Resources/`, declared in Package.swift).
2. **`ReadingRegistry`** decodes from `readings.json` with the fixed decoder kinds only (`u8_scale`, `u8_offset`, `u8_pct`, `trim_pct`, `u16_scale`, `u16_offset_scale`, `u32_scale`, `bitfield`, `enum`, `ascii`). Values outside the plausible range become nil.
   - It replaces the per-PID formulas in `Obd/PidCatalog.swift`.
   - Existing vector CSV rows must still pass. Do not edit them; you may append rows for the new PIDs (`0B`, `0E`, `1F`, `21`, `30`, `31`, `33`, `3C`, `3E`, `44`, `45`, `49`, `4D`, `4E`, `51`).
3. **`Capability/`: `Discovery`, `VehicleCapabilities`, `Fingerprint`** (CM §2). Use the same field names as Android.
   - Probe `ATIGN` and `ATRV`; tolerate `?`.
   - Read responder IDs with `ATH1 0100 ATH0`.
   - On CAN, run the multi-PID probe `010C0D`.
   - After LIVE, between poll cycles: `0900` → `0902`, `0904`, `090A`; Mode 06 bitmaps (cylinders = count of MIDs `A2`–`AD`); the `020000` bitmap.
   - Treat an all-`FF` or invalid VIN as absent.
   - Fingerprint = the VIN when present, otherwise SHA-256 (CryptoKit is fine in the app; in AutopalCore use a small pure-Swift SHA-256 or Foundation-only code so `swift test` runs on any Mac) of protocol | sorted responder IDs | Mode 01 bitmap | calibration IDs. The protocol cache moves from VIN to fingerprint.
4. **New decoders:**
   - `Mode06` (misfire: TID `0B` = last 10 drives, `0C` = this drive).
   - `FreezeFrame` (Mode 02 frame 0).
   - Mode `0A` permanent DTCs.
   - `VehicleIdentity`.
   - `CodeHistory` (CM §5 provisional rule; every input optional).
5. **`SlotResolver`:** four slots resolved once per connection (CM §4), plus `notReported`.
6. **`VehicleSnapshot`:** add capabilities, slots, notReported, permanentDtcs, freezeFrames, codeHistory, misfire.
7. **Polling:**
   - Supported readings only, with tiers from `readings.json`.
   - DIAG adds `0A` (60 s) and code history plus Mode 06 misfire (5 min).
   - Pack multi-PID requests (≤ 6) when supported; turn packing off on the first malformed reply.
   - Below 4 replies/s for 30 s, shrink FAST to RPM + speed.
8. **Alerts:** fuel rules run only when slot 4 is a fuel source. `alert_scenarios.csv` must still pass unchanged.
9. **`Health/HealthCheck.swift`:** still six rows.
   - Row 2 is "Readiness & code history".
   - Row 6 is "Misfires" (OK when every 10-drive average is 0, serviceSoon when any is > 0, stopAndCheck on P0300–P0312), with fallback "Sensors live" when cylinders is nil.
   - A row with no inputs is unavailable ("Not reported by this car") and doesn't affect the verdict.
   - Wording identical to Android `HealthCheckText`.
10. **`Elm/ElmSession.swift` service allowlist** (CM §7): only `01 02 03 06 07 09 0A` (plus `13 19 1A 21 22` behind an `enhancedProfiles` flag, default off). Refuse `AT@3` and `ATPP…SV`/`ATPP…ON`, log `INFO REFUSED` and throw. Add a test that `04` and `2E` are refused.
11. **`SimulatedElm327Transport`:** add `noFuelLevelNoVin` and `codesCleared`, and answer Modes 06, 02, 09 and 0A.
12. **Fixture `petrol-can11-nofuel-novin.elm`** (shared; see above) plus a test with the 6 assertions in CM §8.
- Exit: `swift test --package-path AutopalCore` green. Tell me to run it if you can't. Update docs/STATUS-iOS.md with "passes fixtures", never "works on".

## Phase 2: app, CarPlay, widgets, Live Activity
Follow the UI addendum and the boards on the Claude Design canvas "Autopal OBD — iOS, iPhone Duo & CarPlay Screens" (new "Any car" rows). If a PNG export listed in the addendum is missing from docs/design/screens/, stop and tell me.
- **Home:** four slot gauges; More readings plus the not-reported line (a sheet on tap); fixtures say "My car".
- **Health check:** rows 2 and 6, plus the "–" badge.
- **Faults:** counts chip with permanent codes; history line or the "Cleared recently" card; Misfire counters; rows push the new `FaultDetailView` (freeze frame, or "The car didn't store a snapshot for this code.").
- **Settings:** the vehicle card pushes the new `VehicleDetailsView` ("From the car" group). Saved car keyed by fingerprint, with a one-time migration of VIN-keyed App Group data.
- **Setup step 4:** the no-VIN variant. Welcome rows no longer promise fuel.
- **CarPlay Health list:** verdict, Coolant, Battery, slot 4 (titles constant for the connection; keep the ≤ 1 update / 10 s throttle), Faults. Use the existing `CarPlayGaugeImage` for slot 4.
- **`SharedSnapshot` / widgets / Live Activity / Dynamic Island:** slot 4 with its own title. Never show "Fuel" for a car without a fuel source.
- **Demo mode:** the 2 new scenarios.
- **`ATIGN` = OFF:** NO_ECU at once, stop polling, end the Live Activity.
- `#Preview` per new state × theme × width, with both capability sets.
- Exit: tell me the exact `xcodebuild` command for the simulator listed by `xcrun simctl list devices`, and which screens to compare against which `ios-*.png`.

## Phase 3: transport
- `BleUartCandidates.swift` reads `ble_candidates.json` instead of constants. Keep the saved-pipe and heuristic steps.
- Write only to the accepted UART characteristic. Never write the vendor characteristics (`BEF8D6C9…`, `FF15`).
- Exit: build green. List the BLE test steps from docs/TESTING-iOS.md that I must run on the iPhone in the car (Phase 0 evidence for ARCHITECTURE-iOS I6).

## Rules for every phase
- Never send Mode 04 or any write or control service. Never edit existing fixture lines.
- No car, make, model or ECU address in Swift code. The words "Toyota" and "Wigo" must not appear in `AutopalCore/`, `autopal-obd-ios/` or `AutopalWidgets/` sources, previews included.
- The same change must land in the Android repo; tell me anything that differs.
- Do not commit or push unless I ask. At the end of each phase, give me a short diff summary and the exact commands to run.
