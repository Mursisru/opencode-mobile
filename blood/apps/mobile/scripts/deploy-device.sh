#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVICE="${1:-00008150-000C70D03A40401C}"
TEAM="${DEVELOPMENT_TEAM:-4BQS8DEV3B}"
BUNDLE_ID="${BUNDLE_ID:-com.hearnapps.opencode-blood}"
DD="/private/var/folders/xp/cz2mnddj40v4b44hrzxyk97h0000gn/T/opencode/blood-ios-device-dd"
DB="/private/var/folders/xp/cz2mnddj40v4b44hrzxyk97h0000gn/T/opencode/blood-ios-arm64-$(date +%s).db"

if [ ! -f "$ROOT/target/iphoneos/libBloodApp.a" ] || [ "${REBUILD_BLOOD:-0}" = "1" ]; then
  echo "==> Building libBloodApp.a (ios-arm64)..."
  BLOOD_MAC_LOCK_SLOTS="${BLOOD_MAC_LOCK_SLOTS:-2}" BLOOD_JOBS="${BLOOD_JOBS:-2}" BLOOD_DB="$DB" \
    "$ROOT/scripts/build-sim.sh" ios-arm64
fi

cd "$ROOT"
XCODEGEN="${XCODEGEN:-$(command -v xcodegen || echo "$HOME/.local/bin/xcodegen")}"
"$XCODEGEN" generate >/dev/null

echo "==> Building & signing OpenCodeBlood for device (team $TEAM, bundle $BUNDLE_ID)..."
xcodebuild -project OpenCodeBlood.xcodeproj -scheme OpenCodeBlood \
  -destination "generic/platform=iOS" \
  -configuration Debug \
  -derivedDataPath "$DD" \
  CODE_SIGN_STYLE=Automatic \
  DEVELOPMENT_TEAM="$TEAM" \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
  -allowProvisioningUpdates \
  build 2>&1 | tee /tmp/oc-device-build.log | grep -E "error:|BUILD |Signing " || true
grep -q "BUILD SUCCEEDED" /tmp/oc-device-build.log

APP="$DD/Build/Products/Debug-iphoneos/OpenCodeBlood.app"
test -d "$APP"
echo "==> Signed app ready: $APP"

if [ "${BUILD_ONLY:-0}" = "1" ]; then
  exit 0
fi

echo "==> Installing on device $DEVICE..."
xcrun devicectl device install app --device "$DEVICE" "$APP"
echo "==> Launching $BUNDLE_ID..."
xcrun devicectl device process launch --device "$DEVICE" "$BUNDLE_ID"