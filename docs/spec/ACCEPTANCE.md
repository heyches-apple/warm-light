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
