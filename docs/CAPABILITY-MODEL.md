# Capability model — one app for every OBD-II car (Android + iOS)

Version 1.0 · 3 Dec 2026 · Shared by both apps. Identical copy in both repos (`docs/CAPABILITY-MODEL.md`); update both together.
Inputs: device scan of 3 Dec (BLE-VALIDATION.md, CAR-CAPABILITY-MAP.md), FEATURES-FROM-DEVICE-SCAN.md.
Confidence tags: **[Certain]** verified · **[Likely]** strong inference · **[Guessing]** must be tested.

## 0. The rule
**No car, make, model, ECU address or adapter UUID is written in app code.** Everything that differs between cars comes from one of two places:
1. **What the car and adapter report** at connect time (discovery, §2). This drives every v1 feature.
2. **Data files** shipped with the app (`readings.json`, `ble_candidates.json`, later `profiles/*.json`). Code reads them generically; adding a car never needs a code change.

The only addresses code may name are the ones fixed by the OBD-II standard (SAE J1979 / ISO 15765-4): functional `7DF`, physical `7E0`–`7E7` → `7E8`–`7EF`, and the 29-bit equivalents.

What the test car taught us (3 Dec), and why this rule matters:
| Assumption in the old design | Test car | Consequence |
|---|---|---|
| Every car reports fuel level (Home tile "Fuel") | No `012F` [Certain] | Home slot 4 must be adaptive (§4) |
| Every car reports MAF | No `0110`, has MAP `010B` [Certain] | Fuel-use features need a MAP path; not v1 |
| Vehicle profile keyed by VIN | VIN not programmed (all `FF`) [Certain] | Key by a car fingerprint (§2.3) |
| Android adapter = Classic SPP | BLE UART works on the same dongle [Certain on macOS]; Android persona unconfirmed | Transport chosen by what the device offers (§7) |
| One ECU (engine) | 9 ECUs answer on 11-bit addresses [Certain] | Standard features use the engine only; other ECUs = profiles, later |

## 1. Layers
```
Adapter ── Transport (BLE / SPP / Wi-Fi, chosen by discovery)
   └─ ElmSession ── Discovery ─► VehicleCapabilities (cached per fingerprint)
                        │
        readings.json ──┼─► ReadingRegistry (generic decoder)
   profiles/*.json ─────┘        │
   (v1: empty, off)              ▼
                         PollScheduler (only supported readings, rate-adaptive)
                                 ▼
                         VehicleSnapshot ─► SlotResolver ─► Home / Android Auto / CarPlay / widgets
                                 └─► HealthCheck, AlertEngine, Faults
```
All of this lives in the pure cores (`core/` Kotlin, `AutopalCore` Swift) and is tested with the shared fixtures.

## 2. Discovery (every connect; cached per car)
### 2.1 Order and budget
| Step | Requests | Result | When |
|---|---|---|---|
| Adapter | `ATZ` `ATE0` `ATL0` `ATS0` `ATH0` `ATSP0`; probe `ATRV`, `ATIGN`, `ATDPN` (tolerate `?`) | `adapter.version`, `adapter.supports{RV, IGN}` | before LIVE |
| Protocol | `0100` (15 s first time), `ATDPN` | `protocol`, `isCan` | before LIVE |
| Readings | `0100/0120/…` while bit 32 set | `mode01` set | before LIVE |
| Responders | `ATH1` + `0100` once, then `ATH0` | `ecuCount`, responder IDs (fingerprint input only) | before LIVE |
| Multi-PID | `010C0D` once on CAN | `supportsMultiPid` if both answers arrive | before LIVE |
| Identity | `0900` bitmap; `0902` VIN, `0904` calibration IDs, `090A` ECU name | `identity` | after LIVE, background |
| Monitors | `0600/0620/…` bitmaps | `mode06` set; `cylinders` = count of MIDs `A2`–`AD` | after LIVE |
| Freeze frame | `020000`… bitmap (frame 0) | `mode02` set | after LIVE |
Before-LIVE budget: ≤ 6 s after the protocol is found. Everything after LIVE runs between poll cycles and never delays the first reading.

### 2.2 `VehicleCapabilities` (one value type, both platforms, same field names)
```
adapter: { version, supportsRV, supportsIGN, supportsMultiPid, measuredRateHz }
protocol, isCan, ecuCount
mode01: Set<pid>   mode02: Set<pid>   mode06: Set<mid>   mode09: Set<infotype>
cylinders: Int?            // from Mode 06; null = unknown
identity: { vin?, calibrationIds[], ecuName? }
fingerprint: String
```
### 2.3 Fingerprint (replaces "keyed by VIN")
`fingerprint = vin` when the VIN is 17 valid characters; otherwise `sha256(protocol | sorted responder IDs | mode01 bitmap | calibrationIds)`. The saved car (name, fuel type, redline, unit choices, last health check) is keyed by it. The user always names the car; a VIN only prefills.

## 3. Readings registry (`readings.json`, identical in both repos)
One row per reading. Code holds only the decoder kinds, never per-car formulas.
```json
{ "id": "coolant", "source": {"mode": "01", "pid": "05"}, "decode": {"kind": "u8_offset", "offset": -40},
  "unit": "C", "tier": "MEDIUM", "label": "Coolant", "plausible": [-40, 150], "group": "engine" }
```
Decoder kinds (complete list): `u8_scale(k)`, `u8_offset(o)`, `u8_pct`, `trim_pct` ((A−128)×100/128), `u16_scale(k)` ((256A+B)×k), `u16_offset_scale(o,k)`, `u32_scale(k)`, `bitfield`, `enum(table)`, `ascii`. A value outside `plausible` is shown as "—" and logged, never as a number.
v1 rows: every Mode 01 PID in the current decode tables plus `0B` MAP, `0E` timing, `1F` run time, `21` MIL distance, `30` warm-ups since clear, `31` distance since clear, `33` barometric, `3C`/`3E` catalyst temp ((256A+B)/10 − 40), `44` commanded λ, `45` relative throttle, `49` pedal, `4D` MIL time, `4E` time since clear, `51` fuel type.

## 4. Adaptive slots (Home 2×2, Android Auto grid, CarPlay list, widgets, Live Activity)
Each slot is an ordered candidate list; `SlotResolver` picks the first reading the car supports, **once per connection** (titles stay constant for Android Auto's step quota and CarPlay).
| Slot | Candidates in order | Title shown |
|---|---|---|
| 1 Engine | `rpm` → `load` | "Engine" |
| 2 Coolant | `coolant` → `oil_temp` | "Coolant" / "Oil" |
| 3 Battery | `module_voltage` (0142) → adapter `ATRV` | "Battery" (always available) |
| 4 Fuel | `fuel_level` (012F) → profile `fuel_level` (validated, §6) → `intake_air` → `ambient` | "Fuel" / "Intake air" / "Outside" |
A one-line note **"Not reported by this car: fuel level, airflow (MAF), …"** sits directly under the four gauges, listing the canonical readings that are missing; "More readings" = every other supported reading in registry order. The test car resolves slot 4 to **Intake air**.
Alerts and widgets read the same slots, so a car without fuel level never shows a "Fuel" value anywhere.

## 5. Universal features (v1, standard OBD only)
| Feature | Data | Shown | Present when | Confidence |
|---|---|---|---|---|
| **Code history** ("codes cleared recently") | `0131` distance and `014E` time since clear, `0130` warm-ups, readiness incomplete count, Mode `0A` permanent codes | Faults header line "Codes last cleared 7,934 km ago"; Health check row 2 | any of the inputs supported | [Likely] most 2008+ cars |
| **Misfire counters** | Mode 06 MID `A1` (total) and `A2`… (cylinder n), TID `0B` (average of last 10 drives), `0C` (this drive) | Health check row 6 "Misfires"; Faults section "Misfire counters" (one row per cylinder) | `cylinders != null` | [Likely] most CAN petrol cars; diesels vary |
| **Freeze frame** | Mode 02 frame 0, PIDs in `mode02` | Fault detail "When it was stored": speed, rpm, coolant, load, fuel trims | a stored code exists | [Certain] |
| **Engine identity** | Mode 09 `0A`, `04`, `02` | Vehicle details: ECU name, calibration ID, VIN or "Not reported by this car" | any infotype supported | [Likely] |
| **Ignition sense** | adapter `ATIGN` | Stop polling and show Engine off / Battery at rest without waiting for timeouts | `supportsIGN` | [Certain] on the test dongle |
| **Adaptive polling** | `measuredRateHz`, `supportsMultiPid` | Live line "N readings/s" | always | [Certain] mechanism; rate unmeasured |

**Code-history rule (provisional, mechanical engineer to confirm):** flag "Codes were cleared recently" when distance since clear < 200 km **or** warm-ups < 10 **or** ≥ 2 readiness monitors incomplete. Severity INFO on Faults; on the Health check it makes row 2 "Service soon" only together with incomplete monitors. `0130 = 255` means "255 or more".

**Misfire rule (provisional):** Health check row 6 is "OK" when every cylinder's 10-drive average is 0, "Service soon" when any is > 0, "Stop and check" when a misfire code (P0300–P0312) is stored or pending. No new driving alert in v1 (the code-based MISFIRE alert stays).

**Health check (still six rows, same words on both apps):**
1 Fault codes · 2 Readiness & code history · 3 Battery & charging · 4 Cooling · 5 Fuel mixture · 6 **Misfires** (falls back to "Sensors live" when the car has no misfire counters).

## 6. Enhanced profiles (designed now, off in v1)
For manufacturer data (fuel level on cars without `012F`, odometer, ABS / airbag / body fault codes).
- **Data, not code:** `profiles/<name>.json` with `match` rules over discovered facts (responder IDs present, ECU ID prefix from service `1A`, protocol) and entries `{request: {header, service, id}, decode, unit, plausible, validate}`. No make or model names in `match`.
- **Read-only by construction:** the profile loader accepts only services `1A`, `13`, `19`, `21`, `22`. Any other service ID rejects the whole file. This allowlist is the only service list in code.
- **Validated before shown:** each entry declares a check: a cross-check against a standard reading (e.g. odometer ≥ distance since clear) or a one-time user confirmation ("Does your fuel gauge show about three-quarters?"). Unvalidated values never appear.
- **Ships empty, behind the `enhancedProfiles` flag (off).** A candidate stays in CAR-CAPABILITY-MAP.md until it works on ≥ 2 cars of the same platform.

## 7. Adapter and transport
- Pipe candidates live in `ble_candidates.json` (shared); the heuristic (notify + write pair in a non-standard service) runs after them; a pipe is accepted only after `ATZ` returns `ELM327`, then saved per device. The test dongle's pipe (`18F0` / `2AF0` / `2AF1`) is a candidate row, not a constant.
- The app writes **only** to the accepted UART characteristic. Other writable characteristics on a dongle (the test dongle has two vendor ones) are never written.
- Android: offer whatever the device supports (Classic SPP and BLE are equal); iOS: BLE (and Wi-Fi later).
- Never sent, on any car: Mode `04`, services `10 11 14 27 28 2E 2F 30 31 34–37 3B 3D 85`, adapter EEPROM writes (`AT@3`, `ATPP … SV/ON`).

## 8. Tests (shared fixtures)
New `.elm` fixture `petrol-can11-nofuel-novin.elm` from the 3 Dec scan (VIN replaced by the sample VIN rule: here it is absent). Assertions on both platforms:
1. Slot 4 resolves to Intake air; "Not reported by this car" lists fuel level and airflow.
2. Fingerprint is the hash path (no VIN); a second connect finds the saved car.
3. Code history: "Codes last cleared 7,934 km ago", not flagged recent.
4. `cylinders == 3`; misfire row OK.
5. ECU name "ECM-EngineControl"; calibration IDs parsed (3).
6. No request with a forbidden service ID appears in the traffic log.

## 9. Decisions
| ID | Decision | Rejected | Reason |
|---|---|---|---|
| CM1 | Car-specific behaviour only from discovery or data files | Per-model code paths | One app for every OBD-II car; adding cars without releases |
| CM2 | Adaptive slots chosen once per connection | Fixed Engine/Coolant/Battery/Fuel | Test car has no fuel level; constant titles for car screens |
| CM3 | Fingerprint key | VIN key | Many cars report no VIN |
| CM4 | Mode 06 misfire + code history in v1 | Manufacturer data in v1 | Standard, works across makes, high value for used-car checks |
| CM5 | Profiles read-only, validated, off in v1 | Ship Toyota data now | Evidence from one car only |
