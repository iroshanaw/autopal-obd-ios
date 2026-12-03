# Car capability map — first test car (full scan 2026-12-03)

Source: `scripts/obd_full_scan.py` pass 1 (engine idling), raw report `obd_full_report.json` in this folder. Write probe and live log NOT run (owner decision: no write probe).
Car: Toyota-diagnostic platform (Daihatsu-built, Wigo-class), petrol, **3-cylinder** (Mode 06 misfire MIDs A2–A4 only), CAN 11-bit 500k.
This is evidence for one car. Nothing here may be hard-coded in the apps (CAPABILITY-MODEL.md §0); manufacturer leads become enhanced-profile data only after they work on ≥ 2 cars of the same platform.

## ECUs found (11-bit normal addressing)
| Addr → reply | Likely module | ID (1A 81 / 84) | Data blocks (KWP 21) | Confidence on module |
|---|---|---|---|---|
| 7E0 → 7E8 | Engine ECM ("ECM-EngineControl") | Z071 | 45 | [Certain] |
| 7E1 → 7E9 | Transmission | Z071 | 21 | [Likely] |
| 7B0 → 7B8 | ABS / VSC (Bosch, block A7 = "D74A10201BOSCH") | Z790 | 46 | [Certain] |
| 7C0 → 7C8 | Combination meter (instrument cluster) | X190 / 26103980000 | 19 | [Likely] |
| 780 → 788 | Airbag (SRS) | Z880 / BZ8800537A1 | 70 | [Likely] |
| 7A1 → 7A9 | Power steering (EPS) or steering angle | Z820 / A6134770 | 33 | [Guessing] |
| 754 → 75C | Unknown (body/immobiliser?) | ZT90 / ZT90K4011P | 28 | [Guessing] |
| 786 → 78E | Unknown (A/C or keyless?) | Z030 / 2YPBF | 15 | [Guessing] |
| 7F1 → 7F9 | Unknown; answers NRC 13 to everything | — | 0 | [Guessing] |
Body ECUs behind gateway 750 (extended addressing) not scanned yet → `--ext-scan`.

## Standard OBD (engine)
- Mode 01: 34 PIDs (no MAF, no fuel pressure, no fuel level). Mode 02 freeze frame: empty (no DTC). Mode 03/07/0A: no codes.
- Mode 06: O2 (01, 02), catalyst (21), EVAP/other (81), misfire general + cyl 1–3 (A1–A4): **0 misfires** current and last-10-cycle average.
- Mode 09: VIN not programmed (all FF). 3 calibration IDs: `97R13400`, `A2001000`, `D42HC42`; 3 CVNs; ECU name `ECM-EngineControl`.

## Leads for missing gauges (need confirmation against the dashboard)
| Want | Candidate | Raw | Decoded guess | Confidence |
|---|---|---|---|---|
| Fuel level | 7C0 `2129` (Toyota meter convention A/2 litres) | 33 | **25.5 L** | [Likely] — confirm vs fuel gauge |
| Odometer | 7C0 `21D7` 3-byte or `21BA` last 2 bytes | 02 12 40 / 37 42 | 135,744 or 14,146 km | [Guessing] — confirm vs odometer |
| Engine block 01 | 7E0 `2101` | packs Mode 01 values (bytes `1e fe` = distance since clear) | — | [Certain] mirror |
Other ECU blocks are undecoded: decode by correlation with a driving log (`--log`).

## Fault codes beyond the engine
KWP 18 and UDS 19 are not supported on any ECU. Toyota uses service **13** (and OBD `03` sent physically); added to the scan; airbag/ABS/meter codes not read yet.

## Dongle
- Firmware 1.1.6 (2025-11-25), HW 2.1, serial 4142869AC1B0, `ELM327 v2.3`, not STN (STI → ?). ATCS/ATIGN/ATPPS work.
- Writable BLE characteristics besides the UART: `bef8d6c9…` (service e7810a71…73ae…) and `FF15` (reads "JXSL") — [Likely] vendor config/OTA channels. Never written by the apps.

## Not yet known
1. Polling rate (pass 2 `--log 120`, engine idling) and decoding of manufacturer blocks (`--log` while driving).
2. Body ECUs on 750 extended addressing → `--ext-scan`.
3. Write/control services: deliberately not probed.
