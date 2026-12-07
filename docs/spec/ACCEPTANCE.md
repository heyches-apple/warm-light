# Acceptance matrix
A = automated unit/integration/UI test; D = actual device/manual; R = source/configuration review. Record pass/fail/not run, evidence, device/OS, commit. All core cases required; enhancement cases only when implemented. Simulator is not proof of physical light output.

| ID | Method | Scenario and pass condition |
|---|---|---|
| G01 | A,D | Launch shows light immediately, no persistent controls or app-controlled bright flash; saved state restored. |
| G02 | A,D | Slow vertical drag changes intensity only, correct sign, no jump at contact; horizontal changes color only. |
| G03 | A,D | Equal-distance fast drag travels farther than slow drag; deliberate flick reaches correct endpoint from middle in each direction. |
| G04 | A | Bounds clamp; no wrap, NaN, or overshoot; repeated endpoint input stable. |
| G05 | A,D | Slight diagonal jitter preserves dominant axis; intentional diagonal changes both; small jitter changes neither. |
| G06 | A,D | Touch reveals meters immediately, vertical intensity/horizontal color, exact values, fade after release; no stale timer hides during active touch. |
| G07 | A,D | Single tap reveals meters without changing output; double tap toggles off/on retaining values; no flash on off-state first tap. |
| G08 | A,D | Long press opens menu without adjusting light or firing tap; outside tap dismisses; interrupted gestures cancel cleanly. |
| G09 | A,D | Lock blocks swipes and double taps; deliberate long press unlocks; accessible equivalent works. |
| G10 | A,D | Continuous color path reaches red and white, smooth intermediates; optional discrete mode shows progress to next threshold; detents do not force jumps in continuous mode. |
| G11 | A,D | Low-end intensity adjustment has fine resolution; hardware/pixel crossover has no visible jump; off distinct from minimum. |
| G12 | D | At deep red 2%, inspect all meters, menu, toggles, favorites, timer, settings, About, dialogs and transitions: no app-controlled brighter/cooler flash or persistent white/green UI. Repeat at amber and white. |
| G13 | A,D | Favorites create/apply/rename/edit/reorder/delete; persist after relaunch; delete last favorite safely; no arbitrary limit. |
| G14 | A,D | Timer starts/cancels, optional fade monotonic, expires off, releases idle timer; fade does not overwrite saved intensity. |
| G15 | A,D | Background during timer and return after expiry does not relight; timer policy documented and tested. |
| G16 | A,D | Capture original system brightness, adjust app, leave foreground, restore baseline; repeat with changed external baseline; no stale restoration. |
| G17 | A,D | Incoming call/interruption, app switching, rotation and return preserve appropriate state; no unexpected flash. |
| G18 | D,R | Forced termination and thermal/system override behavior observed and documented; no unsupported guarantee or fighting OS. |
| G19 | A,D | Keep-awake enabled prevents normal idle sleep while on; disabled/off/expiry/background release ownership. |
| G20 | A | Preferences survive relaunch; invalid values clamp; migration/corruption safe; stable favorites IDs and order. |
| G21 | A,D | Settings change sensitivity, momentum, detents, meter options, limits, haptics and startup policy; reset safe; limits consistent with current state. |
| G22 | D | VoiceOver adjustable controls, on/off, menu, lock, favorites and timer usable; Dynamic Type and reduced motion work; no gesture-only inaccessible dead end. |
| G23 | D | iPhone baseline and available newer devices, portrait/landscape, iPad if supported: meters fit safe areas, illumination fills screen, gestures consistent. |
| G24 | D | Test dark room, bedside reading and general light; slow precision and quick flick feel controllable; no accidental adjustments in lock. Record subjective calibration separately. |
| G25 | R,D | Airplane mode: all core features work; no accounts, ads, paywalls, trials, tracking or mandatory network. Inspect dependencies and privacy declarations. |
| G26 | R,D | About contains real version, instructions and privacy; external links only when configured and verified; no donation interruption or entitlement checks. |
| G27 | R | Main-only Git history for new work, coherent commits, clean build, test results, concise agent docs, no unrelated changes. |
| E01 | D,R | Supported Control Center/Shortcuts/Siri/Action Button/widget entry points open correct preset or app; no false promise of background illumination. |
| E02 | D,R | External supporter links and recognition/roadmap are optional, storefront compliant, and never affect core operation. |

## Test fixtures and closeout
Include synthetic timestamped traces for slow/fast equal displacement, flick each direction, noisy axis drag, diagonal, stationary hold, double tap, cancel, multitouch, orientation change. Inject fake monotonic clock, display driver and storage. Test lifecycle sequences and timer boundaries without sleeps. Use UI tests for menu/favorites/settings and screenshots for visual regressions; physical luminance/color must be checked on real hardware. Where measurement equipment unavailable, label visual observations qualitative. Record build/test commands from actual project, results and any untested cases. Do not mark complete while required cases remain failed or unverified; distinguish engineering completion from native acceptance.

## Expansion acceptance (owner-approved 2026-12-07; scope in `EXPANSION.md`)
Record each criterion separately as: implemented · automated verification passed ·
source-reviewed · simulator verified · physical-device verified · failed · blocked · not run.
Never collapse these into one completion status.

| ID | Scenario and pass condition |
|---|---|
| A01 | Normal launch enters Screen Light mode. |
| A02 | First launch uses conservative warm illumination. |
| A03 | No secondary permission prompts appear during startup. |
| A04 | No persistent secondary controls appear on the screen-light surface. |
| A05 | Torch and Inspection are accessible through the hidden menu. |
| A06 | Returning to Screen Light releases unnecessary hardware resources. |
| A07 | Relaunch never automatically starts a previous camera session or torch. |
| A08 | Existing gestures, meters, favorites and timer behaviour remain intact. |
| B01 | Application deployment target is iOS 16. |
| B02 | Core Swift package supports iOS 16. |
| B03 | No unguarded incompatible APIs remain. |
| B04 | Application builds with the declared deployment target. |
| B05 | Application installs and launches on an iPhone 8 running iOS 16. |
| B06 | Core screen-light functions operate on the iPhone 8. |
| B07 | Torch, inspection, capture and recognition operate within its hardware capabilities. |
| B08 | Smaller-screen layouts remain usable. |
| B09 | Modern integrations degrade gracefully on unsupported devices. |
| B10 | Compatibility regression checks are incorporated into CI. |
| T01 | Torch operates without showing camera footage. |
| T02 | Intensity gestures work predictably. |
| T03 | Fast flicks respect hardware-supported limits. |
| T04 | Double tap toggles the torch. |
| T05 | Single tap reveals transient indicators. |
| T06 | Torch preferences persist without automatic activation. |
| T07 | Thermal unavailability is handled safely. |
| T08 | No unnecessary microphone or media permissions are requested. |
| I01 | Live preview opens after deliberate activation. |
| I02 | Torch-to-inspection transition preserves illumination whenever supported. |
| I03 | Preview operates with torch on and off. |
| I04 | Torch intensity, zoom, display brightness and exposure remain independent. |
| I05 | Tap to focus works. |
| I06 | Focus and exposure locking work where supported. |
| I07 | Pinch and swipe gestures do not conflict. |
| I08 | Freeze frame does not automatically save media. |
| I09 | Frozen images can be inspected, recognized and explicitly saved. |
| I10 | Return to live preview works reliably. |
| I11 | Camera resources are released appropriately. |
| P01 | User can capture a still photograph. |
| P02 | Capture does not intentionally introduce photographic flash. |
| P03 | Torch illumination is preserved where hardware permits. |
| P04 | Capture feedback does not introduce an unnecessary white-screen flash. |
| P05 | Photos save successfully. |
| P06 | Permission denial and save failure have usable recovery behaviour. |
| V01 | Recording starts and stops reliably. |
| V02 | Recording status and duration are clear. |
| V03 | Selected torch illumination is preserved where hardware permits. |
| V04 | Silent recording works without microphone permission. |
| V05 | Audio recording works after explicit authorization. |
| V06 | Video saves successfully. |
| V07 | Interruptions finalize recoverable content. |
| V08 | Storage and export failures are handled safely. |
| R01 | On-demand OCR works entirely offline. |
| R02 | OCR works from supported current and frozen imagery. |
| R03 | Recognized text can be selected, corrected and copied. |
| R04 | Recognition failures and uncertainty are communicated. |
| R05 | OCR operates on the iPhone 8 within acceptable hardware limits. |
| R06 | Supported QR and barcode formats decode correctly. |
| R07 | Multiple detected codes can be distinguished. |
| R08 | Decoded contents can be copied and shared. |
| R09 | External links require explicit user confirmation. |
| R10 | Recognition processing stops when unnecessary. |
| S01 | Screen Light remains functional after secondary permission denial. |
| S02 | Hardware ownership does not conflict between modes. |
| S03 | No unexpected camera or torch activation occurs. |
| S04 | No unnecessary processing continues outside Inspection mode. |
| S05 | Lifecycle interruptions are handled safely. |
| S06 | Thermal restrictions are respected. |
| S07 | Display brightness is restored correctly. |
| S08 | No tracking, advertisements, paywalls or network-dependent recognition exist. |
| S09 | All core features operate in airplane mode. |
| S10 | Accessibility equivalents exist for gesture-driven functionality. |

Physical-device targets: iPhone 8 on iOS 16 (LCD, small screen, A11, torch, capture, OCR
accuracy/latency, barcodes, battery/thermal) and a modern OLED iPhone on current iOS (ultra-dim,
continuous-light capture, responsiveness, modern integrations); an intermediate device and an
iPad where available (no assumption that iPads have a torch). Record device model, OS, revision,
procedure, result and observations; keep measurements apart from subjective notes. Simulator and
static evidence cannot establish torch intensity, capture continuity, luminance, thermal
behaviour or iPhone 8 compatibility.
