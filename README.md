# Screen Light

A gesture-first screen light for iPhone and iPad: open → swipe → done. The screen is the light.

- Swipe **up/down** anywhere: brighter/dimmer. Swipe **right/left**: whiter/redder
  (deep red → amber → candle → warm white → neutral white).
- Slow swipes are precise, quick swipes travel farther, a decisive flick jumps to the end.
- **Tap** shows transient meters, **double tap** turns the light off/on, **press and hold** opens
  the menu (lock, favorites, sleep timer with fade, settings, About).
- Every app-drawn surface is tinted from the current light and never brighter or cooler than it.
- Free, offline, no accounts, ads, tracking or payments.

Working name; final name, bundle ID and storefront decisions are pending (see `docs/STATE.md`).

## Requirements
- iOS/iPadOS 16.0+ (oldest supported iPhone: iPhone 8 on iOS 16).
- Xcode 26 or later to build and ship (App Store requires the iOS 26 SDK). To *debug* an iOS 16
  device use Xcode 26.x — Xcode 27 debugs only iOS 17+ devices (see `docs/DECISIONS.md` D-01).
- Swift 6 toolchain for the core package tests (Xcode or Command Line Tools).

## Build and run
1. Optional: create `Config/Signing.local.xcconfig` (git-ignored) with
   `DEVELOPMENT_TEAM = <your team>` and `SL_BUNDLE_ID = <your bundle id>` to run on a device.
2. Open `ScreenLight.xcodeproj`, pick the **ScreenLight** scheme and run it.
   Command line: `xcodebuild -project ScreenLight.xcodeproj -scheme ScreenLight -destination 'platform=iOS Simulator,name=iPhone 16' build`

## Test
```sh
scripts/verify.sh        # core logic tests (swift test) — runs without Xcode
scripts/verify.sh full   # + plist/project lint + xcodebuild tests (or app type-check if Xcode is absent)
```
Physical light output, gesture feel and lifecycle behaviour must be accepted on real devices:
see `docs/ACCEPTANCE.md` for the matrix and the device checklist.

## Repository map
| Path | Contents |
|---|---|
| `Packages/ScreenLightCore/` | Platform-independent logic + tests (domain, gestures, controller, persistence) |
| `App/ScreenLight/` | iOS app: SwiftUI views, UIKit platform adapters, App Intents, assets |
| `App/ScreenLightUITests/` | XCUITest suite (menu, favorites, settings, timer, About) |
| `Config/` | Info.plist and signing xcconfig |
| `docs/` | Architecture, decisions, acceptance evidence, state, approved spec (`docs/spec/`) |
| `scripts/` | Verification and asset scripts |

Agents: start with `AGENTS.md`.
