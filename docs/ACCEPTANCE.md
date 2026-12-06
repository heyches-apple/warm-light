# Acceptance evidence

Matrix definition: `docs/spec/ACCEPTANCE.md`. Methods: **A** automated, **D** physical device,
**R** source/configuration review. Simulator or source evidence never satisfies **D**.

## Evidence log
| Date | Revision | Environment | Command | Result |
|---|---|---|---|---|
| 2026-12-06 | `af27c93` | macOS 15.7.9 (arm64), Command Line Tools only, Swift 6.1.2, no Xcode | `scripts/verify.sh full` | Core: **104/104 Swift Testing tests passed**. Plists, asset JSON, pbxproj, scheme: parse OK. App type-check (Catalyst SDK slice): **0 errors, 0 warnings**. xcodebuild iOS build, UI tests: **NOT RUN** (no Xcode). |
| 2026-12-06 | `af27c93`…HEAD | same | Independent static review (read-only agent) of app layer, controller, brightness session | 12 findings; fixed: slider touch-down capture, root menu overflow, light scroll indicator, system-blue tint/buttons, snapshot cover, Siri parameter refresh, rename loss, UI-test scrolling, fade-cancel jump, pbxproj package link. Open device risks: D-08 (a), (b). |
| 2026-12-06 | see `git log -1` after this row | same | `scripts/verify.sh full` | Core **106/106 passed**; lint OK; type-check 0 errors. xcodebuild NOT RUN. |
| 2026-12-06 | `af27c93` | same | `grep` review for networking, URLs, StoreKit, ad and tracking APIs, UserDefaults | No matches in app or core sources (only the plist DTD header). Imports: Foundation, Observation, SwiftUI, UIKit, AppIntents, XCTest (tests). No package dependencies. |

**Engineering status:** core implementation, automated core tests and documentation are complete.
**Native acceptance status:** NOT STARTED. No iOS build, simulator run, UI-test run or device check
has happened (no Xcode or device on the build machine).

## Matrix
Status per method: PASS · FAIL · NOT RUN · N/A. "A" cites the test suites/cases in
`Packages/ScreenLightCore/Tests/ScreenLightCoreTests/` (core) or `App/ScreenLightUITests/` (UI, not yet run).

| ID | A | D | R | Automated evidence / notes |
|---|---|---|---|---|
| G01 | PASS | NOT RUN | — | `firstLaunchIsWarmDimAmberAndOn`, `launchRendersBlackUntilDisplayAcquired`, `savedStateIsRestored`, `restoreOnLaunchOffUsesConservativeDefault`; UI `testLaunchShowsNoPersistentControls` (not run) |
| G02 | PASS | NOT RUN | — | `slowUpwardDragBrightensOnlyAndDownDims`, `slowHorizontalDragChangesColorOnlyRightIsWhiter`, `noJumpAtContact`, `slowDragMagnitudeIsProportionalToScreenFraction` |
| G03 | PASS | NOT RUN | — | `fastDragTravelsFartherThanSlowOverEqualDistance`, `flickReachesEndpointDirection` ×4, `pausingBeforeLiftIsNotAFlick`, `slowDragIsNotAFlick`, `refreshRateDoesNotChangeSlowDragResult` (60/120 Hz), `flickJumpsToEndpointAndRespectsLimits` |
| G04 | PASS | — | — | `boundsClampWithoutWrapOrOvershoot`, `nonFiniteInputsNeverEscape`, `nonMonotonicTimestampsAreIgnoredSafely` |
| G05 | PASS | NOT RUN | — | `noisyVerticalDragStaysVertical`, `intentionalDiagonalAdjustsBoth`, `smallJitterChangesNeither` |
| G06 | PASS | NOT RUN | — | `metersAppearOnTouchAndFadeAfterRelease`, `noStaleHideDuringActiveTouch`, `meterDurationIsConfigurable` |
| G07 | PASS | NOT RUN | — | `singleTapRevealsMetersWithoutChangingOutput`, `doubleTapTogglesOffAndOnRetainingValues`, `firstTapWhileOffShowsNothing`, `dragWhileOffDoesNothing`, engine tap tests |
| G08 | PASS | NOT RUN | — | `longPressOpensMenuWithoutChangingLight`, `touchesAreIgnoredWhileMenuOpen`, `multitouchCancelKeepsLightStable`, engine long-press/cancel tests; UI `testLongPressOpensMenuAndScrimDismisses` (not run) |
| G09 | PASS | NOT RUN | — | `lockBlocksSwipesAndDoubleTaps`, `ordinaryLongPressDoesNotUnlockButDeliberateOneDoes`, `accessibleLockEquivalent` |
| G10 | PASS | NOT RUN | — | Spectrum suite: exact endpoints/landmarks, monotonic channels + luminance, smoothness, discrete thresholds, no forced jumps in continuous mode |
| G11 | PASS | NOT RUN | — | Brightness suite: strictly increasing, fine low end, continuous crossover, monotonic components, off ≠ minimum |
| G12 | partial | NOT RUN | — | `noColorIsBrighterOrCoolerThanTheLight`, `offStatePaletteIsNoBrighterThanMinimumLight`, `readableMenusIsOptInAndKeepsHue`. Device inspection at red 2% / amber / white still required. |
| G13 | PASS | NOT RUN | — | Favorites suite (CRUD, reorder, persist, delete last, 500 favorites, clamping); UI `testFavoritesCreateEditReorderDelete` (not run) |
| G14 | PASS | NOT RUN | — | `cancellingMidFadeRampsUpWithoutJump`, `timerStartsCancelsAndExpiresOff`, `fadeIsMonotonicAndDoesNotOverwriteSavedIntensity`, SleepTimer model tests; UI `testTimerStartAndCancel` (not run) |
| G15 | PASS | NOT RUN | — | `returningAfterExpiryInBackgroundDoesNotRelight`, `timerContinuesWhileBackgroundedAndIsStillRunningIfNotExpired`. Policy: D-09 |
| G16 | PASS | NOT RUN | — | `baselineCapturedAndRestoredOnBackground`, `externallyChangedBaselineIsRecapturedNotStale`, `restoreHappensExactlyOncePerSession`, `externalChangeWhileActiveIsRespectedNotFought`, `ownWriteEchoIsNotTreatedAsExternal`, `rampReadbackRightAfterWriteIsNotAdoptedAsBaseline` |
| G17 | PASS | NOT RUN | — | `interruptionDoesNotBrightenVisibleLight`, `interruptionRestoresDimmerBaselineImmediately`, `controlCenterChangeWhileInactiveBecomesBaseline`, `backgroundRendersBlackForSnapshotAndCancelsGesture`, `stateSurvivesInterruptionAndRotationCancel` |
| G18 | — | NOT RUN | PASS (policy) | Policy documented (ARCHITECTURE lifecycle table, D-08): no guarantee after forced termination; no thermal bypass; external changes not fought. Device observation outstanding. |
| G19 | PASS | NOT RUN | — | `keepAwakeOwnership` (on/off, setting, background, foreground, terminate), expiry release in `timerStartsCancelsAndExpiresOff` |
| G20 | PASS | — | — | Persistence suite: round trip, clamping, corrupt favorite dropped, corrupt file preserved, legacy migration, unknown fields, save failure, temporary state not persisted |
| G21 | PASS | NOT RUN | — | Settings suite (limits clamp, sensitivity, discrete mode, reset, debounce); haptics/meter tests; UI `testSettingsToggleAndReset` (not run) |
| G22 | — | NOT RUN | — | Implemented: adjustable surface, Warmer/Cooler/Turn off/Lock/Open menu actions, `accessibilityRepresentation` for custom controls, Dynamic Type text styles, reduce-motion disables animations. Unverified. |
| G23 | — | NOT RUN | — | Implemented: iPhone portrait+landscape, iPad all orientations, meters inside safe areas, rotation cancels gestures. Unverified. |
| G24 | — | NOT RUN | — | Subjective calibration of tuning (D-05, D-07) outstanding. |
| G25 | — | NOT RUN | PASS | Source review (evidence log): no network/ads/tracking/payment code, no dependencies, privacy manifest declares no tracking/collection (boot-time API reason 35F9.1). Airplane-mode device run outstanding. |
| G26 | — | NOT RUN | PASS | About shows bundle version, gesture guide, privacy, release history; all external links nil and hidden (D-12); no donation prompts or entitlement checks. UI `testAboutShowsVersionAndNoDonationPrompt` (not run). |
| G27 | — | — | PASS | Main-only history, coherent commits, no branches, docs updated with behaviour. "Clean build" covered only by type-check (no Xcode). |
| E01 | — | NOT RUN | partial | App Intents + App Shortcuts + quick actions implemented (all open the app). Control Center / Lock Screen widgets not implemented (D-13). |
| E02 | — | N/A | PASS | No supporter links configured; nothing affects core operation. |

## Native verification checklist (to run on hardware)
Record for each: device model, iOS version, commit, PASS/FAIL, notes (observations qualitative
unless measured). Start with an Xcode build (`scripts/verify.sh full` runs simulator UI tests).

1. **Build:** open project in Xcode 16+, accept any project-format upgrade, set team in
   `Config/Signing.local.xcconfig`, build for iPhone 14 (or the oldest available) and a current OLED iPhone.
2. **G01/G12 launch:** at night with system brightness 80%, launch cold and warm: no white or bright
   frame; light appears dim amber on first launch.
3. **G02–G05 gestures:** slow up/down/left/right; fast vs slow equal distance; flick from middle each
   direction; noisy vertical drag; deliberate diagonal; tiny jitter. Try 60 Hz and 120 Hz devices.
4. **G06–G09:** meters on contact and fade; single tap; double tap off/on; first tap while off shows
   nothing; long press menu; outside tap dismisses; second finger cancels; lock blocks; 1 s hold unlocks.
5. **G10/G11:** continuous red → white smoothness, discrete mode next-threshold marker; lowest
   intensities: fine steps, no visible jump near the hardware/pixel crossover, off darker than minimum.
6. **G12:** at deep red 2%, amber, white: open every menu page, toggles, sliders, favorites edit
   (including rename keyboard), timer, settings reset confirmation, About, transitions — note any
   brighter/cooler pixel. Repeat with True Tone, Night Shift and Reduce White Point on.
7. **G14/G15/G19:** 1-minute timer with fade; lock device during timer and wake after expiry —
   light must stay off; idle sleep with keep-awake on/off.
8. **G16–G18:** system brightness 70% → use app → home → brightness back to 70%; change brightness
   in Control Center while app is backgrounded, return, leave → new value restored; pull Control
   Center over the light → screen must not get brighter; incoming call; app switcher; rotation;
   force-quit from switcher (record what iOS does); hot device (record any throttling).
   Specifically check D-08 risks: (a) after going Home from a dim light with a brighter baseline,
   is system brightness restored? (b) with auto-brightness on, does a room-light change leave the
   light brighter than chosen? App switcher thumbnail must be black.
9. **G22:** VoiceOver: adjust intensity, actions rotor (Warmer/Cooler/Turn off/Lock/Open menu),
   menu navigation, favorites, timer; largest Dynamic Type; Reduce Motion.
10. **G23:** iPhone portrait/landscape, iPad all orientations: meters inside safe areas, light fills screen.
11. **G24:** dark room, bedside reading, general light; record subjective tuning notes separately.
12. **G25:** airplane mode: every feature works.
13. **E01:** Shortcuts app actions, Siri phrase, Action Button (iPhone 15 Pro+), Home Screen quick actions.
