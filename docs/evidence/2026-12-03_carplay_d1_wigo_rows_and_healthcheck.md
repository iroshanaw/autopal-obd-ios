# CarPlay on Lenovo D1 + 2018 Toyota Wigo — aligned rows and health check (3 Dec 2026)

**Status word:** works on Lenovo D1 head unit, 2018 Toyota Wigo, Iro.iPhone (iPhone 16, iOS 27.2.1), live OBD data.
**Build:** commit `4425be5` (CarPlay scene fix + aligned row images), installed 10:30.
**Recorded by:** owner, 11:02–11:40 local.

| What | Seen | File |
|---|---|---|
| Health check started from the car | "Checking… 63%", coolant 58 °C · Warming up, 14.0 V · Charging | `2026-12-03_carplay_d1_wigo_video_check_63.jpg` |
| Health check progress | "Checking… 80%" | `2026-12-03_carplay_d1_wigo_video_check_80.jpg` |
| Health check finished (~60 s) | "Check: Healthy", coolant 60 °C | `2026-12-03_carplay_d1_wigo_video_check_done.jpg` |
| Faults row on Health tab | "Faults · No codes" with chevron | `2026-12-03_carplay_d1_wigo_video_faults_row.jpg` |
| Health tab, engine warm | 83 °C · Normal, 13.1 V · OK, rings aligned | `2026-12-03_carplay_d1_wigo_health_warm.jpg` |
| Faults tab | "No fault codes" | `2026-12-03_carplay_d1_wigo_faults_tab.jpg` |

Video frames are stills from the owner's 48 s video `IMG_2763.MOV` (95 MB, kept outside the repo).

**Seen but older than current code:** Fuel row "Not available" (Wigo has no PID 2F; current code says "Not reported by this car");
Faults tab icon old white style and text "All emission & engine monitors clear" (current code: tinted icon, "No stored or pending codes").
**Not covered:** CP-3 update rate log, CP-4 alert, CP-6 knob, CP-7 Live Activity, CP-8 widget.
