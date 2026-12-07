# Architecture

## Layers
```
App/ScreenLight (iOS app, SwiftUI + UIKit)              Packages/ScreenLightCore (pure Swift, swift test)
┌──────────────────────────────────────────┐            ┌───────────────────────────────────────────────┐
│ Views/     RootView (mode switch, menu,  │   reads    │ Controller/LightController  — the coordinator  │
│            notices), LightScreen, Meter- │◀───────────│   (@MainActor ObservableObject): screen light, │
│            Overlay, MenuOverlay, Pages/*,│            │   mode routing, one GestureEngine, one         │
│            Tools/ (Torch, Inspection,    │            │   BrightnessSession, one wake scheduler        │
│            Recognition, camera views)    │            │   └─ tools: ToolController — sole owner of     │
│ Platform/  TouchSurface ──TouchInput─────┼───────────▶│        torch / camera / capture / recognition  │
│            UIKitDisplayDriver, Haptics,  │            │        state (Tools/)                          │
│            WakeScheduler                 │            │ Gesture/  GestureEngine + GestureTuning        │
│            CaptureService ◀──commands────┼────────────│ Display/  BrightnessSession + driver protocols │
│              (camera, torch, session)    │──events───▶│ Tools/    ToolController, ToolModels,          │
│            MediaStore, Recognizer        │            │           RecognitionModels, ToolDrivers       │
│ App/       AppModel (composition root,   │ lifecycle  │ Domain/   Spectrum, BrightnessMapping,         │
│            scene + thermal notifications)├───────────▶│           SafePalette, LightLevel, Settings,   │
│            IntentRouter, QuickActions,   │ commands   │           Favorite, SleepTimer                 │
│            URL routing                   ├───────────▶│ Persistence/ PersistedState (schema 2),        │
│ Intents/   App Intents + Shortcuts       │            │           StateStore                           │
│ Content/   AppInfo (About, links)        │            └───────────────────────────────────────────────┘
└──────────────────────────────────────────┘
App/ScreenLightWidgets (extension): Lock Screen widget + iOS 18 control → screenlight://light
```
Dependencies point one way: app → core. The core imports only Foundation and Combine
(`ObservableObject`, iOS 16-compatible). Native frameworks (AVFoundation, Vision, Photos,
WidgetKit) appear only in the app and extension.

## Source-of-truth map (one writable owner per fact)
| Fact | Owner | Derived/consumers |
|---|---|---|
| Selected light (intensity, colour position) | `LightController.level` | output, palette, meters, persistence |
| On/off, lock, menu open, meter visibility | `LightController` | views |
| Effective output (fade, off, discrete colour, mode) | computed: `LightController.output` | never stored |
| App mode (screen light / torch / inspection) | `ToolController.mode` (memory only) | `LightController.output`, palette, keep-awake, gesture routing, `RootView` |
| Torch requested on/off | `ToolController.torchOn` (memory only) | `CaptureService` (sole hardware writer) |
| Torch effective level, availability | hardware readback → `ToolController.effectiveTorchLevel` | torch meter |
| Camera session requested / running, interruption | `ToolController` | inspection view |
| Zoom, exposure bias, focus lock (session only) | `ToolController` | `CaptureService` |
| Frozen frame | `ToolController.frozen` (id) + image bytes in `MediaStore` memory | frozen view, recognition |
| Unsaved captured media | `ToolController.media` + files in Application Support/ScreenLight/PendingMedia | media strip; re-offered after relaunch |
| Recognition state and results | `ToolController.recognition` (memory only) | recognition panel |
| Tool preferences (torch intensity, preview brightness, grid, mirror, sound, quality) | `ToolController.prefs` → `PersistedState.tools` | views, drivers |
| Settings and their valid ranges | `Settings` + `Settings.validated()` | controller, engine params, views |
| Favorites and their order | `LightController.favorites` (array order) | Favorites page, intents, quick actions |
| Persisted data | `PersistedState` JSON at Application Support/ScreenLight/state.json | — |
| System brightness baseline | `BrightnessSession` (memory only) | — |
| Running sleep timer | `LightController.timer` (memory only) | — |
| Gesture constants | `GestureTuning` | engine |
| Colour landmarks | `Spectrum.landmarks` | colour path, meters, names, favorites auto-names |
| Interface colours | `SafePalette` (via `LightController.palette`) | every view |
| Torch thermal caps, zoom scale | `TorchPolicy`, `ZoomMapping` | tool controller, meters |
| External URLs | `AppInfo.links` (all nil until owner-verified) | About page |
| Launch URLs | `LaunchCommand(url:)` | widgets, controls |
| Product requirements | `docs/spec/` (approved input incl. `EXPANSION.md`) | this repo's docs reference it |

## Hardware ownership (D-16, D-17)
- **Display brightness / idle timer:** `BrightnessSession` (only via `LightController`). Tools ask
  for a different target through `LightController.output`; they never write brightness.
- **Rear camera device, torch, capture session:** `CaptureService` / `CaptureWorker`, one serial
  queue, one `AVCaptureSession` (video input, photo output, movie output, optional mic input).
  Torch requests are coalesced; only the latest level is applied. The torch can be driven with no
  session (torch mode) and survives session start/stop (torch ↔ inspection).
- **Photos:** `MediaStore`, add-only authorization, writes only on explicit save.
- **Vision:** `Recognizer`, its own queue, one request at a time, cancellable; stale results dropped.

## Modes and transitions (all deliberate; D-16)
| From → to | How | Effect |
|---|---|---|
| launch → Screen Light | always | mode is never persisted; torch/camera untouched |
| Screen Light → Torch | menu "Rear torch" (hardware only) | torch on at saved intensity; no session, no permission |
| Screen Light → Inspection | menu "Inspect with camera" | camera permission asked if undetermined; session starts; torch on |
| Torch ↔ Inspection | menu, torch screen button | torch stays lit; session started / stopped |
| Tool → Screen Light | menu, top-left button, any favorite/intent/quick action/URL | recording finalised, recognition cancelled, frozen still discarded unless saved, session stopped, torch off, light output restored |
| any → background | system | torch off, recording finalised, session stopped, busy recognition cancelled; mode and a frozen frame stay |
| background → foreground | system | **nothing reactivates**; inspection shows "Camera paused · Resume", torch shows off |
| camera interruption | system | torch request off; session resumes by itself when the interruption ends, torch does not |

## Gestures per mode (one engine)
| Gesture | Screen Light | Torch | Inspection (live) |
|---|---|---|---|
| Vertical drag / flick | intensity | torch intensity (when on) | torch intensity (when on) |
| Horizontal drag | colour | — | zoom (log scale; flicks ignored) |
| Pinch | — (blocks) | — (blocks) | zoom (native recognizer; engine blocked → torch untouched) |
| Tap | meters | reveal controls (3 s) | focus after the 0.30 s double-tap window + reveal |
| Double tap | light off/on | torch off/on | torch off/on (cancels pending focus) |
| Long press | menu / unlock | menu | menu |
Frozen frames use a native zoom/pan scroll view instead of the gesture surface. Buttons sit above
the surface, so pressing them never reaches the engine.

## Data flow
1. `TouchSurfaceView` (UIKit) forwards raw touches with `UITouch.timestamp` as `TouchInput`.
2. `GestureEngine` (pure state machine: idle → pressing → dragging | consumed | blocked) emits
   `GestureEvent`s: touchBegan, adjust, flick, tap(count), longPress, touchEnded, cancelled.
3. `LightController.apply` maps events to state changes (screen light) or forwards them to
   `ToolController.handle` (tool modes), gated by on/off, lock and menu.
4. Derived `output` (hardware brightness + pixel-attenuated colour, or black + tool brightness)
   is pushed to `BrightnessSession` (writes only on change) and rendered.
5. Deferred work (long press, meter/indicator fade, lock hint, save debounce, timer fade/expiry,
   brightness re-assertion, deferred focus, notices) is driven by `tick()` at `nextDeadline`;
   the app's `MainActorWakeScheduler` schedules exactly one wake.
6. Native drivers report back as `CameraEvent`s (main actor, in order) → `ToolController.handle`.

## Lifecycle and brightness policy (D-08)
| Event | Behaviour |
|---|---|
| Launch | Surface renders **black** until the first brightness write, then the light. Launch screen is black. |
| willEnterForeground | Evaluate timer first (expired → off), acquire brightness (capture baseline, write target), render. Tools re-read permissions; nothing is activated. |
| didBecomeActive | If the session survived an interruption: adopt any human-speed external change as the new baseline, re-apply target. |
| willResignActive (Control Center, banners, app switcher) | Cancel gesture and pending focus, save. Restore baseline **only if it is not brighter** than our light (never brighten a visible light). |
| didEnterBackground | Render black (snapshot), release tools (torch off, recording finalised, session stopped), restore baseline, release keep-awake, save. |
| willTerminate | Torch off, stop recording/session, restore baseline (if still held), release keep-awake, save. |
| External brightness change while active | Always becomes the restore baseline. **Decrease:** respected; stop writing until the user adjusts intensity. **Increase** (auto-brightness): the light's level is re-asserted, at most once per 2 s, so the light never stays brighter than chosen (D-08 b). Notifications within 0.75 s of our own write are ignored as echoes. |
| External change while inactive (Control Center) | Adopted as baseline and the session yields; on return to active the target is re-applied. |
| Thermal state change | Torch capped at 50 % from `serious`, forced off at `critical` (D-17); the OS may also make the torch unavailable. |
| Forced termination / crash | No callback: iOS decides what brightness remains; the torch is turned off by the OS with the process. No guarantee is claimed. Movie files are fragment-written; unsaved media files are re-offered next launch. |

Keep-awake (idle timer disabled) = keepAwake setting ∧ foreground ∧ (screen light on | torch on | inspecting).

Display output by mode: Screen Light = mapping below; Torch = black pixels, backlight
`min(light's hardware level, 0.3)` (never brighter than the light was); Inspection = black
around the camera image, backlight = preview-brightness preference (independent of torch and
exposure).

## Permissions (D-16)
| Use | Prompt | When |
|---|---|---|
| Screen light, torch, recognition | none | — |
| Inspection, photo, video | camera | first deliberate entry into Inspect |
| Video with sound | microphone | when the user turns on "Record sound with video" |
| Save photo/video | Photos add-only | first save |
Denied → in-place card with Open Settings (camera), notice (microphone, Photos); the screen light
and torch keep working. Purpose strings: `Config/ScreenLight-Info.plist`.

## Brightness mapping (D-05)
`intensity` (0…1, perceptual) → luminance `L = floor + (1 − floor)·i^2.7` (floor 0.0015, so minimum ≠ off).
Above the crossover `X = 0.06` hardware brightness carries `L`; below it hardware is 0 and pixel
attenuation carries `L/X`. Both components are continuous at the crossover. All constants are in
`BrightnessCalibration` and are unmeasured starting points. LCD (iPhone 8) vs OLED: see D-22.

## Testing seams
`DisplayDriver`, `MonotonicClock` (uptime + continuous), `WakeScheduler`, `HapticsDriver`,
`StateStore`, `CameraDriver`, `MediaDriver`, `RecognitionDriver` are protocols; fakes live in
`Packages/ScreenLightCore/Tests/ScreenLightCoreTests/Support/` (`Fakes.swift`, `ToolFakes.swift`).
Reference tests for the conventions: `ControllerGestureTests` (traces through the full stack),
`ToolControllerTests` (driver commands recorded, results injected as `CameraEvent`s).
