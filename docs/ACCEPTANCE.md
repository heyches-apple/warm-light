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

| 2026-12-07 | `836efe0`…`fbb7826` | macOS 15.7.9 (arm64), Command Line Tools only, Swift 6.1.2, no Xcode, no simulator, no device; `git fetch` impossible (no GitHub credentials) | `scripts/verify.sh full` at `fbb7826` | Core: **189/189 Swift Testing tests passed** (22 suites). Isolation-trap guard, deployment-target consistency, project object-graph lint: PASS. App + widget type-check vs `ios16.0-macabi`: **0 errors, 0 warnings**. xcodebuild, simulator, UI tests, binary `minos`: **NOT RUN** (no Xcode). |
| 2026-12-07 | `bdfd33d`…`43c2ecd` | same | Two independent read-only review agents (core state machine; native AVFoundation/Vision/Photos layer) | 18 findings (8 core, 10 native), all fixed in `7f7e727` and `fbb7826` with regression tests where testable. Most severe: Swift 6 `@MainActor` inference on permission/Photos callbacks → runtime trap on first grant and every save (reproduced in SIL; fixed + grep guard). |
| 2026-12-07 | `fbb7826` | Apple "Xcode support" and "Upcoming requirements" pages, read 2026-12-07 | WebFetch | Xcode 26.x debugs iOS 15+ devices; Xcode 27.x debugs only iOS 17+; App Store uploads need the iOS 26 SDK and iOS 13+ targets (D-01). |
| 2026-12-07 | `fbb7826` | same as first row | `grep` review for networking, URLs, StoreKit, ads, tracking | No URLSession/network code, no StoreKit, no ad/analytics SDKs, no dependencies. Only URLs: `UIApplication.openSettingsURLString`, user-confirmed QR links, `screenlight://`. Privacy manifest: no tracking/collection; reasons 35F9.1 (boot time), E174.1 (disk space). |

**Engineering status:** screen light, iOS 16 migration, rear torch, inspection, photo/video,
freeze, recognition, widgets/controls implemented; 189 automated core tests pass; app and
widget sources type-check against the iOS 16 API slice.
**Native acceptance status:** NOT STARTED. No iOS build, simulator run, UI-test run or device check
has happened (no Xcode or device on the build machine). Nothing below marked "D" or "Sim" has run.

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
| G16 | PASS | NOT RUN | — | `baselineCapturedAndRestoredOnBackground`, `externallyChangedBaselineIsRecapturedNotStale`, `restoreHappensExactlyOncePerSession`, `externalDecreaseWhileActiveIsRespectedNotFought`, `autoBrightnessRiseWhileActiveIsCounteredAndBecomesBaseline`, `riseReassertionIsRateLimitedAndCompletedByDeadline`, `riseInsideEchoGraceIsRecheckedAfterTheGrace`, `pendingReassertionIsCancelledWhenTheSceneGoesInactive`, `ownWriteEchoIsNotTreatedAsExternal`, `rampReadbackRightAfterWriteIsNotAdoptedAsBaseline` |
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
| E01 | — | NOT RUN | PASS (source) | App Intents + App Shortcuts + quick actions (iOS 16 APIs, all open the app); Lock Screen widget (iOS 16+) and Control Center control (iOS 18+) in the `ScreenLightWidgets` extension via `screenlight://light` (D-19). Extension never built. |
| E02 | — | N/A | PASS | No supporter links configured; nothing affects core operation. |

## Expansion matrix (definitions: `docs/spec/ACCEPTANCE.md`, scope: `docs/spec/EXPANSION.md`)
Columns are separate claims (never merged): **Impl** implemented in source · **Auto** automated
verification · **Review** source/configuration review · **Sim** simulator · **Device** physical
device. Values: PASS · FAIL · BLOCKED (environment lacks Xcode/simulator/device) · NOT RUN · N/A.
Automated evidence is core-package tests (fakes for camera/media/Vision); it proves the state
machine and policies, not AVFoundation, Vision or Photos behaviour.

| ID | Impl | Auto | Review | Sim | Device | Evidence / notes |
|---|---|---|---|---|---|---|
| A01 | yes | PASS | PASS | BLOCKED | BLOCKED | `launchIsScreenLightWithNoHardwareOrPermissionActivity`; mode never persisted; UI `testToolsAreMenuOnlyAndCapabilityGated` (not run) |
| A02 | yes | PASS | — | BLOCKED | BLOCKED | `firstLaunchDefaultsAreUnchanged`, `firstLaunchIsWarmDimAmberAndOn` |
| A03 | yes | PASS | PASS | BLOCKED | BLOCKED | no permission request in launch test; drivers only probe hardware at init (`CaptureService.probe`) |
| A04 | yes | PASS | PASS | BLOCKED | BLOCKED | `screenLightGesturesAreUntouchedByTools`; `LightScreen` has no tool views |
| A05 | yes | PASS | PASS | BLOCKED | BLOCKED | `torchFromMenuLightsWithoutCameraSessionOrPermission`; menu rows gated by capabilities |
| A06 | yes | PASS | PASS | BLOCKED | BLOCKED | `returningToScreenLightReleasesEverything` |
| A07 | yes | PASS | PASS | BLOCKED | BLOCKED | `toolPreferencesPersistButModeDoesNot` |
| A08 | yes | PASS | — | BLOCKED | BLOCKED | the 106 pre-existing tests still pass (one rewritten on purpose for D-08 b: `externalDecreaseWhileActiveIsRespectedNotFought`); `applyingAFavoriteLeavesTheTool` |
| B01 | yes | PASS | PASS | — | — | pbxproj 16.0 (project level only); `verify.sh full` consistency step |
| B02 | yes | PASS | PASS | — | — | `Package.swift` `.iOS(.v16)` |
| B03 | yes | PASS | PASS | — | — | type-check vs `ios16.0-macabi`, 0 warnings; Observation removed; `#available` for iOS 16.4/17/18 APIs. Limit: APIs absent from Catalyst are not checked |
| B04 | yes | BLOCKED | — | BLOCKED | — | needs `xcodebuild`; `verify.sh full` then checks app + widget `minos` = 16.0 |
| B05 | yes | — | — | — | BLOCKED | iPhone 8 / iOS 16 needed; debug with Xcode 26.x (D-01) |
| B06 | yes | — | — | — | BLOCKED | |
| B07 | yes | — | — | — | BLOCKED | |
| B08 | yes | — | PASS (layout) | BLOCKED | BLOCKED | relative layout, scrolling panels (D-22); iPhone SE (3rd gen) simulator is the closest proxy |
| B09 | yes | PASS | PASS | BLOCKED | BLOCKED | `deviceWithoutTorchDegradesGracefully`, `deviceWithoutCameraOffersNoTools`; iOS 18 control behind `#available` |
| B10 | yes | — | PASS | — | — | CI runs `verify.sh full` (iOS 16 gate always, binary minos with Xcode). CI itself never ran (not pushed) |
| T01 | yes | PASS | PASS | N/A | BLOCKED | no session in torch mode (test); device must confirm no camera prompt (D-17 assumption) |
| T02 | yes | PASS | — | N/A | BLOCKED | `verticalSwipeAdjustsTorchHorizontalDoesNothing`, `swipeWhileTorchOffDoesNotRelight` |
| T03 | yes | PASS | — | N/A | BLOCKED | `flicksReachPermittedEndpoints`, `policyIsPureAndBounded` |
| T04 | yes | PASS | — | N/A | BLOCKED | `doubleTapTogglesTorch` |
| T05 | yes | PASS | — | N/A | BLOCKED | `singleTapRevealsIndicatorsThatFade`, `longPressOpensMenuWithoutChangingTorch` |
| T06 | yes | PASS | — | N/A | BLOCKED | `toolPreferencesPersistButModeDoesNot`, persistence suite |
| T07 | yes | PASS | PASS | N/A | BLOCKED | `thermalPolicyCapsThenTurnsOff`, `hardwareUnavailabilityIsReportedAndStateFollows` |
| T08 | yes | PASS | PASS | N/A | BLOCKED | torch path never calls camera/mic/Photos (tests + review) |
| I01 | yes | PASS | PASS | N/A | BLOCKED | `cameraPermissionIsRequestedOnlyOnDeliberateEntry` (simulator has no camera) |
| I02 | yes | PASS | PASS | N/A | BLOCKED | `torchToInspectionKeepsTheTorchLit`; whether hardware blinks at session start is a device check |
| I03 | yes | PASS | — | N/A | BLOCKED | `previewWorksWithTorchOff` |
| I04 | yes | PASS | PASS | N/A | BLOCKED | `fourParametersStayIndependent` |
| I05 | yes | PASS | — | N/A | BLOCKED | `tapFocusesButDoubleTapOnlyTogglesTorch`, `lateSecondReleaseOfADoubleTapNeverFocuses` |
| I06 | yes | PASS | — | N/A | BLOCKED | `focusExposureLockAndTapUnlocks` |
| I07 | yes | PASS | PASS | N/A | BLOCKED | `pinchZoomsAndNeverTouchesTorch`, `gesturesNeverStopARecording` |
| I08 | yes | PASS | PASS | N/A | BLOCKED | `freezeNeverSavesAndCanBeSavedExplicitly`, `unfreezingDiscardsTheTransientStill` |
| I09 | yes | PASS | — | N/A | BLOCKED | same + `recognitionFromLiveFreezesThenRecognizes`; native zoom/pan viewer |
| I10 | yes | PASS | — | N/A | BLOCKED | `frozenFrameSurvivesBackgroundingAndLiveResumesExplicitly` |
| I11 | yes | PASS | PASS | N/A | BLOCKED | `returningToScreenLightReleasesEverything`, `terminationTurnsTorchOffAndStopsSession` |
| P01 | yes | PASS | — | N/A | BLOCKED | `photoIsCapturedAndSaved` |
| P02 | yes | — | PASS | N/A | BLOCKED | `flashMode = .off` on every capture (`CaptureService.captureStill`) |
| P03 | yes | PASS | — | N/A | BLOCKED | `captureDoesNotTouchTheTorch` (request only); hardware continuity is device-only |
| P04 | yes | — | PASS | N/A | BLOCKED | dark pulse cue, no white overlay (`InspectionScreen`) |
| P05 | yes | PASS | — | N/A | BLOCKED | fake driver only; Photos add-only path unrun |
| P06 | yes | PASS | PASS | N/A | BLOCKED | `saveDenialKeepsItemForRetryOrDiscard`, `discardIsExplicit`, `unsavedMediaFromEarlierRunIsOfferedAgain` |
| V01 | yes | PASS | — | N/A | BLOCKED | `recordingStartsStopsTimesAndSaves` |
| V02 | yes | PASS | — | N/A | BLOCKED | elapsed time in the same test; `RecordingBadge` |
| V03 | yes | PASS | — | N/A | BLOCKED | no torch-off request during recording (test); hardware is device-only |
| V04 | yes | PASS | PASS | N/A | BLOCKED | `silentRecordingNeedsNoMicrophone`, `microphoneDenialStillAllowsSilentVideo` |
| V05 | yes | PASS | — | N/A | BLOCKED | `enablingSoundAsksOnceAndRecordsAudio` |
| V06 | yes | PASS | — | N/A | BLOCKED | fake driver only |
| V07 | yes | PASS | PASS | N/A | BLOCKED | `interruptedRecordingIsStillSavedAndExplained`, `backgroundFinalisesRecording`, `unreportedFinishDoesNotBlockTheNextSession` |
| V08 | yes | PASS | PASS | N/A | BLOCKED | `failedRecordingSaveIsKept`; 300 MB start / 100 MB stop limits (D-20) |
| R01 | yes | — | PASS | N/A | BLOCKED | Vision only, no network code |
| R02 | yes | PASS | — | N/A | BLOCKED | `recognitionFromLiveFreezesThenRecognizes` |
| R03 | yes | PASS | — | N/A | BLOCKED | `readingOrderIsTopDownThenLeftToRight`; editable `TextEditor`, copy/share |
| R04 | yes | PASS | — | N/A | BLOCKED | `emptyAndFailedResultsAreExplained`, `uncertainLinesAndIdentifiersAreFlagged`; language correction off |
| R05 | yes | — | — | N/A | BLOCKED | latency/accuracy on iPhone 8 unknown |
| R06 | yes | PASS | — | N/A | BLOCKED | `upcAIsRecognisedInsideEAN13`, `checkDigitsCatchMisreads` (models only; decoding is Vision's) |
| R07 | yes | PASS | — | N/A | BLOCKED | `duplicateCodesCollapseAndOthersStayDistinct`; numbered cards |
| R08 | yes | — | PASS | N/A | BLOCKED | copy/share buttons per code |
| R09 | yes | PASS | PASS | N/A | BLOCKED | `linksAndSchemesAreClassified`, `suspiciousHostsAreWarned`; confirmation overlay is the only opener |
| R10 | yes | PASS | — | N/A | BLOCKED | `leavingCancelsRecognition`, `noRecognitionWhileRecording` |
| S01 | yes | PASS | — | BLOCKED | BLOCKED | `cameraDenialDoesNotAffectScreenLight` |
| S02 | yes | PASS | PASS | N/A | BLOCKED | single owners (ARCHITECTURE "Hardware ownership"); mode tests |
| S03 | yes | PASS | PASS | N/A | BLOCKED | `backgroundReleasesHardwareAndForegroundReacquiresNothing`, `interruptionTurnsTorchOffAndEndDoesNotRelight` |
| S04 | yes | PASS | PASS | N/A | BLOCKED | session stopped and recognition cancelled outside Inspection (tests); no per-frame work exists |
| S05 | yes | PASS | — | BLOCKED | BLOCKED | lifecycle tests above; `torchModeBackgroundTurnsTorchOff` |
| S06 | yes | PASS | — | N/A | BLOCKED | `thermalPolicyCapsThenTurnsOff` |
| S07 | yes | PASS | — | BLOCKED | BLOCKED | `displayBrightnessFollowsModeAndIsRestoredOnLeaving` |
| S08 | yes | — | PASS | — | — | grep review (evidence log) |
| S09 | yes | — | PASS | — | BLOCKED | no network code; airplane-mode run outstanding |
| S10 | yes | — | PASS | BLOCKED | BLOCKED | VoiceOver actions on torch and camera surfaces, labelled buttons, accessible toggles/sliders |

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

### Expansion device checklist (iPhone 8 on iOS 16 first, then a current OLED iPhone; iPad where available)
Build with Xcode 26.x to debug the iOS 16 device (Xcode 27 cannot debug iOS 16). Record model,
iOS, commit, PASS/FAIL, measured vs subjective notes. Run in a dark room and in normal light.

14. **A01–A04, A07, T08:** delete app, install, launch: light appears, no permission alert, no
    tool controls. Use torch, then force-quit and relaunch: Screen Light, torch off. Settings →
    Privacy: no camera/microphone/Photos entry for the app until Inspect/sound/save were used.
15. **T01–T07:** menu → Rear torch: torch lights with no camera prompt (if iOS prompts or
    refuses, record it — D-17 assumption). Slow/fast swipes, flick up/down (minimum must stay on),
    double tap off/on, tap shows controls ~3 s, horizontal swipe does nothing, long press menu.
    Note how many distinct brightness steps the LED really has and whether "hardware reports"
    appears. Run 10 min at max: record thermal notices, OS torch cut-off, case temperature.
16. **I01–I07, I11:** Torch → Inspect: does the torch stay lit through session start (blink?).
    Preview with torch on/off; swipe up/down = torch only; swipe sideways and pinch = zoom only;
    tap focuses (ring) and a double tap does not refocus; lock focus/exposure; exposure slider;
    screen-brightness slider changes only the display; grid; mirror (tap-to-focus lands where
    tapped). Back to screen light: torch off, green camera indicator disappears.
17. **I08–I10, R01–R10:** freeze a label → no shutter-to-Photos (check Photos app), pinch/pan
    the frozen image, Read text on a serial-number plate and a Spanish label (airplane mode on):
    record latency and errors; edit, copy, share. Scan QR (URL, Wi-Fi, tel:), EAN-13, UPC-A,
    UPC-E, Code 128, Code 39, Data Matrix, and two codes in one frame; open a link only via the
    confirmation. Note whether a shutter sound plays on freeze.
18. **P01–P06:** photo with torch on: does the torch stay continuously lit during capture (P03,
    watch the subject, record any dip); no flash, no white screen. First save prompts add-only;
    deny → item stays with Retry/Share/Discard; allow in Settings → Retry saves.
19. **V01–V08:** 1-minute video with torch, adjust torch while recording, elapsed time; silent
    video with sound off (no microphone prompt); enable sound → prompt → recording has audio;
    deny microphone → silent video still works. Interrupt with a call/alarm and by going Home while
    recording: file saved with explanation. Fill storage (or near) → refusal/stop message, nothing lost.
20. **S01–S07:** deny camera → Screen Light and torch still fine, Open Settings route works.
    Background in each mode (Home, lock button, app switcher, Control Center, notification):
    torch off, nothing restarts on return, "Camera paused · Resume". System brightness restored
    after leaving Inspect (preview brightness 60 % vs system baseline).
21. **B06–B09, G23:** iPhone 8 small screen: menu, inspection bars, settings panel, recognition
    panel and meters fit and scroll; landscape inspection preview and saved media orientation;
    iPad without torch: no torch row, inspection works, multitasking shows the camera card.
22. **E01 (D-19):** add the Lock Screen widget (iOS 16+) and the Control Center control (iOS 18+)
    and the Action Button control (iPhone 15 Pro+): each opens the screen light, never a tool.
