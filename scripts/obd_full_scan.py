#!/usr/bin/env python3
"""
Autopal OBD FULL SCAN — map everything the dongle + car can do.

  python obd_full_scan.py                      # engine idling: all READ discovery (~6-10 min)
  python obd_full_scan.py --log 300            # + log all live PIDs for 300 s (do this while driving)
  python obd_full_scan.py --write-probe        # ENGINE OFF, ignition ON: also map write/control services

What it never does:
  * never sends OBD Mode 04 (clear codes)
  * never sends a complete write/control/reset/routine request
  * --write-probe sends each service ID as ONE byte with no parameters. A compliant ECU
    rejects that before executing ("incorrect length", NRC 0x13), which proves the service
    exists without running it. It refuses to run if RPM > 0.
  * never writes to the dongle's EEPROM (no AT@3, no ATPP xx SV/ON) or its BLE config channel.

Output: obd_full_report.json (saved after every phase) and obd_live_log.csv (with --log).
"""
import argparse, asyncio, csv, json, re, sys, time
from pathlib import Path
from bleak import BleakScanner, BleakClient

TX = "00002af1-0000-1000-8000-00805f9b34fb"
RX = "00002af0-0000-1000-8000-00805f9b34fb"
REPORT = Path("obd_full_report.json")
R = {"time": time.strftime("%Y-%m-%d %H:%M:%S")}
def save(): REPORT.write_text(json.dumps(R, indent=2, default=str))

NRC = {0x10:"generalReject",0x11:"serviceNotSupported",0x12:"subFunctionNotSupported",
       0x13:"incorrectLength",0x14:"responseTooLong",0x21:"busyRepeat",0x22:"conditionsNotCorrect",
       0x24:"sequenceError",0x31:"requestOutOfRange",0x33:"securityAccessDenied",0x35:"invalidKey",
       0x78:"responsePending",0x7E:"subFnNotSupportedInSession",0x7F:"serviceNotSupportedInSession"}

READ_SERVICES = {0x13:"KWP readDTC (Toyota)",0x18:"KWP readDTCByStatus",0x19:"UDS readDTCInformation",0x1A:"KWP readEcuId",
                 0x21:"KWP readDataByLocalId",0x22:"UDS/KWP readDataByIdentifier",
                 0x23:"readMemoryByAddress",0x3E:"testerPresent"}
WRITE_SERVICES = {0x10:"diagnosticSessionControl",0x11:"ecuReset",0x14:"clearDiagnosticInfo",
                  0x27:"securityAccess",0x28:"communicationControl",0x2C:"dynamicallyDefineId",
                  0x2E:"writeDataByIdentifier (UDS)",0x2F:"ioControlById (UDS actuator test)",
                  0x30:"ioControlByLocalId (KWP actuator test)",0x31:"routineControl / startRoutine",
                  0x32:"KWP stopRoutine",0x33:"KWP requestRoutineResults",0x34:"requestDownload (flash)",
                  0x35:"requestUpload",0x36:"transferData",0x37:"requestTransferExit",
                  0x3B:"KWP writeDataByLocalId (coding/config)",0x3D:"writeMemoryByAddress",
                  0x85:"controlDTCSetting",0x86:"responseOnEvent"}

UDS_IDS = {0xF180:"boot sw id",0xF181:"app sw id",0xF186:"active session",0xF187:"spare part no",
           0xF188:"ecu sw no",0xF189:"ecu sw version",0xF18A:"supplier id",0xF18B:"manufacture date",
           0xF18C:"ecu serial",0xF190:"VIN",0xF191:"ecu hw no",0xF192:"supplier hw no",
           0xF193:"supplier hw ver",0xF194:"supplier sw no",0xF195:"supplier sw ver",
           0xF197:"system name",0xF19E:"odx file"}

class Elm:
    def __init__(self, c): self.c, self.buf, self.ev = c, "", asyncio.Event()
    def on(self, _h, d):
        self.buf += d.decode("ascii", errors="ignore")
        if ">" in self.buf: self.ev.set()
    async def raw(self, s):
        b = (s + "\r").encode()
        for i in range(0, len(b), 20):
            await self.c.write_gatt_char(TX, b[i:i+20], response=False)
    async def cmd(self, s, t=3.0):
        self.buf = ""; self.ev.clear(); await self.raw(s)
        try: await asyncio.wait_for(self.ev.wait(), t)
        except asyncio.TimeoutError: pass
        out = self.buf.replace(">", "").replace("\r", "\n")
        return [l.strip() for l in out.split("\n") if l.strip() and l.strip() != s]

def hexes(lines):
    r = []
    for l in lines:
        l = re.sub(r"^[0-9A-F]:", "", l.upper().replace(" ", ""))
        if re.fullmatch(r"[0-9A-F]+", l): r.append(l)
    return r

EXT = False
def isotp(lines, rx):
    """Reassemble one ISO-TP message from header-on lines whose ID == rx. Returns bytes or None."""
    data, total = b"", None
    for h in hexes(lines):
        if not h.startswith(rx) or len(h) < len(rx) + 2: continue
        b = bytes.fromhex(h[len(rx):][: (len(h)-len(rx))//2*2])
        if EXT and b and b[0] == 0xF1: b = b[1:]
        if not b: continue
        t = b[0] >> 4
        if t == 0: return b[1:1+(b[0] & 0xF)]
        if t == 1: total = ((b[0] & 0xF) << 8) | b[1]; data = b[2:]
        elif t == 2 and total is not None: data += b[1:]
    return data[:total] if total else None

def bitmap(lines, hdr, base):
    m = 0
    for h in hexes(lines):
        i = h.find(hdr)
        if i >= 0 and len(h) >= i+len(hdr)+8: m |= int(h[i+len(hdr):i+len(hdr)+8], 16)
    return [base+b+1 for b in range(32) if m & (1 << (31-b))], m

def classify(resp, sid):
    if not resp: return "no response"
    if resp[0] == sid + 0x40: return "SUPPORTED (positive response)"
    if resp[0] == 0x7F and len(resp) >= 3:
        n = resp[2]
        if n == 0x11: return "not supported"
        if n == 0x7F: return f"SUPPORTED in another session (NRC 7F)"
        return f"SUPPORTED (NRC {n:02X} {NRC.get(n,'')})"
    return f"? {resp.hex(' ')}"

async def target(e, tx):
    rx = f"{int(tx,16)+8:03X}"
    await e.cmd(f"ATSH{tx}"); await e.cmd(f"ATCRA{rx}")
    return rx

async def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--name", default="VLINK")
    ap.add_argument("--log", type=int, default=0, help="seconds of live logging of all Mode 01 PIDs")
    ap.add_argument("--write-probe", action="store_true", help="map write/control services (ENGINE OFF)")
    ap.add_argument("--skip-ecu-scan", action="store_true")
    ap.add_argument("--ext-scan", action="store_true", help="also scan Toyota body ECUs behind 750 (extended addressing)")
    ap.add_argument("--known-ecus", default="754,780,786,7A1,7B0,7C0,7E0,7E1,7F1",
                    help="ECUs to use when --skip-ecu-scan is set")
    a = ap.parse_args()

    dev = await BleakScanner.find_device_by_filter(
        lambda d, ad: a.name.upper() in (d.name or ad.local_name or "").upper(), timeout=10)
    if not dev: sys.exit("Dongle not found (ignition ON? phones' Bluetooth off?)")
    print(f"Connecting to {dev.name}")
    async with BleakClient(dev, disconnected_callback=lambda c: print("!! disconnected")) as c:
        # ---------- Phase 0: dongle BLE surface (read-only) ----------
        print("\n[0] Dongle BLE characteristics (read-only)")
        R["ble"] = {}
        for s in c.services:
            for ch in s.characteristics:
                entry = {"service": s.uuid, "props": ch.properties}
                if "read" in ch.properties:
                    try:
                        v = await c.read_gatt_char(ch)
                        entry["value_hex"] = v.hex(" "); entry["value_ascii"] = v.decode("ascii", "replace")
                    except Exception as ex: entry["error"] = str(ex)
                if {"write", "write-without-response"} & set(ch.properties):
                    entry["writable"] = True
                R["ble"][ch.uuid] = entry
                print(f"   {ch.uuid[:8]} {ch.properties} {entry.get('value_ascii','')[:40]!r}")
        save()

        e = Elm(c); await c.start_notify(RX, e.on)
        for x in ["ATZ", "ATE0", "ATL0", "ATS1", "ATH0", "ATSP0"]: await e.cmd(x)

        # ---------- Phase 1: adapter identity & capabilities ----------
        print("\n[1] Adapter")
        R["adapter"] = {}
        for x in ["ATI", "AT@1", "AT@2", "ATDP", "ATRV", "ATCS", "ATIGN", "ATPPS", "STI", "STDI"]:
            R["adapter"][x] = await e.cmd(x, 3); print(f"   {x:<6} {R['adapter'][x]}")
        R["adapter"]["note"] = ("Writable on adapter (NOT done): AT@3 one-time ID write, ATPP programmable "
                                "params in EEPROM, BLE chars marked writable above (likely config/OTA).")
        save()

        # ---------- Phase 2: standard OBD (functional 7DF) ----------
        print("\n[2] Standard OBD-II modes")
        await e.cmd("0100", 15)
        std = R["obd"] = {}
        for mode, hdr in [("01", "41"), ("02", "42"), ("06", "46"), ("09", "49")]:  # Mode 05 is non-CAN only
            sup, base = [], 0
            while base <= 0xE0:
                req = f"{mode}{base:02X}" + ("00" if mode == "02" else "")
                key = f"{hdr}{base:02X}" + ("00" if mode == "02" else "")   # Mode 02 echoes frame no.
                s, m = bitmap(await e.cmd(req, 6), key, base)
                if not m: break
                sup += [x for x in s if x % 0x20]
                if not m & 1: break
                base += 0x20
            std[f"mode{mode}_supported"] = [f"{x:02X}" for x in sup]
            print(f"   Mode {mode}: {len(sup)} supported")
        std["mode01_values"] = {p: await e.cmd(f"01{p}", 3) for p in std["mode01_supported"]}
        std["mode02_frame0"] = {p: await e.cmd(f"02{p}00", 3) for p in std["mode02_supported"]}
        std["mode06_values"] = {p: await e.cmd(f"06{p}", 4) for p in std["mode06_supported"]}
        std["mode09_values"] = {p: await e.cmd(f"09{p}", 6) for p in std["mode09_supported"]}
        for m in ["03", "07", "0A"]: std[f"mode{m}"] = await e.cmd(m, 6)
        std["mode04_clear"] = "mandatory on every OBD-II car — present, NOT sent"
        save()

        # ---------- Phase 3: find every ECU on the bus ----------
        await e.cmd("ATH1"); await e.cmd("ATST32")   # headers on, 200 ms timeout
        ecus = []
        if not a.skip_ecu_scan:
            print("\n[3] ECU address scan 0x700-0x7F7 (testerPresent 3E 00) — ~1-2 min")
            for addr in range(0x700, 0x7F8):
                tx = f"{addr:03X}"; rx = await target(e, tx)
                resp = isotp(await e.cmd("3E00", 1.0), rx)
                if resp is not None and len(resp):
                    ecus.append(tx); print(f"   ECU at {tx} -> {rx}: {resp.hex(' ')}")
        if a.skip_ecu_scan: ecus += [x.strip().upper() for x in a.known_ecus.split(",") if x.strip()]
        for tx in ["7E0", "7E1", "7E2"]:                     # make sure engine/trans/hybrid are tried
            if tx not in ecus:
                rx = await target(e, tx)
                if isotp(await e.cmd("0100", 1.5), rx): ecus.append(tx)
        R["ecus"] = {tx: {} for tx in sorted(set(ecus))}
        if a.ext_scan:
            global EXT
            print("\n[3b] Extended-address scan via 750 (body ECUs) — ~1-2 min")
            await e.cmd("ATSH750"); await e.cmd("ATCRA758"); EXT = True; R["ecus_ext"] = {}
            for ea in range(0x00, 0x100):
                await e.cmd(f"ATCEA{ea:02X}")
                resp = isotp(await e.cmd("3E00", 1.0), "758")
                if resp:
                    info = {"testerPresent": resp.hex(" ")}
                    for lid in (0x81, 0x84):
                        r = isotp(await e.cmd(f"1A{lid:02X}", 1.5), "758")
                        if r and r[0] == 0x5A: info[f"id_{lid:02X}"] = r[2:].decode("ascii", "replace")
                    info["dtc_kwp_13"] = (lambda r: r.hex(" ") if r else None)(isotp(await e.cmd("13", 2), "758"))
                    info["kwp21_local_ids"] = {}
                    for lid in range(0x01, 0x100):
                        r = isotp(await e.cmd(f"21{lid:02X}", 1.2), "758")
                        if r and r[0] == 0x61: info["kwp21_local_ids"][f"{lid:02X}"] = r[2:].hex(" ")
                    R["ecus_ext"][f"750/{ea:02X}"] = info
                    print(f"   body ECU 750/{ea:02X}: {info.get('id_81')} {len(info['kwp21_local_ids'])} data blocks")
                    save()
            await e.cmd("ATCEA"); EXT = False
        R["ecu_scan_note"] = "11-bit normal addressing only; Toyota body ECUs on extended addressing (ATCEA) not scanned"
        print("   ECUs:", list(R["ecus"])); save()

        # ---------- Phase 4: per-ECU read discovery ----------
        for tx, info in R["ecus"].items():
            rx = await target(e, tx)
            print(f"\n[4] ECU {tx}")
            info["services_read"] = {}
            for sid, name in READ_SERVICES.items():
                info["services_read"][f"{sid:02X} {name}"] = classify(isotp(await e.cmd(f"{sid:02X}", 1.5), rx), sid)
            info["ids_uds"] = {}
            for did, name in UDS_IDS.items():
                r = isotp(await e.cmd(f"22{did:04X}", 1.5), rx)
                if r and r[0] == 0x62: info["ids_uds"][f"{did:04X} {name}"] = r[3:].decode("ascii", "replace")
            info["ids_kwp"] = {}
            for lid in range(0x80, 0xA0):
                r = isotp(await e.cmd(f"1A{lid:02X}", 1.5), rx)
                if r and r[0] == 0x5A: info["ids_kwp"][f"{lid:02X}"] = r[2:].decode("ascii", "replace")
            info["dtc_kwp_18"] = (lambda r: r.hex(" ") if r else None)(isotp(await e.cmd("1800FF00", 2), rx))
            info["dtc_uds_19"] = (lambda r: r.hex(" ") if r else None)(isotp(await e.cmd("1902FF", 2), rx))
            info["dtc_kwp_13"] = (lambda r: r.hex(" ") if r else None)(isotp(await e.cmd("13", 2), rx))
            info["dtc_obd_03_physical"] = (lambda r: r.hex(" ") if r else None)(isotp(await e.cmd("03", 2), rx))
            info["dtc_obd_07_physical"] = (lambda r: r.hex(" ") if r else None)(isotp(await e.cmd("07", 2), rx))
            info["kwp21_local_ids"] = {}
            if "SUPPORTED" in info["services_read"]["21 KWP readDataByLocalId"]:
                for lid in range(0x01, 0x100):
                    r = isotp(await e.cmd(f"21{lid:02X}", 1.5), rx)
                    if r and r[0] == 0x61: info["kwp21_local_ids"][f"{lid:02X}"] = r[2:].hex(" ")
            info["uds22_dids"] = {}
            if "SUPPORTED" in info["services_read"]["22 UDS/KWP readDataByIdentifier"]:
                for did in list(range(0x0100, 0x0200)) + list(range(0x1000, 0x1040)):
                    r = isotp(await e.cmd(f"22{did:04X}", 1.2), rx)
                    if r and r[0] == 0x62: info["uds22_dids"][f"{did:04X}"] = r[3:].hex(" ")
            print(f"   read services: { {k: v for k, v in info['services_read'].items() if 'SUPPORTED' in v} }")
            print(f"   ids: {info['ids_uds'] or info['ids_kwp']}")
            print(f"   KWP 21 local IDs: {len(info['kwp21_local_ids'])}, UDS 22 DIDs: {len(info['uds22_dids'])}")
            save()

        # ---------- Phase 5: write/control capability map (opt-in, engine off) ----------
        if a.write_probe:
            await e.cmd("ATH0"); await e.cmd("ATSH7DF"); await e.cmd("ATCRA")
            rpm = hexes(await e.cmd("010C", 3))
            running = any(h.find("410C") >= 0 and h[h.find("410C")+4:h.find("410C")+8] not in ("0000", "") for h in rpm)
            if running:
                print("\n[5] SKIPPED: engine is running. Turn engine OFF, ignition ON, run with --write-probe again.")
                R["write_probe"] = "skipped: engine running"
            else:
                await e.cmd("ATH1")
                print("\n[5] Write/control service map (single-byte probes, nothing executed)")
                for tx, info in R["ecus"].items():
                    rx = await target(e, tx); info["services_write"] = {}
                    for sid, name in WRITE_SERVICES.items():
                        info["services_write"][f"{sid:02X} {name}"] = classify(isotp(await e.cmd(f"{sid:02X}", 1.5), rx), sid)
                    print(f"   {tx}: { {k: v for k, v in info['services_write'].items() if 'SUPPORTED' in v} }")
                    save()
        await e.cmd("ATH0"); await e.cmd("ATSH7DF"); await e.cmd("ATCRA"); await e.cmd("ATST00")
        save()

        # ---------- Phase 6: live log ----------
        if a.log:
            pids = std["mode01_supported"]
            print(f"\n[6] Logging {len(pids)} PIDs for {a.log}s -> obd_live_log.csv (6 PIDs per request)")
            with open("obd_live_log.csv", "w", newline="") as f:
                w = csv.writer(f); w.writerow(["t", "request", "raw"])
                t0 = time.time()
                while time.time() - t0 < a.log:
                    for i in range(0, len(pids), 6):
                        req = "01" + "".join(pids[i:i+6])
                        w.writerow([round(time.time()-t0, 3), req, " | ".join(await e.cmd(req, 2))])
            print("   done")
    save(); print(f"\nSaved {REPORT}")

if __name__ == "__main__":
    asyncio.run(main())
