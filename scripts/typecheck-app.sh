#!/usr/bin/env bash
# Fallback when Xcode is absent: type-checks the iOS app and widget sources against the UIKit/SwiftUI/
# AppIntents interfaces shipped for Mac Catalyst in the Command Line Tools macOS SDK.
# Catches compile errors in app code; it is not an iOS build and proves nothing about runtime.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK="$(xcrun --show-sdk-path --sdk macosx)"
OUT="${TMPDIR:-/tmp}/screenlight-typecheck"; rm -rf "$OUT"; mkdir -p "$OUT"
TARGET="arm64-apple-ios16.0-macabi"
COMMON=(-sdk "$SDK" -target "$TARGET" -swift-version 6
  -Fsystem "$SDK/System/iOSSupport/System/Library/Frameworks"
  -I "$SDK/System/iOSSupport/usr/lib/swift" -L "$SDK/System/iOSSupport/usr/lib/swift")
swiftc "${COMMON[@]}" -parse-as-library -emit-module -module-name ScreenLightCore \
  -emit-module-path "$OUT/ScreenLightCore.swiftmodule" \
  $(find "$ROOT/Packages/ScreenLightCore/Sources" -name '*.swift')
swiftc "${COMMON[@]}" -typecheck -I "$OUT" -module-name ScreenLight \
  $(find "$ROOT/App/ScreenLight" -name '*.swift')
# Widget extension (separate module, -parse-as-library for its @main WidgetBundle).
swiftc "${COMMON[@]}" -typecheck -parse-as-library -module-name ScreenLightWidgets \
  $(find "$ROOT/App/ScreenLightWidgets" -name '*.swift')
echo "typecheck OK"
