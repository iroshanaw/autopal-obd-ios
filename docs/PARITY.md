# Android ↔ iOS parity (1 Dec 2026)

**Rule:** the two apps use separate design systems (Material 3 / Liquid Glass) but the **same content**: same tabs,
same screens and states, same checks, same words, same thresholds, same icon. When they differ, the shared design
PNGs win (`docs/design/screens/` here, `docs/design/screens/ios-*.png` in `autopal-obd-ios`), and both apps change.
This file is identical in both repos. Update both copies together.

## Already aligned
| Area | Both apps |
|---|---|
| Tabs | Home · Check · Faults · Settings (sidebar/rail on wide screens: same four) |
| Settings sections | Adapter, appearance, units (temp / distance / pressure), alerts, traffic log, reset, about |
| Home layout | Verdict card + "Run health check", 2×2 gauges Engine · Coolant · Battery · Fuel, "More readings" |

## Fixed 1 Dec
| Area | Before | Now |
|---|---|---|
| App / launcher icon | Android: Gemini-drawn OBD plug + pulse. iOS: **no app icon** (AppIcon set missing, build setting missing) | Logo **B · Pulse** (owner decision 1 Dec; was A · Gauge) from the "Autopal OBD — Logo" design canvas, exact geometry (`docs/design/brand/`, SVG mark + lockup, dark and light) on both: dark tile #0B0E12, blue 270° arc, white health pulse. Android adaptive + monochrome (`res/drawable/ic_launcher_*`), iOS AppIcon light / dark / tinted 1024 px + `ASSETCATALOG_COMPILER_APPICON_NAME`. Generated from one geometry. |
| **Name** | "Autopal OBD" / "Autopal" | **Obdla** everywhere users see it; store IDs `com.obdla.app` (both), iOS widgets `com.obdla.app.widgets`, app group `group.com.obdla.app`; adapter shown as "Obdla Link" |
| **Alert limits** | Android 108/115 °C, 12.8/15.0 V, ±12 %, fixed 6000 rpm; iOS 112/118 °C, 13.0/15.2 V, ±10 %, 92 % of redline | **iOS limits on both** (owner decision 1 Dec). Android `AlertEngine` changed; the shared `alert_scenarios.csv` (identical in both repos) passes 63/63 on Android. Misfire = P0300–P0312 on both. |
| **Health check** | Android: real but wrong six checks, 10 s. iOS: fake (timer, "pass" with no data) | Design six checks, 60 s, same core logic (`HealthCheck.kt` / `HealthCheck.swift`), same 12 test cases, same wording (`HealthCheckText`), "Share with mechanic" + "Details" (→ Faults) |
| **Alert wording** | iOS `AlertInfo` had its own headlines ("Coolant temperature high") | iOS `AlertItem` = Android `AlertText` headlines, advice and short car advice |
| **Fault names / status words** | separate tables | `ReadingText` on both (`describeDtc`, `shortDtcName`, coolant / battery words) |
| **Fault-code table** | 3 different tables (Android Faults, iOS Faults, CarPlay) | One table `ReadingText.dtcInfo` (name, advice, stop-or-soon), identical code on both; used by Faults tabs, AA and CarPlay |
| **Phone gauges** | Both: label above the ring, no status word; old limits (iOS coolant 105, rpm 5500; Android rpm 6500) | Design: value + unit in the ring, label and status word under it ("Coolant · Warming up"); shared limits and words |
| **More readings** | Android 5 rows, iOS 6 rows | Design: Speed · Long fuel trim · Intake air on both |
| **Alert headline value** | iOS headline had no reading | iOS `displayHeadline` = Android ("Coolant hot · 114 °C") on Home, CarPlay alert, Live Activity; CarPlay/Live Activity use the short car advice |
| **CarPlay health check** | CarPlay had no check | Tap "Health" → shared `HealthCheckRunner`; row shows "Checking… n%" / "Check: Service soon"; coolant / battery words from `ReadingText` |
| **Fault-code alerts** | iOS never cleared them and re-raised MISFIRE every evaluation | Cleared when the code is gone; raised once. Two scenarios appended to the shared `alert_scenarios.csv` (both repos); Android 68/68 |


## Open — to align (follow the shared design)
| Area | Design (both) | Android today | iOS today |
|---|---|---|---|
| Mute 10 min | Hides warnings, never critical | `AlertMuteController` | check `SettingsStore` mute (not yet compared) |
| Car screen | AA store grid: Health · Coolant · Battery · Fuel · Engine · Faults | matches (1 Dec) | CarPlay list: Health · Coolant · Battery · Fuel · Faults (no Engine: CarPlay forbids real-time engine data) — intended difference |

- **Open (01 Dec):** Android Auto grid now shows short status words ("Normal", "Charging") and puts DEMO in the header title ("Vehicle health · DEMO") because 800×480 cuts text at ~13 characters. Check CarPlay list rows use the same words and DEMO placement.
