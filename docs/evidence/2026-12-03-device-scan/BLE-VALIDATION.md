# BLE hardware validation — first live car read (2026-12-03)

Source: `obd_probe.py` and `obd_full_scan.py` run on macOS (bleak), engine idling. Raw reports: obd_report.json, obd_full_report.json.

## Adapter (the "Obdla Link" sample)
| Item | Result | Confidence |
|---|---|---|
| Advertised name (to macOS) | `IOS-Vlink` | [Certain] |
| Device Info manufacturer / model | `JINXUSOLU` / `JXSL-MIC34LE` — **not Vgate** | [Certain] for the strings; [Likely] OEM/clone module, not a genuine Vgate iCar Pro 2S |
| Firmware / hardware / serial | 1.1.6 (2025-11-25) / 2.1 / 4142869AC1B0 | [Certain] |
| ELM firmware string | `ELM327 v2.3`; `AT@1` works, `AT@2` → `?`, not STN (`STI` → `?`); `ATRV`, `ATCS`, `ATIGN`, `ATPPS` work | [Certain] |
| **UART pipe (confirmed by ATZ round trip)** | Service `000018f0-…`, **TX (write) `00002af1-…`**, **RX (notify/indicate) `00002af0-…`** | [Certain] for IOS-Vlink; [Likely] same on ANDROID-VLINK (same service set seen earlier in nRF Connect) — confirm once on Android |
| Other services | `e7810a71-73ae-499d-8c15-faa9aef0c3f2` (single char `bef8d6c9…`, R/W/notify; did not answer ATZ — vendor channel; note: NOT the `73f4-…` UUID in the old context doc); `0xFF12` (`FF15` reads "JXSL", writable — vendor) | [Certain] |
| Early "connects then drops after 3–4 s" | Seen first, then clean runs succeeded; cause not isolated (OS pairing / phone grabbing the link are the suspects) | [Guessing] |

## Car (first test car; protocol `A6`)
- Protocol: ISO 15765-4 CAN 11-bit 500 kbit. Fuel type PID 51 = 01 (petrol). Speed-density engine (MAP present, no MAF). 3 cylinders (Mode 06).
- VIN (09 02): ECU answers with all `FF` → **no VIN from this car**; manual car naming path is required.
- DTCs: none stored, pending or permanent. MIL off. Readiness (0101 = `00 07 E1 00`): catalyst, O2 sensor, O2 heater, EGR supported and all complete.
- 34 Mode-01 PIDs supported: 01 03 04 05 06 07 0B 0C 0D 0E 0F 11 13 15 1C 1F 21 24 2E 30 31 33 34 3C 3E 42 44 45 47 49 4A 4C 4D 4E 51.

## Core 9 gauges on this car
| PID | Gauge | Supported | Idle value |
|---|---|---|---|
| 010C | RPM | Yes | 812 rpm |
| 010D | Speed | Yes | 0 km/h |
| 0105 | Coolant | Yes | 79 °C |
| 0111 | Throttle | Yes | 16.9 % (absolute; idle offset normal) |
| 0142 | Module voltage | Yes | 13.9 V (ATRV 13.8 V) |
| 0110 | MAF | **No** | MAP 010B (32 kPa) available |
| 010A | Fuel pressure | **No** | — |
| 010F | Intake air temp | Yes | 48 °C |
| 012F | Fuel level | **No** | — |
| Mode 03 | DTCs | Yes | none |

## Consequences (updated 3 Dec for the universal-app rule)
1. Step 1 (BLE UART) is unblocked. The pipe goes into `ble_candidates.json` as a candidate row; auto-discovery + `ATZ` confirmation stays the mechanism. **Nothing is hard-coded** (CAPABILITY-MODEL §7).
2. Fuel level and MAF cannot be assumed: the gauge set is driven by the 0100 bitmaps (adaptive slots, CAPABILITY-MODEL §4).
3. Hardware sourcing: the sample is not a Vgate-branded module. Decide whether JINXUSOLU is the actual ODM for production or order a genuine unit for comparison.
4. Decoders added to `readings.json` (not code): catalyst temp `((A*256+B)/10)-40`, 0101 readiness, 0103 fuel system, 0151 fuel type, 0144 commanded λ `(A*256+B)*2/65536`.
5. The app writes only to `2AF1`; the two vendor writable characteristics are never written.
