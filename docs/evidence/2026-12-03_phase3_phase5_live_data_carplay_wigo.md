# Live OBD data on iOS + CarPlay on the Wigo — 3 Dec 2026

- **Car:** Toyota Wigo 2025 (1KR-VE, CVT), engine running, parked
- **Adapter:** clone "Vgate iCar Pro 2S" (JINXUSOLU JXSL-MIC34LE), BLE persona `IOS-VLINK`
- **Phone → head unit:** iPhone (Iro.iPhone, iOS 27.2) → Lenovo D1, CarPlay
- **Build:** commit 78b07ff + local changes (CarPlay gauge rows `CarPlayGaugeImage`)
- **Evidence:** video IMG_2763.mov (47 s, 11:02, kept by the owner) and photos IMG_2764/2765 (11:40); stills in this folder

## Observed
| Item | Result |
|---|---|
| ELM327 init → live PIDs over BLE on iOS (T-iBLE-1/2) | ✅ live readings arriving and changing (coolant 58 → 60 °C during the video, 83 °C at 11:40) |
| CarPlay Health tab (CPTabBarTemplate › CPListTemplate) | ✅ Health · Coolant · Battery · Fuel · Faults rows, constant titles |
| CarPlay gauge row images (UI_DESIGN-iOS §7) | ✅ coolant and battery rings with value inside, normal colour |
| Status words from ReadingText | ✅ "Warming up", "Normal", "Charging" (14.0–14.1 V), "OK" (13.1 V) |
| Health check started from CarPlay | ✅ "Checking… 10 % → 95 %" → "Check: Healthy" |
| CarPlay Faults tab | ✅ "No fault codes" (car reported none) |
| Fuel level | ⚠ not reported by this car (PID 2F unsupported on the Wigo [Likely]); row showed "Not available" → now "Not reported by this car" |

## Fixed after this test
- Faults row said "All emission & engine monitors clear", which the code never checked → now "No stored or pending codes".
- Fuel row wording as above.

## Still to test
- Lock the phone 10 min while driving (background BLE), reconnect after closing the app, Live Activity on the CarPlay dashboard, critical alert (CPAlertTemplate) on the D1.
