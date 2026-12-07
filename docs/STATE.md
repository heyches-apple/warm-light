# State

<!-- CURRENT/NEXT: single mutable resume block. Update in place before every handoff. -->
## CURRENT/NEXT
**Updated:** 2026-12-07 · local `main` (see `git log -1`); not pushed — `origin/main` last seen at
`7518391` (fetch impossible on the build machine: no GitHub credentials).

**CURRENT**
- Screen light (full core scope) plus the approved expansion (`docs/spec/EXPANSION.md`):
  iOS 16 minimum (Combine instead of Observation), rear torch, illuminated inspection (zoom,
  focus/exposure lock, exposure, preview brightness, grid, mirror), photo, video (optional sound),
  freeze frame, on-device OCR (en/es) and QR/barcode reading, unsaved-media recovery, Lock Screen
  widget + iOS 18 Control Center control (`ScreenLightWidgets` extension), D-08 (b) auto-brightness fix.
- Automated: 189 core tests pass; app + widget type-check against the iOS 16 slice with 0
  warnings; project lint; isolation-trap guard. Two independent reviews: 18 findings, all fixed.
  Evidence and per-ID status: `docs/ACCEPTANCE.md`.
- **Never built for iOS, never run on a simulator or device.** The widget target was added to
  the project by hand. Every native behaviour (AVFoundation, Vision, Photos, WidgetKit) is unproven.

**NEXT** (on a Mac with Xcode 26.x — 26.0–26.3 run on macOS Sequoia 15.6+; Xcode 27 cannot
debug iOS 16 devices)
1. `Config/Signing.local.xcconfig`: `DEVELOPMENT_TEAM`, `SL_BUNDLE_ID` (owner values). Open the
   project, accept any format upgrade Xcode proposes, commit it.
2. `scripts/verify.sh full` → fix build errors (expect some: Catalyst type-checking misses
   iOS-only API and linker/asset issues), UI tests, binary `minos` check. Commit with evidence.
3. Device checklist in `docs/ACCEPTANCE.md` (items 1–13 screen light, 14–22 tools) on an iPhone 8
   (iOS 16) and a current OLED iPhone; record per ID. Highest-risk items: torch without camera
   permission (T01/T08), torch continuity at session start and during stills (I02/P03), D-08 (a)
   brightness restore after Home, OCR latency on A11 (R05).
4. Calibrate `GestureTuning`, `BrightnessCalibration` (LCD vs OLED, D-22), torch steps; update
   decisions with observations.

**Owner decisions pending**
- Final app name ("Screen Light" working name; repo "warm-light"), bundle identifier, team.
- Authorization to push `main` to `origin` (and credentials on this machine); CI has never run.
- Whether to add a direct "Rear torch" shortcut/control (D-17, D-23) — not built without approval.
- Supporter platform and verified community URLs; storefront link rules (D-12).
- Native calibration sign-off (spectrum, brightness, gestures, torch).
