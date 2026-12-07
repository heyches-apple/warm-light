#!/usr/bin/env bash
# Screen Light verification entry point. Levels:
#   quick  — core unit tests (swift test)                         [any Mac with Swift 6]
#   full   — quick + app type-check + plist/project lint
#            + xcodebuild build/test on a simulator when Xcode is installed
# Writes a one-line summary per step and exits non-zero on the first failure.
# This proves engineering checks only; it does NOT prove physical-device acceptance.
set -euo pipefail
LEVEL="${1:-quick}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
LOG_DIR="${TMPDIR:-/tmp}/screenlight-verify"; mkdir -p "$LOG_DIR"

step() { echo "▶ $1"; }
pass() { echo "  PASS $1"; }

step "core tests (swift test)"
swift test --package-path Packages/ScreenLightCore >"$LOG_DIR/core-tests.log" 2>&1 || { tail -40 "$LOG_DIR/core-tests.log"; echo "  FAIL core tests (log: $LOG_DIR/core-tests.log)"; exit 1; }
pass "$(grep -E 'Test run with [0-9]+ tests' "$LOG_DIR/core-tests.log" | tail -1 | sed 's/^[^T]*//')"

[[ "$LEVEL" == "quick" ]] && exit 0

step "plist / project lint"
plutil -lint Config/ScreenLight-Info.plist Config/ScreenLightWidgets-Info.plist App/ScreenLight/PrivacyInfo.xcprivacy ScreenLight.xcodeproj/project.pbxproj >/dev/null
for f in $(find App/ScreenLight/Assets.xcassets -name Contents.json); do python3 -I -m json.tool "$f" >/dev/null; done
xmllint --noout ScreenLight.xcodeproj/xcshareddata/xcschemes/ScreenLight.xcscheme 2>/dev/null || plutil -lint ScreenLight.xcodeproj/xcshareddata/xcschemes/ScreenLight.xcscheme >/dev/null
python3 -I scripts/lint-project.py >/dev/null || { python3 -I scripts/lint-project.py; exit 1; }
pass "plists, asset catalog JSON, pbxproj and scheme parse; project object graph consistent"

step "Swift 6 isolation trap guard (completion handlers called off the main queue)"
# Closures written in @MainActor code and passed to these non-@Sendable SDK callbacks are inferred
# @MainActor and trap at run time when the system calls them on its own queue (review 2026-12-07).
BAD="$(grep -rn --include='*.swift' -E 'requestAccess\(for:|requestAuthorization\(for:|performChanges\(|completionHandler: \{' App | grep -v '@Sendable' || true)"
[[ -z "$BAD" ]] || { echo "$BAD"; echo "  FAIL these callbacks must be written { @Sendable ... }"; exit 1; }
pass "permission / Photos callbacks are @Sendable"

step "deployment-target consistency (iOS 16 baseline, DECISIONS D-01)"
MIN_IOS="16.0"
grep -q '\.iOS(\.v16)' Packages/ScreenLightCore/Package.swift || { echo "  FAIL Package.swift is not .iOS(.v16)"; exit 1; }
if grep -E 'IPHONEOS_DEPLOYMENT_TARGET = ' ScreenLight.xcodeproj/project.pbxproj | grep -vq "= $MIN_IOS;"; then echo "  FAIL pbxproj has a deployment target other than $MIN_IOS"; exit 1; fi
grep -q "arm64-apple-ios$MIN_IOS-macabi" scripts/typecheck-app.sh || { echo "  FAIL typecheck target is not ios$MIN_IOS"; exit 1; }
if grep -rn --include='*.swift' -E '^import Observation|@Observable\b|@Bindable\b' Packages/ScreenLightCore/Sources App >/dev/null; then echo "  FAIL iOS 17 Observation API in sources"; exit 1; fi
pass "app, package and type-check all target iOS $MIN_IOS; no Observation framework"

# Always: the iOS 16 API-availability gate (fast; catches unguarded newer APIs even where Xcode
# builds against a newer SDK without complaint).
step "app + widget type-check against the iOS 16 Catalyst slice (availability gate, B03)"
"$ROOT/scripts/typecheck-app.sh" >"$LOG_DIR/typecheck.log" 2>&1 || { grep -E "error" "$LOG_DIR/typecheck.log" | head -40; echo "  FAIL type-check (log: $LOG_DIR/typecheck.log)"; exit 1; }
if grep -q "warning:" "$LOG_DIR/typecheck.log"; then grep "warning:" "$LOG_DIR/typecheck.log" | sort -u | head -20; echo "  FAIL type-check warnings (log: $LOG_DIR/typecheck.log)"; exit 1; fi
pass "app + widget sources type-check, 0 warnings; NOT an iOS build"

if command -v xcodebuild >/dev/null 2>&1 && xcodebuild -version >/dev/null 2>&1; then
  step "xcodebuild test (iOS Simulator)"
  DEST="${SL_DESTINATION:-platform=iOS Simulator,name=iPhone 16}"
  DD="$LOG_DIR/DerivedData"
  xcodebuild -project ScreenLight.xcodeproj -scheme ScreenLight -destination "$DEST" -derivedDataPath "$DD" test >"$LOG_DIR/xcodebuild.log" 2>&1 \
    || { grep -E "error:|failed|FAILED" "$LOG_DIR/xcodebuild.log" | head -40; echo "  FAIL xcodebuild (log: $LOG_DIR/xcodebuild.log)"; exit 1; }
  pass "xcodebuild test on $DEST"
  step "built binary deployment requirement (B01/B04)"
  BIN="$(find "$DD/Build/Products" -path '*ScreenLight.app/ScreenLight' -type f | head -1)"
  MINOS="$(otool -l "$BIN" | awk '/LC_BUILD_VERSION/{f=1} f&&/minos/{print $2; exit}')"
  [[ "$MINOS" == "16.0" ]] || { echo "  FAIL app binary minos is '$MINOS', expected 16.0 ($BIN)"; exit 1; }
  WBIN="$(find "$DD/Build/Products" -path '*ScreenLightWidgets.appex/ScreenLightWidgets' -type f | head -1)"
  WMINOS="$(otool -l "$WBIN" | awk '/LC_BUILD_VERSION/{f=1} f&&/minos/{print $2; exit}')"
  [[ "$WMINOS" == "16.0" ]] || { echo "  FAIL widget binary minos is '$WMINOS', expected 16.0"; exit 1; }
  pass "ScreenLight and ScreenLightWidgets binaries declare minos 16.0"
else
  echo "  NOT RUN xcodebuild iOS build/UI tests and binary minos check: Xcode unavailable"
fi
