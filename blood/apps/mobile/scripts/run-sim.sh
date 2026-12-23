#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIM="${1:-booted}"
XCODEGEN="${XCODEGEN:-$(command -v xcodegen || echo "$HOME/.local/bin/xcodegen")}"
DD="${DERIVED_DATA:-${TMPDIR:-/tmp}/blood-ios-dd}"
SHOT="${2:-${TMPDIR:-/tmp}/blood-ios-screen.png}"

"$ROOT/scripts/build-sim.sh" ios-sim-arm64
cd "$ROOT"
"$XCODEGEN" generate >/dev/null

DEST="platform=iOS Simulator,name=iPhone 17"
if [ "$SIM" != "booted" ]; then
  DEST="platform=iOS Simulator,id=$SIM"
fi

xcodebuild -project OpenCodeBlood.xcodeproj -scheme OpenCodeBlood \
  -destination "$DEST" -configuration Debug -derivedDataPath "$DD" \
  CODE_SIGNING_ALLOWED=NO build | tail -n 10

APP="$DD/Build/Products/Debug-iphonesimulator/OpenCodeBlood.app"
xcrun simctl terminate "$SIM" ai.opencode.mobilecode 2>/dev/null || true
xcrun simctl install "$SIM" "$APP"
xcrun simctl launch "$SIM" ai.opencode.mobilecode
sleep 2
xcrun simctl io "$SIM" screenshot --type=png "$SHOT"
echo "Screenshot saved: $SHOT"