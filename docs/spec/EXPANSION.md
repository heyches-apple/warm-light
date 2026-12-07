# Approved expansion — torch, inspection, capture, recognition, iOS 16 (owner-approved 2026-12-07)

Adds to `PRODUCT.md`; does not replace it. Acceptance IDs (A, B, T, I, P, V, R, S) are defined
in `ACCEPTANCE.md`; evidence lives in `../ACCEPTANCE.md`.

## Identity and startup (non-negotiable)
Warm Light / Screen Light stays a gesture-first screen light: *the screen is the light, gestures
are the controls, everything else stays out of the way.* Secondary tools help illuminate,
inspect, read and document physical objects; the app is not a camera, scanner or photo suite.
- Every normal launch enters Screen Light, restoring colour/intensity per preferences (first
  launch: conservative warm default). Never restore an active torch, camera session or recording.
- No camera, microphone or Photos prompt at startup; no torch, camera, scanning or navigation
  controls on the screen-light surface; no startup promotions or mode pickers.
- Secondary tools are entered deliberately from the hidden long-press menu. Interruptions and
  foreground returns never count as permission to activate the camera or torch.
- Every existing screen-light capability is preserved and not weakened.

## Platform
iOS 16.0 minimum; iPhone 8 (A11, LCD) is the oldest supported iPhone. One app, one codebase;
newer OS integrations guarded by availability checks; hardware detected at run time. Identical
light output across LCD and OLED is not promised.

## Navigation
Hidden menu gains **Rear torch** and **Inspect with camera** (only where the hardware exists)
and, inside a tool, **Screen light**. Torch → Inspection keeps the torch lit. Returning to
Screen Light turns the torch off and releases the camera.

## Rear torch
On/off and supported intensity, no camera preview, nearly black screen, transient meter on
contact. Vertical swipe = intensity (acceleration and flicks to permitted extremes), double tap =
toggle, single tap = reveal controls, long press = menu, horizontal = nothing. Intensity is
remembered, never auto-activated. Respect availability, thermal limits and interruptions; never
simulate precision the hardware lacks; distinguish requested from effective level where it
matters; torch-only use needs no image processing, microphone or Photos.

## Illuminated inspection
Live rear camera with independent torch (on or off), zoom within hardware limits, tap to focus,
auto focus/exposure, focus/exposure lock where supported, exposure compensation, independent
display brightness, freeze frame, photo, video, on-demand OCR and QR/barcode recognition.
Gestures: vertical = torch, horizontal and pinch = zoom, tap = focus, double tap = torch, long
press = menu, dedicated photo and record controls. A double tap must not focus; pinch must not
change torch; buttons must not trigger gestures; long press changes nothing; gestures never stop
a recording. Torch intensity, zoom, display brightness and exposure stay separate. Minimal
persistent chrome is allowed here (capture, recording status, safe exit).

## Capture
- Photos: continuous light — no photographic flash, no intentional torch pulse; capture with
  torch off allowed; confirmation without a white flash; save to Apple Photos with minimum
  permission; share/export; temporary files cleaned up; failures reported with retry — a
  captured image is never silently discarded.
- Video: start/stop without changing the torch, clear indicator and elapsed time, torch
  adjustable while recording, saved to Photos, safe finalisation on interruption/storage
  exhaustion/lifecycle, recovery when saving fails. Audio optional; microphone requested only when
  the user enables sound; denial never blocks silent video. Conservative default quality with
  simple, reliable quality choice.
- Freeze frame: not a photo; clearly frozen vs live; explicit return to live; magnify, recognise
  and explicitly save/share the frozen image; no processing while frozen beyond need.

## Recognition (entirely on device)
- Text: on demand via Vision `VNRecognizeTextRequest` (iOS 16-compatible; VisionKit live scanning
  is not required); from current or frozen imagery; editable, selectable, copyable, shareable;
  line structure kept; English and Spanish where available; identifiers never silently
  autocorrected; uncertainty communicated; retry possible. No continuous OCR, no cloud, no network.
- Codes: QR, Data Matrix, UPC-A/E, EAN-8/13, Code 128, Code 39 (UPC-A may arrive as EAN-13);
  show the actual content; copy, share, explicit link opening with enough detail to judge the
  link; choose among several codes; never auto-open or execute encoded actions. No product
  databases, generators, lookups or history.

## Bounded refinements
Optional grid/crosshair, mirrored preview/frozen image, focus/exposure lock, exposure
compensation, quality selection, capture/recognition feedback — only where reliable.

## Permissions
| Capability | Permission |
|---|---|
| Screen Light | none |
| Rear torch | only if technically required |
| Live inspection, photo | camera, when deliberately entered |
| Silent video | no microphone |
| Video with sound | microphone, when the user enables sound |
| Save to Photos | add-only |
| OCR / codes | nothing extra; no network |
Denial of any secondary permission never affects Screen Light and has a recovery route.

## Unchanged business policy
Free for everyone, no ads, tiers, trials, quotas, accounts, tracking or payment code. About keeps
the approved community approach with no fabricated links (D-12).

## Also in scope (engineering closeout)
Native build and UI tests, brightness lifecycle remediation, calibration, accessibility,
orientation/iPad, Siri/Shortcuts, quick actions, Action Button where supported, Lock Screen
widget (compatible APIs), Control Center control on newer OS, CI, documentation. Modern
integrations must not raise the minimum OS. A shortcut that opens a secondary tool directly
needs explicit owner authorization and must never alter normal startup.

## Excluded
General camera replacement, editing, document management/PDF scanning, continuous live OCR,
object recognition, cloud AI, product lookup, shopping, QR generation, media libraries, social,
accounts, strobe/SOS/entertainment, advertising or payment infrastructure.
