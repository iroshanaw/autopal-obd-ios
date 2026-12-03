# Reconstructed from a laptop BLE scan, not an app traffic log.
# Source: docs/evidence/2026-12-03-device-scan/obd_full_report.json (scripts/obd_full_scan.py pass 1, engine idling, 3 Dec 2026).
# Car: petrol, 3 cylinders, ISO 15765-4 CAN 11-bit 500k, no fuel level (012F), no MAF (0110), VIN not programmed (all FF).
# Adapter: ELM327 v2.3 clone over BLE UART.
#
# Replies marked "scan" are copied byte for byte from the report (the scan ran with spaces on, so they keep them;
# the parsers ignore spaces). Replies marked "SYNTHESISED" are not in the report and were built for this fixture:
#   - the 0100/0120/0140, 0900, 06xx and 02xx00 bitmap replies (rebuilt from the report's supported lists),
#   - the ATZ echo, AT OK replies and ATDPN (the report has ATI "ELM327 v2.3" and ATDP "AUTO" only),
#   - the headers-on 0100 reply (assumes only the engine, 7E8, answers the functional request) [Guessing],
#   - the 010C0D multi-PID reply (built from the single 010C and 010D replies) [Guessing].
# Only Mode 01/02/03/06/07/09/0A and AT traffic. No manufacturer requests.
@name   Petrol CAN 11-bit car without fuel level, MAF or VIN (reconstructed from the 3 Dec 2026 scan)
@cycles 5
@expect phase LIVE
@expect adapterVersion ELM327 v2.3
@expect protocol A6
@expect isCan true
@expect vin null
@expect supported 04,05,06,07,0B,0C,0D,0E,0F,11,1F,21,30,31,33,3C,3E,42,44,45,49,4D,4E,51
@expect neverSent 012F,0110,015C,0146,010A,04
@expect milOn false
@expect storedDtcs -
@expect pendingDtcs -
@expect permanentDtcs -
@expect incomplete -
@expect reading RPM 802.25 0.01
@expect reading COOLANT_TEMP 93 0
@expect reading INTAKE_TEMP 49 0
@expect reading CONTROL_MODULE_VOLTAGE 13.925 0.001
@expect value distance_since_clear 7934 0
@expect value warmups_since_clear 255 0
@expect value cat_temp_b1s1 455.7 0.01
@expect slot ENGINE rpm Engine
@expect slot COOLANT coolant Coolant
@expect slot BATTERY module_voltage Battery
@expect slot FUEL intake_air Intake air
@expect notReported fuel_level,maf
@expect cylinders 3
@expect ecuName ECM-EngineControl
@expect calibrationIds 97R13400,A2001000,D42HC42
@expect multiPid true
@expect discoveryComplete true
@expect allowedOnly -

[init]
# SYNTHESISED: reset with echo on, then the usual OK replies.
TX ATZ
RX ATZ\r\r\rELM327 v2.3
TX ATE0
RX ATE0\rOK
TX ATL0
RX OK
TX ATS0
RX OK
TX ATH0
RX OK
TX ATAT1
RX OK
TX ATSP0
RX OK
# scan: ATRV
TX ATRV
RX 14.1V
# SYNTHESISED bitmap from mode01_supported: BE 3E A8 13 -> 01,03-07, 0B-0F, 11,13,15, 1C,1F, 20 (next range)
TX 0100
RX SEARCHING...\r41 00 BE 3E A8 13
# SYNTHESISED: CAN 11-bit 500k, automatic
TX ATDPN
RX A6
# SYNTHESISED: 90 05 B0 15 -> 21,24, 2E,30, 31,33,34, 3C,3E, 40 (next range)
TX 0120
RX 41 20 90 05 B0 15
# SYNTHESISED: 5A DC 80 00 -> 42,44,45,47, 49,4A,4C,4D,4E, 51; no next range
TX 0140
RX 41 40 5A DC 80 00
# scan: VIN not programmed, 17 x FF -> absent
TX 0902
RX 014\r0: 49 02 01 FF FF FF\r1: FF FF FF FF FF FF FF\r2: FF FF FF FF FF FF FF
# scan: MIL off, 0 codes; spark; catalyst, O2, O2 heater, EGR available; all complete
TX 0101
RX 41 01 00 07 E1 00
# scan
TX 03
RX 43 00
TX 07
RX 47 00

[live]
# ---- scan: Mode 01 values (engine idling)
0101 => 41 01 00 07 E1 00
0103 => 41 03 02 00
0104 => 41 04 67
0105 => 41 05 85
0106 => 41 06 81
0107 => 41 07 82
010B => 41 0B 21
010C => 41 0C 0C 89
010D => 41 0D 00
010E => 41 0E 82
010F => 41 0F 59
0111 => 41 11 2B
0113 => 41 13 03
0115 => 41 15 80 FF
011C => 41 1C 06
011F => 41 1F 02 41
0121 => 41 21 00 00
0124 => 41 24 80 69 6A 4E
012E => 41 2E 00
0130 => 41 30 FF
0131 => 41 31 1E FE
0133 => 41 33 5C
0134 => 41 34 80 69 80 02
013C => 41 3C 13 5D
013E => 41 3E 08 46
0142 => 41 42 36 65
0144 => 41 44 80 00
0145 => 41 45 00
0147 => 41 47 7D
0149 => 41 49 29
014A => 41 4A 51
014C => 41 4C 2B
014D => 41 4D 00 00
014E => 41 4E 4F 80
0151 => 41 51 01
# ---- scan: codes
03 => 43 00
07 => 47 00
0A => 4A 00
# ---- adapter: scan ATIGN; SYNTHESISED OK replies for the headers toggle
ATIGN => ON
ATRV => 14.1V
ATH1 => OK
ATH0 => OK
# SYNTHESISED [Guessing]: headers-on 0100; only the engine (7E8) answers
0100 => 7E8 06 41 00 BE 3E A8 13
# SYNTHESISED [Guessing]: multi-PID probe built from the single 010C and 010D replies
010C0D => 41 0C 0C 89 0D 00
# ---- Mode 09: SYNTHESISED bitmap 54 40 00 00 -> 02,04,06,0A; scan replies
0900 => 49 00 54 40 00 00
0904 => 033\r0: 49 04 03 39 37 52\r1: 31 33 34 30 30 00 00\r2: 00 00 00 00 00 00 41\r3: 32 30 30 31 30 30 30\r4: 00 00 00 00 00 00 00\r5: 00 44 34 32 48 43 34\r6: 32 00 00 00 00 00 00\r7: 00 00 00 00 00 00 00
0906 => 00F\r0: 49 06 03 82 63 F8\r1: C8 9E 70 53 FB F0 5A\r2: 8D 50 00 00 00 00 00
090A => 017\r0: 49 0A 01 45 43 4D\r1: 00 2D 45 6E 67 69 6E\r2: 65 43 6F 6E 74 72 6F\r3: 6C 00 00 00 00 00 00
# ---- Mode 06: SYNTHESISED bitmaps from mode06_supported (01,02,21,81,A1-A4); scan test records
0600 => 46 00 C0 00 00 01
0620 => 46 20 80 00 00 01
0640 => 46 40 00 00 00 01
0660 => 46 60 00 00 00 01
0680 => 46 80 80 00 00 01
06A0 => 46 A0 F0 00 00 00
0601 => 013\r0: 46 01 8E 0B 00 00\r1: 00 00 00 00 01 91 8D\r2: 00 00 00 00 00 00 00
0602 => 013\r0: 46 02 08 0B 00 00\r1: 00 00 00 00 02 8F 86\r2: 00 00 00 00 00 00 00
0621 => 00A\r0: 46 21 A9 86 00 00\r1: 00 00 00 00 00 00 00
0681 => 025\r0: 46 81 81 85 00 00\r1: 00 00 00 00 81 85 84\r2: 00 00 00 00 00 00 81\r3: 86 84 00 00 00 00 00\r4: 00 81 87 84 00 00 00\r5: 00 00 00 00 00 00 00
# Misfire MIDs: A1 = all cylinders, A2-A4 = cylinders 1-3. TID 0B (last 10 drives) = 0, TID 0C (this drive) = 0.
06A1 => 013\r0: 46 A1 0B 24 00 00\r1: 00 00 FF FF A1 0C 24\r2: 00 00 00 00 FF FF 00
06A2 => 013\r0: 46 A2 0B 24 00 00\r1: 00 00 FF FF A2 0C 24\r2: 00 00 00 00 FF FF 00
06A3 => 013\r0: 46 A3 0B 24 00 00\r1: 00 00 FF FF A3 0C 24\r2: 00 00 00 00 FF FF 00
06A4 => 013\r0: 46 A4 0B 24 00 00\r1: 00 00 FF FF A4 0C 24\r2: 00 00 00 00 FF FF 00
# ---- Mode 02 frame 0: SYNTHESISED bitmaps from mode02_supported; scan: no code stored the frame
020000 => 42 00 00 7E 3E 88 03
022000 => 42 20 00 10 05 B0 15
024000 => 42 40 00 5A D4 80 00
020200 => 42 02 00 00 00
