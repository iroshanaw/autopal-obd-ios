# Android ↔ iOS parity (1 Dec 2026)

**Rule:** the two apps use separate design systems (Material 3 / Liquid Glass) but the **same content**: same tabs,
same screens and states, same checks, same words, same thresholds, same icon. When they differ, the shared design
PNGs win (`docs/design/screens/` here, `docs/design/screens/ios-*.png` in `autopal-obd-ios`), and both apps change.
This file is identical in both repos. Update both copies together.

## Already aligned
| Area | Both apps |
|---|---|
| Tabs | Home · Check · Faults · Settings (sidebar/rail on wide screens: same four) |
| Settings sections | Adapter, appearance, units (temp / distance / pressure), alerts, traffic log, reset, about |
| Home layout | Verdict card + "Run health check", 2×2 gauges Engine · Coolant · Battery · Fuel, "More readings" |

## Fixed 1 Dec
| Area | Before | Now |
|---|---|---|
| App / launcher icon | Android: Gemini-drawn OBD plug + pulse. iOS: **no app icon** (AppIcon set missing, build setting missing) | Logo **B · Pulse** (owner decision 1 Dec; was A · Gauge) from the "Autopal OBD — Logo" design canvas, exact geometry (`docs/design/brand/`, SVG mark + lockup, dark and light) on both: dark tile #0B0E12, blue 270° arc, white health pulse. Android adaptive + monochrome (`res/drawable/ic_launcher_*`), iOS AppIcon light / dark / tinted 1024 px + `ASSETCATALOG_COMPILER_APPICON_NAME`. Generated from one geometry. |
| **Name** | "Autopal OBD" / "Autopal" | **Obdla** everywhere users see it; store IDs `com.obdla.app` (both), iOS widgets `com.obdla.app.widgets`, app group `group.com.obdla.app`; adapter shown as "Obdla Link" |
| **Alert limits** | Android 108/115 °C, 12.8/15.0 V, ±12 %, fixed 6000 rpm; iOS 112/118 °C, 13.0/15.2 V, ±10 %, 92 % of redline | **iOS limits on both** (owner decision 1 Dec). Android `AlertEngine` changed; the shared `alert_scenarios.csv` (identical in both repos) passes 63/63 on Android. Misfire = P0300–P0312 on both. |
| **Health check** | Android: real but wrong six checks, 10 s. iOS: fake (timer, "pass" with no data) | Design six checks, 60 s, same core logic (`HealthCheck.kt` / `HealthCheck.swift`), same 12 test cases, same wording (`HealthCheckText`), "Share with mechanic" + "Details" (→ Faults) |
| **Alert wording** | iOS `AlertInfo` had its own headlines ("Coolant temperature high") | iOS `AlertItem` = Android `AlertText` headlines, advice and short car advice |
| **Fault names / status words** | separate tables | `ReadingText` on both (`describeDtc`, `shortDtcName`, coolant / battery words) |
| **Fault-code table** | 3 different tables (Android Faults, iOS Faults, CarPlay) | One table `ReadingText.dtcInfo` (name, advice, stop-or-soon), identical code on both; used by Faults tabs, AA and CarPlay |
| **Phone gauges** | Both: label above the ring, no status word; old limits (iOS coolant 105, rpm 5500; Android rpm 6500) | Design: value + unit in the ring, label and status word under it ("Coolant · Warming up"); shared limits and words |
| **More readings** | Android 5 rows, iOS 6 rows | Design: Speed · Long fuel trim · Intake air on both |
| **Alert headline value** | iOS headline had no reading | iOS `displayHeadline` = Android ("Coolant hot · 114 °C") on Home, CarPlay alert, Live Activity; CarPlay/Live Activity use the short car advice |
| **CarPlay health check** | CarPlay had no check | Tap "Health" → shared `HealthCheckRunner`; row shows "Checking… n%" / "Check: Service soon"; coolant / battery words from `ReadingText` |
| **Fault-code alerts** | iOS never cleared them and re-raised MISFIRE every evaluation | Cleared when the code is gone; raised once. Two scenarios appended to the shared `alert_scenarios.csv` (both repos); Android 68/68 |
| **Privacy policy & Adapter sentence** | — | Privacy row + adapter sentence on both (iOS 3 Dec). |
| **Home-screen widget** | — | Android widget built to phone-Widgets.png; iOS widget code still differs from ios-glance-Widgets.png — fix on iOS |


## Open — to align (follow the shared design)
| Area | Design (both) | Android today | iOS today |
|---|---|---|---|
| Mute 10 min | Hides warnings, never critical | `AlertMuteController` | ✅ same since 3 Dec (`VehicleStore.primaryAlert`) |
| Car screen | AA store grid: Health · Coolant · Battery · Fuel · Engine · Faults | matches (1 Dec) | CarPlay list: Health · Coolant · Battery · Fuel · Faults (no Engine: CarPlay forbids real-time engine data) — intended difference |

- **Open (03 Dec):** iOS phone Fuel gauge shows "Normal" above 15 % (like Engine / Coolant on iOS); Android `ReadingText.fuel` gives no word. Decide one rule for both. Engine-off "Try demo" hidden while already in Demo (iOS).
- **Open (03 Dec):** iOS health check result has a "Run again" button, and changing the Demo scenario clears the last result. Android has neither; add both to Android. iOS demo car is now parked (speed 0, ~800 rpm), matching the Android demo.
- **Open (03 Dec):** iOS `BleScanner` + `AdapterPickerView` now filter out non-OBD accessories (Apple Continuity `0x004C`, HID/wearables), probe likely OBD candidates (`UART + ATZ -> ELM327`), collapse unverified/non-OBD devices under "Other Bluetooth devices", and auto-connect when 1 verified adapter is found. Consider matching on Android.
- **Open (01 Dec):** Android Auto grid now shows short status words ("Normal", "Charging") and puts DEMO in the header title ("Vehicle health · DEMO") because 800×480 cuts text at ~13 characters. Check CarPlay list rows use the same words and DEMO placement.

## Audit + fixes 3 Dec 2026 (Claude; **neither app compiled after these edits**: build both before trusting this table)
Android wording matched the design PNGs; iOS mostly did not. iOS was changed to the design (= Android) except where noted.

| Area | Status | Both apps now |
|---|---|---|
| Tabs | ✅ | Home · Check · Faults · Settings |
| Mute / Driving alerts | ✅ | "Mute 10 min" (fixed, no "Mute for") and Driving alerts off hide **warnings only**; critical always shows; mute ends on restart. Android `AlertMuteController(warningsEnabled)`, iOS `VehicleStore.primaryAlert`. Android footer text corrected. |
| Alert sound | ✅ removed on both | Nothing played a sound on either app. Add back only with a real chime on both. |
| Settings | ✅ | Vehicle card › details (name, fuel) · Adapter · (iOS Demo mode / Android Android Auto row) · Theme · Units · Driving alerts · Traffic log · Delete all data · version · "does not replace a professional mechanic" · Privacy policy (https://obdla.com/privacy) · Terms of use (https://obdla.com/terms) |
| Home | ✅ | Alert card: headline with value + advice + "What this means" (iOS sheet / Android dialog, same text) + "Mute 10 min"; healthy advice + "Last full check …"; "Not connected" card; status line "Live · Bluetooth LE · <adapter>" |
| Health check | ✅ | Running rows Done / Measuring… / Waiting on both |
| Faults | ✅ | Checked line, chips "Check-engine light on/off" + "N stored · N pending", one list with SOON / STOP / INFO, "Emissions readiness · n of m", same monitor names, "Obdla reads codes but never clears them…" |
| Setup | ✅ | Welcome → Plug in (1/3) → Find your adapter (2/3) → Choose your adapter / Connecting (3/3) → Connected to your car (Car name, Fuel Type, Warn me, Run first health check). iOS adds "replug if used with Android" |
| Adapter | ✅ | Scan list ("Scan for adapters"), adapter remembered and reconnected on launch. iOS no longer shows "IOS-VLINK" or UUIDs. Wi-Fi: "coming soon" on both for v1 |
| Engine off | ✅ | "Turn the ignition on", "The adapter works, but your car isn't answering.", Battery at rest ("—" when unknown; iOS used to show a fake 12.4 V), "Check these" (3 items), battery-drain note, Retry, Try demo (iOS) |
| Traffic log | ✅ | Title "Traffic log", real adapter chip, same privacy note |
| Car screen | intended difference | Android Auto grid has Engine and a "Mute 10 min" header action; CarPlay list has no Engine row and its alert has only "OK" (CarPlay rules) |
| Design canvas | ⚠ open | The Claude Design boards still show "Alert sound" (both) and "Mute for" (iOS Settings) and the iOS Wi-Fi steps. Update those boards and re-export the Settings and Adapter PNGs. |

## Universal-car changes (3 Dec, docs/CAPABILITY-MODEL.md) — iOS Phases 1–3 compile; Android pending
Shared data files (`readings.json`, `ble_candidates.json`, `profiles/`) and the `.elm` fixtures are byte-identical in both repos. No car-specific code on either platform.
| Area | Both apps must | Android | iOS |
|---|---|---|---|
| Discovery → `VehicleCapabilities` | Same steps, budget and field names (CM §2) | ☐ | ☑ (core + app wired) |
| Fingerprint key (VIN optional) | Saved car keyed by fingerprint; migrate existing VIN-keyed data | ☐ | ☑ (compiles; unverified on device) |
| Readings registry | Decode from `readings.json`; no PID formulas in code | ☐ | ☑ (core + app) |
| Adaptive slots | Home, AA grid / CarPlay list, widgets, Live Activity; slot 4 Fuel → Intake air → Outside | ☐ | ☑ (compiles; simulator visual check pending) |
| Not-reported line | Same words, max 4 names | ☐ | ☑ (directly under gauges + sheet) |
| Health check rows 2 and 6 | "Readiness & code history", "Misfires" / "Sensors live" | ☐ | ☑ (compiles; "–" badge added) |
| Faults | History line, permanent codes, misfire counters, Fault detail with freeze frame | ☐ | ☑ (compiles) |
| Vehicle details | Engine identity group | ☐ | ☑ (compiles) |
| Setup step 4 | No-VIN variant | ☐ | ☑ (compiles) |
| Fuel alerts | Only when slot 4 is a fuel source | ☐ | ☑ (core) |
| Service allowlist | `ElmSession` refuses write/control services and EEPROM AT commands | ☐ | ☑ |
| BLE candidates | From `ble_candidates.json`; write only to the accepted UART characteristic | ☐ | ☑ (compiles; unverified on device) |
| Ignition sense | `ATIGN` when supported | ☐ | ☑ (compiles; stops polling & ends Live Activity) |
| Demo scenarios | "No fuel level, no VIN", "Codes cleared" | ☐ | ☑ (compiles) |
| Fixture | `petrol-can11-nofuel-novin.elm` passes the 6 assertions in CM §8 | ☐ | ☑ |
| Design exports | UI addendum lists the boards | ☐ | ☑ (`docs/design/screens/` + `#Preview`s) |
