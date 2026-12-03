# CarPlay Driving-Task Entitlement Approval Evidence

- **Date**: 2026-11-17
- **Portal**: Apple Developer (Certificates, Identifiers & Profiles > Identifiers > App IDs)
- **App ID**: `XC com autopal app obd` / `com.autopal.app.obd`
- **Entitlement**: CarPlay Driving Task App (`com.apple.developer.carplay-driving-task`)
- **Status**: Granted and active on Apple Developer Account

## Observation
Apple has approved the entitlement request submitted on 2026-11-04. The entitlement "CarPlay Driving Task App" is now enabled and checked on the App ID (`com.autopal.app.obd`) in the Apple Developer Member Center.

## Impact
- Unblocks physical device provisioning with `com.apple.developer.carplay-driving-task`.
- Enables running Autopal directly on physical iPhones tethered to CarPlay head units (e.g. the Lenovo D1 in the Wigo) and testing with the standalone CarPlay Simulator app over USB.
- Provisioning profiles in Xcode can now be refreshed/downloaded to include this capability.
