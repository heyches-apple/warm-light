# AGENTS.md — Screen Light

Orientation for coding agents. This file holds rules and pointers, not changing state.
Current status and next actions: `docs/STATE.md` (CURRENT/NEXT block).

## What this is
Gesture-first iOS screen light (working name "Screen Light"). Free forever: no ads, tiers,
trials, accounts, tracking, payments or required network. Approved product spec:
`docs/spec/` (input package, owner-approved 2026-12-06; read `docs/spec/PRODUCT.md` first).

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
| Full engineering verification | `scripts/verify.sh full` |
| App type-check without Xcode | `scripts/typecheck-app.sh` (Catalyst SDK slice; not an iOS build) |
| iOS build + UI tests (needs Xcode 16+) | `xcodebuild -project ScreenLight.xcodeproj -scheme ScreenLight -destination 'platform=iOS Simulator,name=iPhone 16' test` |
| Regenerate placeholder icon | `python3 -I scripts/make_icon.py App/ScreenLight/Assets.xcassets/AppIcon.appiconset/AppIcon.png` |

## Where to change what
- Gesture feel/tuning constants → `Packages/ScreenLightCore/Sources/ScreenLightCore/Gesture/GestureTuning.swift` only.
- Colour path → `Domain/Spectrum.swift`. Brightness curve/crossover → `Domain/BrightnessMapping.swift`.
- Interface colours → `Domain/SafePalette.swift`; views must draw only with `SafePalette`
  (no system Toggle/Slider/alert visuals, no literal colours except black scrims).
- Behaviour/state → `Controller/LightController.swift` (the only state owner).
- Native effects → `App/ScreenLight/Platform/`. Views → `App/ScreenLight/Views/`.
- External links / About copy → `App/ScreenLight/Content/AppInfo.swift` (links stay nil until owner-verified).
- New app source files need no project edit (Xcode synchronized folders).

## Testing conventions
- Logic lives in the core package so it is testable with `swift test`; inject `FakeClock`,
  `FakeDisplayDriver`, `InMemoryStateStore`, `FakeScheduler` (`Tests/.../Support/`).
- Gesture tests use synthetic traces (`Support/Traces.swift`); no sleeps, no real time.
- Test suites name the acceptance IDs (G01…) they cover.
- Simulator/source evidence never counts as physical-device acceptance (`docs/ACCEPTANCE.md`).
