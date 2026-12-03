# Enhanced profiles (empty in v1)

Shared by Android and iOS; keep this folder byte-identical in both repos.

Each `<name>.json` here describes manufacturer data for cars that match its `match` rules
(docs/CAPABILITY-MODEL.md section 6). v1 ships this folder empty and the `enhancedProfiles` flag is off.

Rules:
- Data only. No make or model names in `match`; match on discovered facts (responder IDs, ECU ID prefix, protocol).
- Read-only: a profile may use only services `13`, `19`, `1A`, `21`, `22`. Any other service rejects the whole file.
- Every entry declares a `validate` check; an unvalidated value is never shown.
- A candidate stays in `docs/evidence/.../CAR-CAPABILITY-MAP.md` until it works on at least 2 cars of the same platform.
