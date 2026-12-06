# State

<!-- CURRENT/NEXT: single mutable resume block. Update in place before every handoff. -->
## CURRENT/NEXT
**Updated:** 2026-12-06

**CURRENT**
- Core (`Packages/ScreenLightCore`) and iOS app (`App/ScreenLight`) implemented for full core scope:
  gestures, meters, safe palette, lock, favorites, sleep timer + fade, settings, About, lifecycle,
  brightness ownership, keep-awake, persistence, accessibility.
- Enhancements done in-app: App Intents / App Shortcuts (Siri, Shortcuts, Action Button), Home
  Screen quick actions.
- Automated: 106 core tests pass; app type-checks against the Catalyst SDK slice. See `docs/ACCEPTANCE.md`.
- **Never built for iOS:** the build machine has no Xcode. Project, UI tests and runtime are unverified.

**NEXT** (in order)
1. Install Xcode 16+ (owner action), run `scripts/verify.sh full`; fix any project/build issues
   and commit Xcode's project-format upgrades if offered.
2. Run the native checklist in `docs/ACCEPTANCE.md` on iPhone 14 (or the oldest available) and a
   current OLED iPhone; record evidence; tune `GestureTuning` / `BrightnessCalibration` (G24).
3. After core device acceptance: widget extension for Control Center control + Lock Screen widget
   (needs App Group + signing; D-13).

**Owner decisions pending**
- Final app name (working name "Screen Light"), bundle identifier, development team.
- Supporter platform (Ko-fi / GitHub Sponsors / Patreon), public roadmap/issue tracker URLs, and
  a current check of storefront link rules before any external link ships (D-12).
- Authorization to push `main` to `origin` (local commits are not pushed). CI
  (`.github/workflows/ci.yml`) runs on push; whether its macOS runner/Xcode selection works is unverified.
- Native calibration sign-off for spectrum, brightness curve and gesture tuning.
