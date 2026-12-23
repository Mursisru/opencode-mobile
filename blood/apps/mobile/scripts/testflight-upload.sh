#!/bin/zsh
# Mirrors anomalyco/opencode-ios/scripts/testflight-upload.sh.
# Requires: asc, 2password (ASC API key in 1Password), Xcode 27, and appId filled in appstoreconnect.json.
emulate -R zsh
setopt err_exit pipe_fail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_ID="$(python3 -c "import json; print(json.load(open('$ROOT/appstoreconnect.json'))['appId'])")"
[[ "$APP_ID" == TODO* ]] && { print -u2 "testflight: fill in appId in appstoreconnect.json first (ask Ryan after creating the ASC app)"; exit 1; }

TEAM="${DEVELOPMENT_TEAM:-5NZ4Q7NXJ4}"
KEY_ID="${ASC_KEY_ID:-5AU9UZ3558}"
ISSUER="${ASC_ISSUER_ID:-69a6de7a-2dc8-47e3-e053-5b8c7c11a4d1}"
KEY_REF="${ASC_KEY_REF:-op://ipw5r4bo3gxynv6fd6wmkfdxym/nry73trlnovglsc4ee5tcqo6qe/credential}"
BUILD_NUM="${1:-${BUILD_NUMBER:-$(git -C "$ROOT" rev-list --count HEAD)}}"
ARCHIVE="${ARCHIVE_PATH:-$ROOT/build/testflight/OpenCodeBlood.xcarchive}"

existing="$(asc builds list --app "$APP_ID" --build-number "$BUILD_NUM" | python3 -c "import json,sys; print(len(json.load(sys.stdin)['data']))")"
(( existing == 0 )) || { print -u2 "testflight: build $BUILD_NUM already exists in App Store Connect"; exit 1; }

BUILD_NUMBER="$BUILD_NUM" DEVELOPMENT_TEAM="$TEAM" "$ROOT/scripts/archive-testflight.sh"

work="$(mktemp -d "${TMPDIR:-/tmp}/blood-tf.XXXXXX")"
trap 'rm -rf "$work"' EXIT
chmod 700 "$work"

print -u2 "testflight: signing and uploading build $BUILD_NUM..."
2password run --env "ASC_PRIVATE_KEY=$KEY_REF" -- zsh -c '
  set -e
  key="'$work'/AuthKey.p8"
  (umask 077; printf "%s\n" "$ASC_PRIVATE_KEY" > "$key")
  xcodebuild -exportArchive -archivePath "'$ARCHIVE'" \
    -exportPath "'$work'/out" -exportOptionsPlist "'$ROOT'/ExportOptions.plist" \
    -allowProvisioningUpdates \
    -authenticationKeyPath "$key" -authenticationKeyID "'$KEY_ID'" -authenticationKeyIssuerID "'$ISSUER'" \
    > "'$work'/export.log" 2>&1 || { rm -f "$key"; grep -E "error:" "'$work'/export.log" | sort -u >&2; exit 1; }
  rm -f "$key"
  print -u2 "testflight: uploaded; waiting for App Store Connect processing..."
  export ASC_KEY_ID="'$KEY_ID'" ASC_ISSUER_ID="'$ISSUER'"
  asc builds wait --app "'$APP_ID'" --build-number "'$BUILD_NUM'" --fail-on-invalid --poll-interval 20s
'
print -u2 "testflight: build $BUILD_NUM processed and ready on TestFlight!"