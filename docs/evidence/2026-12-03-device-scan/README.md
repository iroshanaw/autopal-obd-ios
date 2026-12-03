# Device scan, 3 Dec 2026 (evidence)

First live session with the Obdla Link sample (JINXUSOLU JXSL-MIC34LE, `ELM327 v2.3`) on the first test car, from a MacBook over BLE (bleak), engine idling. Not from either app.

| File | What |
|---|---|
| `obd_report.json` | `scripts/obd_probe.py`: BLE GATT map, confirmed UART pipe (`18F0` / RX `2AF0` / TX `2AF1`), 34 Mode 01 PIDs read once, VIN, DTCs |
| `obd_full_report.json` | `scripts/obd_full_scan.py` pass 1: BLE characteristics, adapter AT commands, Modes 01/02/06/09/03/07/0A, 9 ECUs with KWP identifiers and data blocks |
| `BLE-VALIDATION.md` | Adapter and UART findings |
| `CAR-CAPABILITY-MAP.md` | What this car reports, ECU list, manufacturer leads (not for hard-coding) |

Status words (AGENTS.md honesty rules): the BLE UART pipe **works on this adapter from macOS**. Nothing here shows that either app works on this car.
To turn `obd_full_report.json` into an `.elm` fixture, see the prompt for `petrol-can11-nofuel-novin.elm` (CAPABILITY-MODEL.md §8).
