# AGENTS.md — Screen Light

Orientation for coding agents. This file holds rules and pointers, not changing state.
Current status and next actions: `docs/STATE.md` (CURRENT/NEXT block).

## What this is
Gesture-first iOS screen light (working name "Screen Light"; repository "warm-light") with
secondary tools — rear torch and illuminated camera inspection (photo, video, freeze, on-device
OCR and code reading). Free forever: no ads, tiers, trials, accounts, tracking, payments or
required network. iOS 16.0 minimum (iPhone 8). Approved product spec: `docs/spec/` (read
`PRODUCT.md`, then `EXPANSION.md`). Every launch is Screen Light; tools only via the hidden menu.

## Read first
1. `docs/STATE.md` — where work stands, what is next.
2. `docs/ARCHITECTURE.md` — module map, source-of-truth map, lifecycle/brightness policy.
3. `docs/DECISIONS.md` — why things are the way they are (D-xx IDs are cited in code).
4. `docs/ACCEPTANCE.md` — acceptance matrix with evidence; update it with every behaviour change.

## Workflow rules
- **Trunk-based on `main` only.** No feature, worktree or PR branches. Commit small, coherent,
  tested increments directly on `main`.
- The GitHub remote `origin` is the only remote. Push to it only when the owner authorizes;
  never add remotes, publish, archive for distribution or set up payments without authorization.
- No third-party dependencies without a recorded decision in `docs/DECISIONS.md`.
- Never commit signing identities: team IDs and real bundle IDs go in the git-ignored
  `Config/Signing.local.xcconfig`.
- Keep one owner per truth (see the source-of-truth map). Update docs in the same commit as behaviour.

## Commands
| Purpose | Command |
|---|---|
| Core tests (fast, any Mac with Swift 6) | `scripts/verify.sh` (= `quick`) or `swift test --package-path Packages/ScreenLightCore` |
| Full engineering verification | `scripts/verify.sh full` (core tests, project lint, iOS 16 gate, and with Xcode: simulator build + UI tests + binary `minos`) |
| iOS 16 API gate without Xcode | `scripts/typecheck-app.sh` (app + widget vs `ios16.0-macabi`; not an iOS build) |
| Project structure lint | `python3 -I scripts/lint-project.py` (run after any `project.pbxproj` edit) |
| iOS build + UI tests (Xcode 26+; debug iOS 16 devices with Xcode 26.x, not 27) | `xcodebuild -project ScreenLight.xcodeproj -scheme ScreenLight -destination 'platform=iOS Simulator,name=iPhone 16' test` |
| Regenerate placeholder icon | `python3 -I scripts/make_icon.py App/ScreenLight/Assets.xcassets/AppIcon.appiconset/AppIcon.png` |

## Where to change what
- Gesture feel/tuning constants → `Packages/ScreenLightCore/Sources/ScreenLightCore/Gesture/GestureTuning.swift` only.
- Colour path → `Domain/Spectrum.swift`. Brightness curve/crossover → `Domain/BrightnessMapping.swift`.
- Interface colours → `Domain/SafePalette.swift`; views must draw only with `SafePalette`
  (no system Toggle/Slider/alert visuals, no literal colours except black scrims).
- Screen-light behaviour/state, mode routing, lifecycle → `Controller/LightController.swift` (the coordinator).
- Torch / inspection / capture / recognition state → `Tools/ToolController.swift` (sole owner);
  thermal and zoom rules → `Tools/ToolModels.swift` (`TorchPolicy`, `ZoomMapping`); recognition
  presentation, UPC/EAN, link safety → `Tools/RecognitionModels.swift`.
- Camera, torch, session (the only AVFoundation owner) → `App/ScreenLight/Platform/CaptureService.swift`;
  Photos and pending media → `Platform/MediaStore.swift`; Vision → `Platform/Recognizer.swift`.
- Native effects → `App/ScreenLight/Platform/`. Views → `App/ScreenLight/Views/` (tools in `Views/Tools/`).
- Widgets / controls → `App/ScreenLightWidgets/` (open `screenlight://light` only; URL routing in `App/IntentRouter.swift`).
- Permission purpose strings → `Config/ScreenLight-Info.plist`; privacy reasons → `App/ScreenLight/PrivacyInfo.xcprivacy`.
- External links / About copy → `App/ScreenLight/Content/AppInfo.swift` (links stay nil until owner-verified).
- New app source files need no project edit (Xcode synchronized folders). New targets do; run the project lint after.
- Never activate the torch, camera, microphone or Photos from launch, foreground return,
  interruption end or a URL; only from a deliberate in-app action (D-16).

## Testing conventions
- Logic lives in the core package so it is testable with `swift test`; inject `FakeClock`,
  `FakeDisplayDriver`, `InMemoryStateStore`, `FakeScheduler` (`Tests/.../Support/`).
- Gesture tests use synthetic traces (`Support/Traces.swift`); no sleeps, no real time.
- Test suites name the acceptance IDs (G01…, A/B/T/I/P/V/R/S…) they cover. Tool tests record
  driver commands and inject results as `CameraEvent`s (`Support/ToolFakes.swift`).
- Simulator/source evidence never counts as physical-device acceptance (`docs/ACCEPTANCE.md`).
