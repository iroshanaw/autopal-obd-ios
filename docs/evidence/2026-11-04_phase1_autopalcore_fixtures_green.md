# Evidence: Phase 1 AutopalCore + Fixtures Green

**Date:** 2026-11-04  
**Target:** AutopalCore Swift Package (macOS / iOS)  
**Result:** ✅ 46 tests across 13 suites passed (0 failures) in 0.067s  
**Guardrails:** ✅ 100% passed (`scripts/check-guardrails.sh`)  
**Xcode Build:** ✅ Succeeded (`autopal-obd-ios` + `AutopalWidgetsExtension`)  

## Test Run Summary
```
◇ Test run started.
↳ Testing Library Version: 2403
↳ Target Platform: arm64e-apple-macos14.0
✔ Test testAutopalCoreInfo() passed after 0.001 seconds.
✔ Test "Decode PID vectors" with 34 test cases passed after 0.003 seconds.
✔ Test "Parse integer from hex substring" passed after 0.003 seconds.
✔ Test "Convert hex strings to bytes" passed after 0.003 seconds.
✔ Test "Convert bytes to hex string" passed after 0.003 seconds.
✔ Test "Multi-line and multi-frame replies" passed after 0.004 seconds.
✔ Test "Unknown question mark reply" passed after 0.004 seconds.
✔ Test "Clean reply with echo stripped" passed after 0.004 seconds.
✔ Test "UNABLE TO CONNECT reply" passed after 0.004 seconds.
✔ Test "Error kinds" passed after 0.004 seconds.
✔ Test "NO DATA reply" passed after 0.004 seconds.
✔ Test "SEARCHING and BUS INIT noise stripped" passed after 0.005 seconds.
✔ Test "Checks if next range is supported" passed after 0.005 seconds.
✔ Test "Multi-ECU replies merged via bitwise OR" passed after 0.005 seconds.
✔ Test "Decodes 0100 bitmap BE3FA813 to exact PID set" passed after 0.005 seconds.
✔ Test "Records TX, RX, and INFO in strict format" passed after 0.005 seconds.
✔ Test "Decode DTC vectors" with 21 test cases passed after 0.004 seconds.
✔ Test "Medium tier runs every 2000 ms" passed after 0.004 seconds.
✔ Test "Unsupported PIDs are excluded from all batches" passed after 0.004 seconds.
✔ Test "Fast tier has fixed order" passed after 0.004 seconds.
✔ Test "Decode VIN vectors" with 3 test cases passed after 0.004 seconds.
✔ Test "Slow tier runs every 30000 ms and uses ATRV fallback if 0142 unsupported" passed after 0.004 seconds.
✔ Test "CAN response hint appended to Mode 01 data PIDs when enabled" passed after 0.004 seconds.
✔ Test "PID dropped after 3 consecutive NO DATA replies" passed after 0.004 seconds.
✔ Test "PollScheduler schedules fast tier on every tick" passed after 0.004 seconds.
✔ Suite "Hex utilities" passed after 0.005 seconds.
✔ Suite "Mode 01 PID decoding against pid_vectors.csv" passed after 0.005 seconds.
✔ Suite "ELM327 reply classification" passed after 0.005 seconds.
✔ Suite "Supported PIDs bitmap decoding" passed after 0.005 seconds.
✔ Suite "Traffic log recording and export" passed after 0.005 seconds.
✔ Suite "DTC decoding against dtc_vectors.csv" passed after 0.005 seconds.
✔ Suite "VIN decoding against vin_vectors.csv" passed after 0.005 seconds.
✔ Suite "Polling tier scheduling and filtering" passed after 0.005 seconds.
✔ Test "Decode readiness vectors" with 6 test cases passed after 0.001 seconds.
✔ Suite "Readiness monitor decoding against readiness_vectors.csv" passed after 0.005 seconds.
✔ Test "Run each scenario chronologically" with 21 test cases passed after 0.006 seconds.
✔ Suite "Alert evaluation against alert_scenarios.csv" passed after 0.006 seconds.
✔ Test "Scenario: normal reaches LIVE with realistic data and no alerts" passed after 0.006 seconds.
✔ Test "Fixture: can_clone_v15_normal" passed after 0.006 seconds.
✔ Test "Scenario: ignitionOff reaches NO_ECU with voltage available" passed after 0.001 seconds.
✔ Test "Fixture: can_ble_fragmented" passed after 0.001 seconds.
✔ Test "Scenario: overheat triggers COOLANT_CRITICAL alert" passed after 0.001 seconds.
✔ Test "Fixture: ignition_off" passed after 0.001 seconds.
✔ Test "Fixture: can_faults_multiframe" passed after 0.001 seconds.
✔ Test "Fixture: kline_iso9141" passed after 0.001 seconds.
✔ Test "Scenario: chargingFault triggers CHARGING_LOW alert" passed after 0.002 seconds.
✔ Test "Fixture: clone_quirks" passed after 0.001 seconds.
✔ Suite "Replay all 6 ELM327 session fixtures" passed after 0.011 seconds.
✔ Test "Scenario: vacuumLeak triggers TRIM_TOTAL alert" passed after 0.003 seconds.
✔ Test "Scenario: misfire reports P0300 and triggers MISFIRE alert" passed after 0.001 seconds.
✔ Test "Fragments accumulated until '>' prompt; NUL bytes ignored" passed after 0.014 seconds.
✔ Test "Scenario: dropout drops link after several cycles" passed after 0.001 seconds.
✔ Test "Replies never classify as unknown" passed after 0.001 seconds.
✔ Test "Dynamic scenario switching" passed after 0.001 seconds.
✔ Suite "SimulatedElm327Transport scenarios" passed after 0.018 seconds.
✔ Test "Prompt mid-chunk terminates command and leaves remainder" passed after 0.024 seconds.
✔ Test "Timeout after deadline, 300 ms drain discards late bytes" passed after 0.026 seconds.
✔ Test "Timeouts per command: 5s for ATZ, 15s for first OBD after ATSP0" passed after 0.001 seconds.
✔ Suite "ElmSession framing and timeouts" passed after 0.067 seconds.
✔ Test run with 46 tests in 13 suites passed after 0.067 seconds.
```

## Guardrail Checks
- Shared fixtures: no existing lines modified.
- AutopalCore imports only Foundation-level frameworks.
- AutopalCore uses injected clock.
- No stray BLE UUIDs.
- No Classic Bluetooth code.
- No Mode 04 clear codes commands.
- No navigation-only CarPlay APIs (`CPMapTemplate`, `CPNavigationSession`).
- Swift tokens match design system `tokens.json`.
- STATUS-iOS.md evidence links resolve.
