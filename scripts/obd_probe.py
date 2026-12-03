#!/usr/bin/env python3
"""
Autopal OBD probe — connect to a BLE ELM327 dongle (Vgate iCar Pro 2S / *-VLINK),
auto-find the UART pipe, and report exactly which OBD-II data this car supports.

Setup:   pip install bleak
Run:     python obd_probe.py                 # finds a device with "VLINK" in its name
         python obd_probe.py --name OBDII    # other dongle names
Needs:   laptop within ~5 m of the car, ignition ON (engine running is best).
         macOS: allow Bluetooth for Terminal/your IDE when prompted.
         Do NOT pair the dongle in OS Bluetooth settings first.
Output:  console report + obd_report.json next to this script.
"""
import argparse, asyncio, json, re, sys, time
from pathlib import Path
from bleak import BleakScanner, BleakClient

# Known/likely UART services, tried first (rest of GATT is tried after).
PREFERRED_SERVICES = ["e7810a71-73f4-439d-8a38-74f0f3026aaa",
                      "000018f0-0000-1000-8000-00805f9b34fb",
                      "0000fff0-0000-1000-8000-00805f9b34fb",
                      "0000ffe0-0000-1000-8000-00805f9b34fb"]
SKIP_SERVICES = {"00001800-0000-1000-8000-00805f9b34fb",
                 "00001801-0000-1000-8000-00805f9b34fb",
                 "0000180a-0000-1000-8000-00805f9b34fb"}

PID_NAMES = {
 0x01:"Monitor status / MIL", 0x03:"Fuel system status", 0x04:"Engine load %",
 0x05:"Coolant temp °C", 0x06:"Short fuel trim B1 %", 0x07:"Long fuel trim B1 %",
 0x08:"Short fuel trim B2 %", 0x09:"Long fuel trim B2 %", 0x0A:"Fuel pressure kPa",
 0x0B:"Intake manifold pressure kPa", 0x0C:"Engine RPM", 0x0D:"Vehicle speed km/h",
 0x0E:"Timing advance °", 0x0F:"Intake air temp °C", 0x10:"MAF g/s",
 0x11:"Throttle position %", 0x12:"Secondary air status", 0x13:"O2 sensors present",
 0x14:"O2 B1S1", 0x15:"O2 B1S2", 0x16:"O2 B1S3", 0x17:"O2 B1S4", 0x18:"O2 B2S1",
 0x19:"O2 B2S2", 0x1A:"O2 B2S3", 0x1B:"O2 B2S4", 0x1C:"OBD standard",
 0x1D:"O2 sensors present (alt)", 0x1E:"Aux input status", 0x1F:"Run time since start s",
 0x21:"Distance with MIL on km", 0x22:"Fuel rail pressure (rel)", 0x23:"Fuel rail pressure (gauge)",
 0x24:"O2 S1 λ/V", 0x25:"O2 S2 λ/V", 0x26:"O2 S3 λ/V", 0x27:"O2 S4 λ/V", 0x28:"O2 S5 λ/V",
 0x29:"O2 S6 λ/V", 0x2A:"O2 S7 λ/V", 0x2B:"O2 S8 λ/V", 0x2C:"Commanded EGR %",
 0x2D:"EGR error %", 0x2E:"Commanded evap purge %", 0x2F:"Fuel tank level %",
 0x30:"Warm-ups since codes cleared", 0x31:"Distance since codes cleared km",
 0x32:"Evap vapor pressure", 0x33:"Barometric pressure kPa", 0x34:"O2 S1 λ/mA",
 0x35:"O2 S2 λ/mA", 0x36:"O2 S3 λ/mA", 0x37:"O2 S4 λ/mA", 0x38:"O2 S5 λ/mA",
 0x39:"O2 S6 λ/mA", 0x3A:"O2 S7 λ/mA", 0x3B:"O2 S8 λ/mA", 0x3C:"Catalyst temp B1S1 °C",
 0x3D:"Catalyst temp B2S1 °C", 0x3E:"Catalyst temp B1S2 °C", 0x3F:"Catalyst temp B2S2 °C",
 0x41:"Monitor status this cycle", 0x42:"Control module voltage V", 0x43:"Absolute load %",
 0x44:"Commanded λ", 0x45:"Relative throttle %", 0x46:"Ambient air temp °C",
 0x47:"Abs throttle B %", 0x48:"Abs throttle C %", 0x49:"Accel pedal D %",
 0x4A:"Accel pedal E %", 0x4B:"Accel pedal F %", 0x4C:"Commanded throttle %",
 0x4D:"Time with MIL on min", 0x4E:"Time since codes cleared min", 0x4F:"Max values",
 0x50:"Max MAF", 0x51:"Fuel type", 0x52:"Ethanol %", 0x53:"Abs evap pressure",
 0x54:"Evap pressure", 0x55:"ST O2 trim B1/B3", 0x56:"LT O2 trim B1/B3",
 0x57:"ST O2 trim B2/B4", 0x58:"LT O2 trim B2/B4", 0x59:"Fuel rail abs pressure",
 0x5A:"Relative pedal %", 0x5B:"Hybrid battery remaining %", 0x5C:"Oil temp °C",
 0x5D:"Injection timing °", 0x5E:"Fuel rate L/h", 0x5F:"Emission standard",
 0x61:"Demanded torque %", 0x62:"Actual torque %", 0x63:"Reference torque Nm",
 0x64:"Torque data", 0x65:"Aux I/O", 0x66:"MAF sensor", 0x67:"Coolant temp (ext)",
 0x68:"Intake air temp (ext)", 0x6A:"EGR (diesel)", 0x6B:"EGR temp", 0x6C:"Throttle actuator",
 0x70:"Boost pressure control", 0x73:"Exhaust pressure", 0x78:"EGT bank 1", 0x79:"EGT bank 2",
 0x7C:"DPF temp", 0x7F:"Engine run time", 0x8E:"Friction torque %", 0xA6:"Odometer km",
}

# Decoders for live reads (data bytes after "41 xx").
def _u16(d): return d[0]*256 + d[1]
DECODERS = {
 0x04: lambda d: round(d[0]*100/255, 1), 0x05: lambda d: d[0]-40,
 0x06: lambda d: round(d[0]*100/128-100, 1), 0x07: lambda d: round(d[0]*100/128-100, 1),
 0x0A: lambda d: d[0]*3, 0x0B: lambda d: d[0], 0x0C: lambda d: _u16(d)/4,
 0x0D: lambda d: d[0], 0x0E: lambda d: d[0]/2-64, 0x0F: lambda d: d[0]-40,
 0x10: lambda d: _u16(d)/100, 0x11: lambda d: round(d[0]*100/255, 1),
 0x1F: lambda d: _u16(d), 0x21: lambda d: _u16(d), 0x2F: lambda d: round(d[0]*100/255, 1),
 0x31: lambda d: _u16(d), 0x33: lambda d: d[0], 0x42: lambda d: _u16(d)/1000,
 0x45: lambda d: round(d[0]*100/255, 1), 0x46: lambda d: d[0]-40,
 0x49: lambda d: round(d[0]*100/255, 1), 0x4D: lambda d: _u16(d), 0x4E: lambda d: _u16(d),
 0x5C: lambda d: d[0]-40, 0x5E: lambda d: _u16(d)/20,
 0xA6: lambda d: ((d[0]<<24)|(d[1]<<16)|(d[2]<<8)|d[3])/10,
}

class Elm:
    def __init__(self, client, tx, rx, write_resp):
        self.c, self.tx, self.rx, self.write_resp = client, tx, rx, write_resp
        self.buf, self.prompt = "", asyncio.Event()
    def on_notify(self, _h, data: bytearray):
        self.buf += data.decode("ascii", errors="ignore")
        if ">" in self.buf: self.prompt.set()
    async def cmd(self, s, timeout=6.0):
        self.buf = ""; self.prompt.clear()
        data = (s + "\r").encode()
        for i in range(0, len(data), 20):  # stay under default MTU
            await self.c.write_gatt_char(self.tx, data[i:i+20], response=self.write_resp)
        try: await asyncio.wait_for(self.prompt.wait(), timeout)
        except asyncio.TimeoutError: pass
        out = self.buf.replace(">", "").replace("\r", "\n")
        return [l.strip() for l in out.split("\n") if l.strip() and l.strip() != s]

def hex_lines(lines):
    """Return list of clean hex strings, dropping SEARCHING/ISO-TP prefixes."""
    res = []
    for l in lines:
        l = re.sub(r"^[0-9A-F]:", "", l.upper().replace(" ", ""))
        if re.fullmatch(r"[0-9A-F]+", l) and len(l) > 3: res.append(l)
    return res

def find_payload(lines, header):
    for h in hex_lines(lines):
        i = h.find(header)
        if i >= 0: return bytes.fromhex(h[i+len(header):][: (len(h)-i-len(header))//2*2])
    return None

async def find_uart(client, log):
    services = list(client.services)
    order = sorted(services, key=lambda s: (PREFERRED_SERVICES.index(s.uuid)
                   if s.uuid in PREFERRED_SERVICES else 99))
    log["gatt"] = [{"service": s.uuid, "chars": [{"uuid": c.uuid, "props": c.properties}
                    for c in s.characteristics]} for s in services]
    for s in order:
        if s.uuid in SKIP_SERVICES: continue
        rx = [c for c in s.characteristics if {"notify","indicate"} & set(c.properties)]
        tx = [c for c in s.characteristics if {"write","write-without-response"} & set(c.properties)]
        for r in rx:
            for t in tx:
                wr = "write" in t.properties and "write-without-response" not in t.properties
                elm = Elm(client, t, r, wr)
                try:
                    await client.start_notify(r, elm.on_notify)
                    resp = await elm.cmd("ATZ", timeout=4)
                    if any("ELM" in x.upper() for x in resp):
                        print(f"  UART found: service {s.uuid}\n    TX {t.uuid}\n    RX {r.uuid}")
                        log["uart"] = {"service": s.uuid, "tx": t.uuid, "rx": r.uuid, "atz": resp}
                        return elm
                    await client.stop_notify(r)
                except Exception as e:
                    print(f"  tried {s.uuid} {t.uuid[:8]}/{r.uuid[:8]}: {e}")
    return None

def decode_dtcs(lines, is_can):
    codes = []
    for h in hex_lines(lines):
        i = h.find("43")
        if i < 0: continue
        b = bytes.fromhex(h[i+2:][: (len(h)-i-2)//2*2])
        if is_can and b: b = b[1:]  # first byte = count on CAN
        for j in range(0, len(b)-1, 2):
            a, c = b[j], b[j+1]
            if a == 0 and c == 0: continue
            codes.append("PCBU"[a>>6] + str((a>>4)&3) + f"{a&0xF:X}{c:02X}")
    return codes

async def main():
    ap = argparse.ArgumentParser(); ap.add_argument("--name", default="VLINK")
    args = ap.parse_args(); log = {"time": time.strftime("%Y-%m-%d %H:%M:%S")}
    print(f"Scanning 10 s for a BLE device whose name contains '{args.name}' ...")
    dev = await BleakScanner.find_device_by_filter(
        lambda d, ad: args.name.upper() in (d.name or ad.local_name or "").upper(), timeout=10)
    if not dev:
        sys.exit("Not found. Ignition ON? Dongle LED lit? Unpaired from OS Bluetooth? Try --name.")
    print(f"Found {dev.name} [{dev.address}] — connecting")
    log["device"] = {"name": dev.name, "address": dev.address}
    t0 = time.time()
    def on_disc(_c):
        print(f"\n!! DISCONNECTED by dongle/OS at +{time.time()-t0:.1f}s after connect started")
    client = None
    for attempt in range(1, 4):
        try:
            client = BleakClient(dev, disconnected_callback=on_disc, timeout=20)
            await client.connect()
            print(f"  connected at +{time.time()-t0:.1f}s (attempt {attempt}); services: "
                  f"{[s.uuid[:8] for s in client.services]}")
            break
        except Exception as e:
            print(f"  connect attempt {attempt} failed: {e!r}"); client = None
            await asyncio.sleep(2)
    if not client: sys.exit("Could not hold a connection. Send me this whole console output.")
    async with client:
        # Device Information (authenticity check)
        for uuid, key in [("00002a29-0000-1000-8000-00805f9b34fb", "manufacturer"),
                          ("00002a24-0000-1000-8000-00805f9b34fb", "model"),
                          ("00002a26-0000-1000-8000-00805f9b34fb", "firmware")]:
            try: log[key] = (await client.read_gatt_char(uuid)).decode(errors="ignore").strip("\x00 ")
            except Exception: log[key] = None
        print(f"  Manufacturer: {log['manufacturer']}  Model: {log['model']}  FW: {log['firmware']}")

        elm = await find_uart(client, log)
        if not elm:
            Path("obd_report.json").write_text(json.dumps(log, indent=2))
            sys.exit("No characteristic pair answered ATZ. GATT map saved to obd_report.json.")

        for c in ["ATE0", "ATL0", "ATS1", "ATH0", "ATSP0"]: await elm.cmd(c)
        log["adapter_voltage"] = (await elm.cmd("ATRV"))
        print(f"  Battery (adapter ATRV): {log['adapter_voltage']}")

        print("Detecting protocol (first request can take ~10 s) ...")
        supported, base = set(), 0x00
        while True:
            lines = await elm.cmd(f"01{base:02X}", timeout=15)
            mask = 0
            for h in hex_lines(lines):           # OR across ECUs
                i = h.find(f"41{base:02X}")
                if i >= 0 and len(h) >= i+12: mask |= int(h[i+4:i+12], 16)
            if not mask:
                if base == 0: log["first_response"] = lines
                break
            for bit in range(32):
                if mask & (1 << (31-bit)): supported.add(base + bit + 1)
            if not (mask & 1) or base >= 0xE0: break
            base += 0x20
        proto = await elm.cmd("ATDPN"); log["protocol"] = (await elm.cmd("ATDP")) + proto
        is_can = bool(proto) and proto[0].lstrip("A")[:1] in "6789ABC"
        print(f"  Protocol: {log['protocol']}")

        if not supported:
            Path("obd_report.json").write_text(json.dumps(log, indent=2))
            sys.exit(f"Car did not answer 0100: {log.get('first_response')}  (ignition fully ON?)")

        data_pids = sorted(p for p in supported if p % 0x20)  # drop the bitmap PIDs
        print(f"\nCar supports {len(data_pids)} Mode-01 PIDs. Reading each once:\n")
        results = []
        for p in data_pids:
            lines = await elm.cmd(f"01{p:02X}")
            d = find_payload(lines, f"41{p:02X}")
            val = None
            if d and p in DECODERS:
                try: val = DECODERS[p](d)
                except Exception: pass
            raw = d.hex(" ").upper() if d else " ".join(lines)
            results.append({"pid": f"01{p:02X}", "name": PID_NAMES.get(p, "?"), "value": val, "raw": raw})
            print(f"  01{p:02X}  {PID_NAMES.get(p,'?'):<32} {'' if val is None else val!s:<10} [{raw}]")
        log["mode01"] = results

        vin_lines = await elm.cmd("0902", timeout=8)
        hx = "".join(hex_lines(vin_lines)); i = hx.find("4902")
        vin = ""
        if i >= 0:
            b = bytes.fromhex(hx[i+4:][: (len(hx)-i-4)//2*2])
            vin = "".join(chr(x) for x in b if 48 <= x <= 90)[-17:]
        log["vin"] = vin or vin_lines
        log["dtc_stored"] = decode_dtcs(await elm.cmd("03", timeout=8), is_can)
        log["dtc_pending"] = decode_dtcs(await elm.cmd("07", timeout=8), is_can)
        print(f"\nVIN: {log['vin']}\nStored DTCs: {log['dtc_stored'] or 'none'}"
              f"\nPending DTCs: {log['dtc_pending'] or 'none'}")

    Path("obd_report.json").write_text(json.dumps(log, indent=2))
    print("\nSaved obd_report.json — send it back and I'll map it against the 9 core Autopal gauges.")

if __name__ == "__main__":
    asyncio.run(main())
