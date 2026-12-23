#!/bin/zsh
# Prep-only TestFlight archive script (does NOT upload to App Store Connect).
# Usage:
#   CODE_SIGNING_ALLOWED=NO ./apps/mobile/scripts/archive-testflight.sh   # unsigned dry-run
#   BUILD_NUMBER=42 ./apps/mobile/scripts/archive-testflight.sh           # signed archive (team 5NZ4Q7NXJ4)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$(cd "$ROOT/../.." && pwd)"
TEAM="${DEVELOPMENT_TEAM:-5NZ4Q7NXJ4}"
BUNDLE_ID="${BUNDLE_ID:-ai.opencode.mobilecode}"
VERSION="${MARKETING_VERSION:-5.6.6}"
BUILD_NUM="${BUILD_NUMBER:-$(git -C "$REPO_ROOT" rev-list --count HEAD -- apps/mobile ios 2>/dev/null || echo 1)}"
SIGNING="${CODE_SIGNING_ALLOWED:-YES}"
ARCHIVE_PATH="${ARCHIVE_PATH:-$ROOT/build/testflight/OpenCodeBlood.xcarchive}"

mkdir -p "$(dirname "$ARCHIVE_PATH")" "$ROOT/target/iphoneos"

if [ "${REBUILD_BLOOD:-1}" = "1" ]; then
  echo "==> Building release ios-arm64 libBloodApp.a..."
  "$ROOT/scripts/build-sim.sh" ios-arm64
fi

cd "$ROOT"
echo "==> Generating Xcode project..."
XCODEGEN="${XCODEGEN:-$(command -v xcodegen || echo "$HOME/.local/bin/xcodegen")}"
"$XCODEGEN" generate >/dev/null

echo "==> Archiving Release $VERSION ($BUILD_NUM) [$BUNDLE_ID] -> $ARCHIVE_PATH (signing=$SIGNING)..."
rm -rf "$ARCHIVE_PATH"
if [ "$SIGNING" = "NO" ]; then
  xcodebuild archive \
    -project OpenCodeBlood.xcodeproj \
    -scheme OpenCodeBlood \
    -destination "generic/platform=iOS" \
    -configuration Release \
    -archivePath "$ARCHIVE_PATH" \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUM" \
    PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_IDENTITY=""
else
  xcodebuild archive \
    -project OpenCodeBlood.xcodeproj \
    -scheme OpenCodeBlood \
    -destination "generic/platform=iOS" \
    -configuration Release \
    -archivePath "$ARCHIVE_PATH" \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUM" \
    PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
    CODE_SIGN_STYLE=Automatic \
    DEVELOPMENT_TEAM="$TEAM" \
    -allowProvisioningUpdates
fi

echo "==> Archive ready (NOT uploaded): $ARCHIVE_PATH"