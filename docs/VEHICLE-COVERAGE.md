# Vehicle coverage — every OBD-II car, worldwide (shared by Android and iOS)

**Goal:** Autopal works on any car that speaks standard OBD-II / EOBD / JOBD, and on every other car it fails *clearly* (a plain explanation, never a crash, hang or wrong number). The first test car is not the target.
**How (3 Dec):** no per-car code. Everything that differs between cars comes from discovery or shared data files (CAPABILITY-MODEL.md).
**Promise to users (store text, Welcome screen):** "Works with most petrol, diesel and hybrid cars that have an OBD-II port. Electric cars show limited data."

## 1. Which cars speak OBD-II (approximate, check per market before claiming)
| Region | Petrol | Diesel | Confidence |
|---|---|---|---|
| USA | 1996+ | 1997+ (light duty) | [Certain] |
| EU (EOBD) | 2001+ | 2004+ | [Certain] |
| Canada | 1998+ | — | [Likely] |
| Australia / NZ | ~2006+ | ~2007+ | [Likely] |
| Japan (JOBD / J-OBD II) | ~2008+ (earlier cars often have the socket but a proprietary protocol) | ~2008+ | [Likely] |
| China (CN-OBD) | ~2008+ | later | [Likely] |
| India | BS-IV (2017+) partially, BS6 (2020+) full | same | [Likely] |
| Sri Lanka, other import markets | Depends on the **origin** market of each car (EU/JP/US rules above) | same | [Likely] |
**Out of scope:** heavy trucks and buses (SAE J1939), most motorcycles (separate standards), pre-standard cars.
**Electric vehicles:** OBD-II emissions PIDs are not required [Likely]; most EVs answer `0100` with few or no engine PIDs and keep battery data in manufacturer-specific PIDs. v1 shows what the car reports (often only voltage, speed, faults) and says so; EV battery data is a later enhanced profile.

## 2. What the design already handles (both apps)
| Variation | How | Where |
|---|---|---|
| All five OBD-II protocols: CAN 11/29-bit at 500/250 kbit, ISO 15765; ISO 14230 KWP2000; ISO 9141-2; SAE J1850 PWM/VPW | `ATSP0` automatic search, long first timeout (15 s on K-Line), protocol remembered per car fingerprint | ARCHITECTURE §5.3 |
| Different supported readings per car | `0100/0120/0140/0160` bitmaps; unsupported readings hidden, never shown as 0; **adaptive slots** and "Not reported by this car" line | CAPABILITY-MODEL §4, UI §1 |
| Missing fuel level / MAF (seen on the first test car) | Slot 4 falls back to Intake air → Outside; fuel alerts off; fuel-use features wait for a MAP path | CAPABILITY-MODEL §4 |
| Multi-ECU replies (engine + transmission + hybrid ECU) | Headers handling, response-count hint only for Mode 01; vectors include multi-ECU | §5.4, TESTING vectors |
| CAN vs non-CAN fault layouts | Separate DTC parsers; fixtures for both | §5.6 |
| Diesel vs petrol | Readiness bit 3 (compression), fuel type from PID 0x51 or the user, redline 4500 vs 6500 default | §5.7, §6.2 |
| No VIN (pre-2005, some regions, **and the first test car**) | Car keyed by **fingerprint**; user names the car; VIN only prefills | CAPABILITY-MODEL §2.3, Setup step 4 |
| Misfire counters exist on some cars, not others | Mode 06 bitmap decides; Health check row 6 falls back to "Sensors live" | CAPABILITY-MODEL §5 |
| Socket present, car not answering | `NO_ECU` state with the ignition hint and troubleshooting | Engine off screen, setup error |
| Units | °C/°F, km/mi, kPa/psi from region; core stays metric | Settings |
| Battery voltage when the car doesn't report it | `ATRV` from the adapter | §6.2 |
| Different BLE adapters | `ble_candidates.json` + heuristic + `ATZ` confirmation | ARCHITECTURE §4.4 |

## 3. Gaps to close before claiming "worldwide"
| Gap | Risk | Action | Owner |
|---|---|---|---|
| No real recordings for J1850 (older US Ford/GM), ISO 14230 KWP, CAN 29-bit, CAN 250 kbit | Parser or timing bugs only those cars hit | Collect logs (§4); add each as an `.elm` fixture with `autopal-elm-fixture` | Field testers |
| Hybrids: engine stops at lights | False "battery low" / "not charging" alerts | Hybrid gating in AlertEngine: ignore RPM-based rules while speed > 0 and RPM = 0; needs a Prius/Aqua log first | Dev + mechanical engineer |
| EVs | Empty dashboard looks broken | "This car shares limited data" message when < 4 standard readings; verdict from faults + voltage only | Design + dev |
| Thresholds for diesel, turbo, high-altitude, hot-climate cars | False coolant/charging alerts | Mechanical engineer review per fuel type and climate; thresholds stay per-profile | Mechanical engineer |
| Code-history and misfire thresholds | False "cleared recently" / misfire flags | Engineer review of CAPABILITY-MODEL §5 rules | Mechanical engineer |
| Clone adapters (many ELM327 clones lie about v1.5/v2.1) | Commands unsupported, garbled replies | `clone_quirks.elm` exists; add every new clone that fails | Dev |
| Poll rate per adapter | Laggy Engine gauge | Measure on each adapter in the matrix (§4 row 10) | Field testers |
| Store claims | Refunds, bad reviews | Store text = §0 promise; a public "tested cars" list from evidence logs only | Product |

## 4. Test matrix (minimum before a public release; one exported log each in docs/evidence/)
| # | Category | Protocol | Example cars (any one) | Status |
|---|---|---|---|---|
| 1 | Modern petrol, small | CAN 11-bit 500k | Toyota Wigo/Vitz/Yaris, Suzuki Swift/Wagon R, Honda Fit/Jazz, VW Polo | **Logged 3 Dec** (first test car: no fuel level, no MAF, no VIN, 3 cylinders, 9 ECUs) |
| 2 | Modern diesel | CAN 11-bit 500k | Toyota Hilux, VW Golf TDI, Ford Ranger, Mahindra/Tata diesel | ☐ |
| 3 | Hybrid | CAN 11-bit 500k | Toyota Prius/Aqua, Honda Vezel/Fit hybrid | ☐ |
| 4 | European petrol | CAN 11-bit 500k or 29-bit | VW/Skoda/Audi, Peugeot/Renault, BMW, Mercedes | ☐ |
| 5 | CAN 29-bit | CAN 29-bit 500k | Some GM, Mazda and Kia/Hyundai models [Guessing which; confirm by the protocol shown in Adapter] | ☐ |
| 6 | US older | SAE J1850 PWM (Ford) or VPW (GM), pre-2008 | Ford F-150 / Focus 2000–2007, Chevrolet 2000–2007 | ☐ |
| 7 | Asian older | ISO 9141-2 or ISO 14230 KWP | Toyota/Nissan/Honda/Hyundai 2000–2007 (EU/Asia-market) | ☐ |
| 8 | Not OBD-II | none (proprietary) | Pre-2005 JDM import with a 16-pin socket → must show `NO_ECU` cleanly | ☐ |
| 9 | Electric | CAN | Nissan Leaf, BYD, Tesla (if accessible), Hyundai Kona EV → "limited data" message, no crash | ☐ |
| 10 | Adapters | — | Obdla Link (JINXUSOLU sample: BLE pipe confirmed 3 Dec, rate unmeasured), one cheap v1.5 clone, one Wi-Fi adapter, one genuine-chip adapter (e.g. OBDLink/Vgate) | 1 of 4 |

Each row passes when: setup reaches "Connected" (or the right clear error), Home shows only real readings with the right slot substitutes, faults read correctly, a 10-minute drive has no false alerts, and the traffic log is saved.

## 5. How to get the logs without owning 10 cars
- Friends, family, a local garage: the app's Settings › Data › Traffic log › Share is designed for this. Until the app is ready, `obd_full_scan.py` (laptop) collects the same evidence.
- A beta (TestFlight / Play internal testing) with an in-app "Send compatibility report" (opt-in, VIN replaced by a sample before it becomes a fixture, no location). The report is the `VehicleCapabilities` value plus the traffic log.
- Each log → `autopal-elm-fixture` → a new fixture in **both** repos (fixtures are shared), so a bug fixed for one car stays fixed on both platforms.

## 6. What changes in the apps
1. **Adaptive slots + not-reported line** (Home, car screens, widgets) — CAPABILITY-MODEL §4. Replaces the earlier "limited-data message" idea for most cars; the limited-data message stays for cars with fewer than 4 standard readings (EVs).
2. **Protocol name in plain words** in Adapter, Vehicle details and Traffic log ("CAN 11-bit · 500 kbit/s", "K-Line ISO 9141") so testers can fill the matrix.
3. **Hybrid gating** in AlertEngine (after a hybrid recording exists).
4. **Store and Welcome text** = the promise at the top of this file.
5. **Fingerprint key, code history, misfire counters, freeze frame, engine identity** — CAPABILITY-MODEL §2.3, §5.
