# Universal-car Phases 1–3 on Lenovo D1 + 2018 Toyota Wigo (3 Dec 2026)

**Status:** works on Lenovo D1 head unit + Iro.iPhone (iPhone 16, iOS 27.2.1) + 2018 Toyota Wigo over BLE (`Live · Bluetooth LE`).
**Build:** commit `dd3319d` (universal-car Phases 1–3, BLE OBD-II verification, SetupFlow card width fix).
**Recorded by:** owner, 19:51–20:03 local on 3 Dec 2026.

| Check / Surface | Observed | Evidence |
|---|---|---|
| CarPlay Health tab (`CP-2`, `CP-10`, Slot 4 adaptation) | `Health · Healthy · checked 2 h ago`, `Coolant · 51 °C · Warming up`, `Battery · 14.0 V · Charging`, and Slot 4 adapted to **`Intake air · 33 °C · Normal`** (no `"Fuel · Not available"` because the car lacks PID `012F`) | `2026-12-03_universal_carplay_d1_intake_air.jpg` |
| CarPlay Health Check from head unit | Video clip (`0:07`, 19:52): tapping **Health** started `Checking… 23%` while live rows updated (`Coolant 56 °C · Warming up`, `Battery 14.0 V · Charging`, `Intake air 33 °C · Normal`) | 7 s QuickTime clip shared by owner (kept outside repo) |
| iPhone More readings + live BLE (`T-iBLE-3` / Phase 2) | `Live · Bluetooth LE`, `Your car`, 17 live/diagnostic readings including `Vehicle speed 0 km/h`, `Throttle 18%`, `Engine load 31%`, fuel trims (`+3.1 %` / `-3.1 %`), `Manifold pressure 22.0 kPa`, `Ignition timing 19.0°`, `Accelerator pedal 16%`, `Barometric pressure 93.0 kPa`, `Catalyst temperature (front/rear) 500 °C / 325 °C`, `Commanded air-fuel ratio 0.78`, `Distance since codes cleared 7,938 km` | `2026-12-03_universal_iphone_more_readings.png` |

**Not yet recorded in this run:** exported `TrafficLogView` log (`T-iBLE-2` / `T-iPERF-1`), `CP-3` 10 s throttle log, `CP-4` `CPAlertTemplate`, `CP-6` knob navigation, `CP-7` Live Activity screenshot, `CP-8` widget screenshot, and non-Wigo vehicle families.
