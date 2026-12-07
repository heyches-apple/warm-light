# Architecture

## Layers
```
App/ScreenLight (iOS target, SwiftUI + UIKit)          Packages/ScreenLightCore (pure Swift, swift test)
┌──────────────────────────────────────────┐           ┌──────────────────────────────────────────────┐
│ Views/        LightScreen, MeterOverlay, │  reads    │ Controller/LightController  (@MainActor,      │
│               MenuOverlay, Pages/*,      │◀──────────│   ObservableObject) — the ONLY state owner         │
│               Components/SafeControls    │           │                                              │
│ Platform/     TouchSurface ──TouchInput──┼──────────▶│ Gesture/GestureEngine + GestureTuning         │
│               UIKitDisplayDriver ◀───────┼───────────│ Display/BrightnessSession (sole brightness    │
│               UIKitHaptics, WakeScheduler│           │   writer) + DisplayDriver/Clock/Scheduler     │
│ App/          AppModel (composition root,│ lifecycle │   protocols                                   │
│               scene notifications)       ├──────────▶│ Domain/ Spectrum, BrightnessMapping,          │
│               IntentRouter, QuickActions │ commands  │   SafePalette, LightLevel, Settings,          │
│ Intents/      App Intents + Shortcuts    ├──────────▶│   Favorite, SleepTimer                        │
│ Content/      AppInfo (About, links)     │           │ Persistence/ PersistedState, StateStore       │
└──────────────────────────────────────────┘           └──────────────────────────────────────────────┘
```
Dependencies point one way: app → core. The core imports only Foundation and Combine (`ObservableObject`, iOS 16-compatible).

## Source-of-truth map (one writable owner per fact)
| Fact | Owner | Derived/consumers |
|---|---|---|
| Selected light (intensity, colour position) | `LightController.level` | output, palette, meters, persistence |
| On/off, lock, menu open, meter visibility | `LightController` | views |
| Effective output (fade, off, discrete colour) | computed: `LightController.output` | never stored |
| Settings and their valid ranges | `Settings` + `Settings.validated()` | controller, engine params, views |
| Favorites and their order | `LightController.favorites` (array order) | Favorites page, intents, quick actions |
| Persisted data | `PersistedState` JSON at Application Support/ScreenLight/state.json | — |
| System brightness baseline | `BrightnessSession` (memory only) | — |
| Running sleep timer | `LightController.timer` (memory only) | — |
| Gesture constants | `GestureTuning` | engine |
| Colour landmarks | `Spectrum.landmarks` | colour path, meters, names, favorites auto-names |
| Interface colours | `SafePalette` | every view |
| External URLs | `AppInfo.links` (all nil until owner-verified) | About page |
| Product requirements | `docs/spec/` (approved input) | this repo's docs reference it |

## Data flow
1. `TouchSurfaceView` (UIKit) forwards raw touches with `UITouch.timestamp` as `TouchInput`.
2. `GestureEngine` (pure state machine: idle → pressing → dragging | consumed | blocked) emits
   `GestureEvent`s: touchBegan, adjust, flick, tap(count), longPress, touchEnded, cancelled.
3. `LightController.apply` maps events to state changes, gated by on/off, lock and menu.
4. Derived `output` (hardware brightness + pixel-attenuated colour) is pushed to
   `BrightnessSession` (writes only on change) and rendered by `LightScreen`.
5. Deferred work (long press, meter fade, lock hint, save debounce, timer fade/expiry) is driven
   by `tick()` at `nextDeadline`; the app's `MainActorWakeScheduler` schedules exactly one wake.

## Lifecycle and brightness policy (D-08)
| Event | Behaviour |
|---|---|
| Launch | Surface renders **black** until the first brightness write, then the light. Launch screen is black. |
| willEnterForeground | Evaluate timer first (expired → off), acquire brightness (capture baseline, write target), render. |
| didBecomeActive | If the session survived an interruption: adopt any human-speed external change as the new baseline, re-apply target. |
| willResignActive (Control Center, banners, app switcher) | Cancel gesture, save. Restore baseline **only if it is not brighter** than our light (never brighten a visible light). |
| didEnterBackground | Render black (snapshot), restore baseline, release keep-awake, save. |
| willTerminate | Restore baseline (if still held), release keep-awake, save. |
| External brightness change while active | Always becomes the restore baseline. **Decrease:** respected; stop writing until the user adjusts intensity. **Increase** (auto-brightness): the light's level is re-asserted, at most once per 2 s, so the light never stays brighter than chosen (D-08 b). Notifications within 0.75 s of our own write are ignored as echoes. |
| External change while inactive (Control Center) | Adopted as baseline and the session yields; on return to active the target is re-applied. |
| Forced termination / crash | No callback: iOS decides what brightness remains. No guarantee is claimed. |

Keep-awake (idle timer disabled) = keepAwake setting ∧ light on ∧ foreground.

## Brightness mapping (D-05)
`intensity` (0…1, perceptual) → luminance `L = floor + (1 − floor)·i^2.7` (floor 0.0015, so minimum ≠ off).
Above the crossover `X = 0.06` hardware brightness carries `L`; below it hardware is 0 and pixel
attenuation carries `L/X`. Both components are continuous at the crossover. All constants are in
`BrightnessCalibration` and are unmeasured starting points.

## Testing seams
`DisplayDriver`, `MonotonicClock` (uptime + continuous), `WakeScheduler`, `HapticsDriver`,
`StateStore` are protocols; fakes live in `Packages/ScreenLightCore/Tests/ScreenLightCoreTests/Support/`.
