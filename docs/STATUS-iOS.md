# Autopal OBD (iOS) — Status

Rule: ✅ only with a linked evidence file in `docs/evidence/`. Otherwise ⏳ in progress, ⏸ blocked / not started, ❓ unknown.

Last updated: 2026-12-03

## Hardware facts (iOS)
| Fact | Status | Evidence |
|---|---|---|
| Adapter is a clone (`JINXUSOLU JXSL-MIC34LE`) | ✅ | earlier session, add screenshot |
| `IOS-VLINK` UART pipe = `18F0` / notify `2AF0` / write `2AF1` | ✅ | earlier session, add log |
| `FF12/FF14/FF15` and `e7810a71-…` ruled out on iOS | ✅ | earlier session |
| ELM327 init → `010C` round trip on iOS | ✅ | [2026-12-03_phase3_phase5_live_data_carplay_wigo.md](evidence/2026-12-03_phase3_phase5_live_data_carplay_wigo.md), [2026-12-03_universal_car_d1_wigo.md](evidence/2026-12-03_universal_car_d1_wigo.md) |
| Adapter needs replug when switching Android ↔ iPhone | ✅ observed | add note/video |
| Wi-Fi adapter works on iPhone | ❓ | — needs a Wi-Fi adapter |

## Platform answers
| Question | Status |
|---|---|
| CarPlay driving-task entitlement for an OBD health app | ✅ granted by Apple ([2026-11-17_phase4_carplay_entitlement_granted.md](file:///Users/iroshana/Applications%20Working/autopal-obd-ios/docs/evidence/2026-11-17_phase4_carplay_entitlement_granted.md)) |
| Live Activity small family visible on CarPlay for our activity | ❓ verify in CarPlay Simulator |
| iPhone Duo in Xcode Device Hub / simulator | ❓ "upcoming" per Apple at launch |

## Phases (ARCHITECTURE-iOS §9)
| Phase | Status | Evidence |
|---|---|---|
| 0 iOS BLE round trip | ⏳ in progress | Step 7 code complete: `BleTransport` + `BleUartCandidates` implemented with state restoration, candidate pipe priority, notify-before-write, chunking, and pipe verification; live BLE verified on Wigo ([2026-12-03_phase3_phase5_live_data_carplay_wigo.md](evidence/2026-12-03_phase3_phase5_live_data_carplay_wigo.md), [2026-12-03_universal_car_d1_wigo.md](evidence/2026-12-03_universal_car_d1_wigo.md)); awaiting exported `TrafficLogView` log for `T-iBLE-2` |
| 1 AutopalCore + fixtures green | ✅ | All 46 tests across 13 suites pass in 0.071s (now 71 tests across 16 suites). Evidence: [2026-11-04_phase1_autopalcore_fixtures_green.md](file:///Users/iroshana/Applications%20Working/autopal-obd-ios/docs/evidence/2026-11-04_phase1_autopalcore_fixtures_green.md) |
| 2 Phone UI in Demo mode | ⏳ in progress | Step 6 & Step 8 complete: AppModel, VehicleStore, SettingsStore, ConnectionManager; all primary screens (Home, HealthCheck, Faults, FaultDetail, Settings, VehicleDetails, AdapterSetup, EngineOff, TrafficLog, SetupFlow); compact TabView & regular split navigation; `More readings` verified on `Iro.iPhone` ([2026-12-03_universal_car_d1_wigo.md](evidence/2026-12-03_universal_car_d1_wigo.md)); full UI-1..UI-18 walkthrough pending |
| 3 Real data on the Wigo | ✅ | Live BLE telemetry, `More readings`, and CarPlay Health check verified on 2018 Toyota Wigo ([2026-12-03_phase3_phase5_live_data_carplay_wigo.md](evidence/2026-12-03_phase3_phase5_live_data_carplay_wigo.md), [2026-12-03_universal_car_d1_wigo.md](evidence/2026-12-03_universal_car_d1_wigo.md)) |
| 4 CarPlay entitlement requested | ✅ | Granted by Apple on 2026-11-17. App ID `XC com autopal app obd` has `com.apple.developer.carplay-driving-task` enabled. Evidence: [2026-11-17_phase4_carplay_entitlement_granted.md](file:///Users/iroshana/Applications%20Working/autopal-obd-ios/docs/evidence/2026-11-17_phase4_carplay_entitlement_granted.md) |
| 5 CarPlay templates in Simulator | ⏳ in progress | Step 11 code complete: `CarPlaySceneDelegate` (`CPTabBarTemplate` > `CPListTemplate` for Health & Faults, `CPAlertTemplate` for critical alerts, depth ≤ 3), `CarPlayThrottle` (10s throttle & coalescing), `Info.plist` `CPTemplateApplicationSceneSessionRoleApplication` configured; `CP-2` / `CP-5` / `CP-10` verified on Lenovo D1 ([2026-12-03_universal_car_d1_wigo.md](evidence/2026-12-03_universal_car_d1_wigo.md)); awaiting `CP-3` log, `CP-4`, `CP-6` |
| 6 Live Activity + widget (incl. CarPlay) | ⏳ in progress | Step 10 code complete: `VehicleHealthWidget` (systemSmall & accessoryRectangular), `DriveLiveActivity` (Lock Screen, Dynamic Island, CarPlay small family), `LiveActivityController`, `SharedSnapshot` (App Group container); 0 build errors; guardrails passed — awaiting `CP-7`..`CP-8` screenshot evidence |
| 7 iPhone Duo layouts | ⏳ in progress | Step 12 code complete: container-width adaptive pass across `< 300 pt` (narrow Split View, `0.85×` gauges, 28 pt title), `300–499 pt` (folded `1.0×`), `500–839 pt` (unfolded portrait `1.45×` gauges), and `≥ 840 pt` (unfolded landscape `NavigationSplitView` + 2-pane Readings/Health layout), `@SceneStorage` fold/unfold continuity, and `#Preview` traits — awaiting UI-15..UI-17 Simulator screenshot evidence |
| 8 TestFlight | ⏸ | Blocked on remaining CarPlay (`CP-3`/`4`/`6`/`7`/`8`), exported BLE traffic log, and iPhone Duo checks |

## Open questions
| Question | Blocks | Owner |
|---|---|---|
| Fault severity table and health-check thresholds (mechanical engineer) | Verdicts on all platforms | Iroshana |
| Bundle Archivo font or use the system font on iOS? | Theme | Iroshana |


## 1 Dec 2026 — parity with Android (see docs/PARITY.md)

| Item | Status | Evidence |
|---|---|---|
| App icon: design gauge mark, AppIcon light / dark / tinted + `ASSETCATALOG_COMPILER_APPICON_NAME` (was missing) | ⏳ (files done) | `Assets.xcassets/AppIcon.appiconset`; build and check the Home Screen |
| Health check: AutopalCore `HealthCheck.swift` (design six checks, 60 s) + `HealthCheckTests.swift` (12 cases = Android) | ⏳ (written, **not compiled**: no Swift toolchain in the editing environment) | run `swift test` in AutopalCore |
| `HealthCheckView` uses `HealthCheckRunner` (was a timer with fake "pass" rows) | ⏳ (not compiled) | build in Xcode |
| Alert wording = Android `AlertText` | ⏳ (not compiled) | — |
| Alert limits unchanged (iOS limits are now the shared limits) | ✅ decision | owner, 1 Dec |
| Phone gauges: label + status word under ring, shared limits; More readings = design | ⏳ (not compiled) | — |
| Fault table shared (`ReadingText.dtcInfo`) in Faults + CarPlay | ⏳ (not compiled) | — |
| Alert headline with value on Home / CarPlay / Live Activity | ⏳ (not compiled) | — |
| CarPlay "Health" row starts the shared health check | ⏳ (not compiled) | CarPlay Simulator |
| Fault-code alerts clear; MISFIRE raised once (AlertRule) + 2 shared scenario rows | ⏳ (traced by hand, not compiled) | run `swift test` |
| Renamed to Obdla; bundle `com.obdla.app`, widgets `com.obdla.app.widgets`, app group `group.com.obdla.app` | ⏳ (not built) | Register the new IDs + app group in the Apple Developer portal; **re-request the CarPlay driving-task entitlement for `com.obdla.app`** |

## 3 Dec 2026 — App Store readiness pass (Claude; edited without a Swift toolchain: **not compiled**)

| Item | Status | Evidence |
|---|---|---|
| CarPlay driving-task entitlement for `com.obdla.app` | ✅ per owner, 3 Dec | add portal screenshot to `docs/evidence/` |
| `PrivacyInfo.xcprivacy` in app + widgets (UserDefaults CA92.1, 1C8F.1; no tracking, no collected data) | ⏳ not built | Archive › Validate |
| Platforms iPhone + iPad only (visionOS / Mac removed), `MARKETING_VERSION` 1.0.0, `ITSAppUsesNonExemptEncryption` NO | ⏳ not built | — |
| Settings = design/Android: Driving alerts (warnings only), Data › Delete all data (really wipes), About › Privacy policy + Terms (`AppLinks.swift`), version from bundle; "Mute for" removed (fixed 10 min on both) | ⏳ not compiled | build in Xcode |
| Home alert card: "What this means" sheet + "Mute 10 min" (warnings only) | ⏳ not compiled | — |
| Test car removed from defaults ("Your car" instead of Toyota Wigo / 1KR-VE / 2023) | ⏳ not compiled | — |
| Alert sound row removed: nothing in the app plays a sound yet | open | design or code decision |
| BLE scan list (`BleScanner` + `AdapterPickerView`) in Setup and Adapter; adapter remembered and reconnected on launch; no fixed "IOS-VLINK" | ⏳ not compiled | **test on the Wigo: T-iBLE-1/2 + UI-14** |
| Setup = Android/design (permission step, choose adapter, connecting rows, car name + fuel type); Settings vehicle card › details editable | ⏳ not compiled | — |
| Faults, Home, Engine off, Traffic log, Health check running rows: words = design/Android | ⏳ not compiled | compare with `docs/design/screens/ios-*.png` |
| Wi-Fi tab = "coming soon" (as Android) | ⏳ | — |
| Notification permission requested in setup, but no notification is ever sent | open | — |
| Reconnect to the saved adapter on launch | ⏳ not compiled | — |

## 3 Dec 2026 — device build + Demo fixes (Claude, Xcode)

| Item | Status | Evidence |
|---|---|---|
| Device build on Iro.iPhone (iPhone 16, iOS 27.2.1) signed with `carplay-driving-task` + `group.com.obdla.app`, installs and launches | ✅ works on Iro.iPhone (launch only) | `codesign -d --entitlements` on the Debug-iphoneos build; screens not exercised on the phone |
| Render-thread crash in dynamic colour tokens (`tokens_to_swift.py`: `@Sendable` provider, `nonisolated UIColor.init(rgb:)`) | ✅ passes simulator walk-through | iPhone 17 simulator, no crash over two ~10 min sessions |
| Demo car parked in every scenario (speed 0, ~800 rpm idle), same as Android demo; health check runs in Demo | ✅ simulator | iPhone 17 simulator: Normal → "DEMO · Healthy", six checks |
| "Engine Off at Rest" shows Engine off; switching back resumes live (fresh demo session) | ✅ simulator | iPhone 17 simulator |
| Traffic log: no ~60 s freeze (lazy rows, index IDs); demo header `transport=Demo device=Simulated`, real export date | ✅ simulator | iPhone 17 simulator |
| Health check "Run again" + result cleared on Demo scenario change (iOS only; Android on PARITY open list) | ✅ simulator | iPhone 17 simulator: Overheat → "Stop and check", Cooling 119 °C; Charging fault → "Service soon", 11.6 V |
| "Run again" sits under the floating tab bar until scrolled; idle "Ready to check" card shows a HEALTHY badge; cancelling a rerun drops the previous result | open | — |
| Home status line no longer truncated (toolbar item: no shared glass background, natural width) | ✅ simulator | iPhone 17 simulator: "Live · Demo", "Ignition off? · Demo", "Not connected", collapsed title, landscape. Untested: long "Live · Bluetooth LE · <adapter>" may reach the centred inline title when scrolled |
| Fuel gauge "Normal" word + gauge tiles always reserve the status line (all 179×178); Adapter opens on Demo when in Demo; engine-off "Try demo" hidden in Demo | ✅ simulator | iPhone 17 simulator, Demo |
| Antenna button VoiceOver label reads "Cellular Data" (needs "Adapter") | open | — |
| Traffic log header `app=0.1.0` vs Settings version 1.0.0 | open | — |
| CarPlay app opened to nothing: Info.plist CarPlay scene lacked `UISceneClassName = CPTemplateApplicationScene` | ✅ fixed; CP-1/CP-2 pass in CarPlay Simulator with Iro.iPhone (owner screenshot 3 Dec 10:13) | add screenshot to `docs/evidence/` |
| CarPlay Health rows: equal-size row images (rings for Coolant/Battery/Fuel, tinted symbols for Health/Faults), "<verdict> · checked … ago", chevrons on Health and Faults (Faults row opens the Faults tab) | ⏳ built + installed on Iro.iPhone, not yet seen on the car screen | — |
| CarPlay on Lenovo D1 head unit, 2018 Toyota Wigo, live data: Health tab rows aligned (rings for Coolant/Battery, chevrons), health check from the car "Checking… n%" → "Check: Healthy" in ~60 s, Faults tab "No fault codes" | ✅ works on Lenovo D1 + Wigo ([2026-12-03_carplay_d1_wigo_rows_and_healthcheck.md](evidence/2026-12-03_carplay_d1_wigo_rows_and_healthcheck.md)) | Fuel row showed "Not available" (build before the "Not reported by this car" text); Faults tab icons were still the old white style (fixed after, not yet on the phone) |
| CarPlay CP-3, CP-4 (alert), CP-6 (knob), CP-7 (Live Activity), CP-8 (widget) | ❓ not run | owner |

## 3 Dec 2026 — first real-car run on iOS + CarPlay
| Item | Status | Evidence |
|---|---|---|
| ELM327 init → live PIDs on iOS over BLE (`IOS-VLINK`, Wigo) | ✅ | [2026-12-03_phase3_phase5_live_data_carplay_wigo.md](evidence/2026-12-03_phase3_phase5_live_data_carplay_wigo.md) |
| CarPlay on Lenovo D1: Health/Faults tabs, gauge rows, health check from the car | ✅ | same file + 4 stills |
| Fuel level on the Wigo | ⚠ not reported by the car; CarPlay row now says so | same file |
| Background BLE with phone locked (10 min drive), reconnect after force-close, Live Activity on the CarPlay dashboard | ✅ owner-reported 3 Dec | no screenshot / traffic log yet — add one |
| CPAlertTemplate critical alert on the D1 | ⏳ | test with Demo › Overheat |

**Versioning (3 Dec):** internal betas are `MARKETING_VERSION` 0.9.0 with `CURRENT_PROJECT_VERSION` = beta number (1, 2, 3 …); Settings shows "0.9.0-beta.N" (Android style). Apple rejects letters in the version, so "0.9.0-beta1" is display-only. First App Store release: 1.0.0.

## 3 Dec 2026 — device scan and universal-car design
- **BLE UART on the Obdla Link sample (JINXUSOLU JXSL-MIC34LE, ELM327 v2.3): works on this adapter from macOS** (`18F0` / `2AF0` / `2AF1`), evidence `docs/evidence/2026-12-03-device-scan/obd_report.json`. Not from this app.
- First test car via laptop: 34 Mode 01 PIDs, no `012F`/`0110`/VIN, 3 cylinders, 9 ECUs (`obd_full_report.json`, `CAR-CAPABILITY-MAP.md`). Poll rate: unmeasured.
- Universal-car spec `docs/CAPABILITY-MODEL.md`, `docs/VEHICLE-COVERAGE.md`, addenda in the architecture and UI docs, design boards: done.
- **Universal-car Phase 1 (`AutopalCore`): passes fixtures** — `ReadingRegistry`, `Discovery`, `VehicleCapabilities`/`Fingerprint`, `SlotResolver`, `ObdMessages`, `Mode06`, `FreezeFrame`, `VehicleIdentity`, `CodeHistory`, Mode `0A`, `PollScheduler`, `ServiceAllowlist`, `HealthCheck` (rows 2 & 6), `SimulatedElm327Transport` (`noFuelLevelNoVin`, `codesCleared`), `petrol-can11-nofuel-novin.elm` + 15 new PID vectors (`swift test --package-path AutopalCore`: 71 tests across 16 suites pass; `scripts/check-guardrails.sh` passed).
- **Universal-car Phase 2 (app, CarPlay, widgets, Live Activity): works on Lenovo D1 + Wigo (`dd3319d`) for CarPlay Slot 4 adaptation, Health Check, and iPhone `More readings`** ([2026-12-03_universal_car_d1_wigo.md](evidence/2026-12-03_universal_car_d1_wigo.md)) — CarPlay row 4 adapted to `Intake air` (`33 °C · Normal`) instead of `"Fuel · Not available"`, CarPlay Health row triggered `Checking… 23%` while live rows updated, and iPhone `More readings` displayed 17 live/diagnostic car PIDs over BLE (`Distance since codes cleared 7,938 km`, trims, pressures, catalyst temps). **Still unverified:** `FaultDetail` / misfire counters on real DTCs, `CP-3` / `CP-4` / `CP-6` / `CP-7` / `CP-8`, iPhone Duo/iPad layouts, and non-Wigo cars.
- **Universal-car Phase 3 (transport + OBD device verification): live BLE works on Wigo (`dd3319d`)** ([2026-12-03_universal_car_d1_wigo.md](evidence/2026-12-03_universal_car_d1_wigo.md)) — connected `Live · Bluetooth LE` on `Iro.iPhone` using `BleCandidatesRegistry` + `BleScanner` / `BleTransport` `ATZ -> ELM327` pipe verification. **Still unverified:** exported `TrafficLogView` log (`T-iBLE-2` / `T-iPERF-1`), multi-adapter / Android-replug matrix (`T-iBLE-6`), and Wi-Fi (`T-iWIFI-1`).

## 3 Dec 2026 — universal-car real-car + Lenovo D1 head unit test (`dd3319d`)

| Item | Status | Evidence |
|---|---|---|
| CarPlay Health tab (`CP-2`, `CP-10`): Slot 4 adapted to `Intake air · 33 °C · Normal` (no `012F` fuel PID on Wigo) alongside `Coolant` (`51 °C · Warming up`) and `Battery` (`14.0 V · Charging`) | ✅ works on Lenovo D1 + Wigo | [2026-12-03_universal_car_d1_wigo.md](evidence/2026-12-03_universal_car_d1_wigo.md) + `2026-12-03_universal_carplay_d1_intake_air.jpg` |
| CarPlay Health Check started from Lenovo D1 (`Checking… 23%`) with live `Coolant` (`56 °C`) / `Battery` / `Intake air` updates | ✅ works on Lenovo D1 + Wigo | [2026-12-03_universal_car_d1_wigo.md](evidence/2026-12-03_universal_car_d1_wigo.md) (7 s clip) |
| iPhone `Live · Bluetooth LE` + `More readings` (17 real PIDs incl. trims, pressures, catalyst temps, `Distance since codes cleared 7,938 km`) | ✅ works on Iro.iPhone + Wigo | [2026-12-03_universal_car_d1_wigo.md](evidence/2026-12-03_universal_car_d1_wigo.md) + `2026-12-03_universal_iphone_more_readings.png` |
| Exported `TrafficLogView` (`T-iBLE-2` / `T-iPERF-1`), `CP-3`, `CP-4` alert, `CP-6` knob, `CP-7` Live Activity, `CP-8` widget | ⏳ pending | — |
