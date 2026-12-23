#!/bin/zsh
# Builds a 100% native Blood Android APK (zero Gradle, zero Kotlin/Java DEX, zero CMake).
# Requires:
#   - Blood compiler with ANDROID-01 (`--cdylib --target android-arm64`) & ANDROID-02 (`pkg/ui/android`)
#   - Android SDK build-tools (`aapt2`, `zipalign`, `apksigner`) & `platforms/android-35/android.jar`
# Usage: ./scripts/build-android-apk.sh [android-arm64|android-x86_64]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$(cd "$ROOT/../.." && pwd)"
LOCK="/Users/adam/.local/share/opencode/files/scripts/mac-blood-lock.sh"
BLOOD="${BLOOD:-/Users/adam/.local/bin/blood}"
TARGET="${1:-android-arm64}"
ABI="arm64-v8a"
[ "$TARGET" = "android-x86_64" ] && ABI="x86_64"
SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
BUILD_TOOLS="$(ls -d "$SDK/build-tools/"* 2>/dev/null | sort -V | tail -n 1 || true)"
PLATFORM_JAR="$SDK/platforms/android-35/android.jar"
OUT="$ROOT/target/android"
STAGE="$OUT/stage"
DB="/private/var/folders/xp/cz2mnddj40v4b44hrzxyk97h0000gn/T/opencode/blood-android-$(date +%s).db"

mkdir -p "$STAGE/lib/$ABI" "$OUT"
cd "$ROOT"

echo "==> Checking Blood compiler support for $TARGET..."
"$LOCK" "${BLOOD_MAC_LOCK_SLOTS:-4}" -- env BLOOD_JOBS="${BLOOD_JOBS:-2}" "$BLOOD" --db "$DB" \
  build opencode_ios.open --cdylib --target "$TARGET" \
  -o "$STAGE/lib/$ABI/libopencode_blood.so"

if [ -z "$BUILD_TOOLS" ] || [ ! -f "$PLATFORM_JAR" ]; then
  echo "==> Built $STAGE/lib/$ABI/libopencode_blood.so (skipping APK packaging: ANDROID_HOME build-tools / android-35 not found)"
  exit 0
fi

echo "==> Compiling resources with aapt2 (android:hasCode=false, zero DEX)..."
rm -rf "$OUT/compiled_res" "$OUT/unaligned.apk" "$OUT/aligned.apk" "$OUT/OpenCodeBlood.apk"
mkdir -p "$OUT/compiled_res"
"$BUILD_TOOLS/aapt2" compile --dir "$ROOT/android/res" -o "$OUT/compiled_res/res.zip"
"$BUILD_TOOLS/aapt2" link \
  -o "$OUT/unaligned.apk" \
  -I "$PLATFORM_JAR" \
  --manifest "$ROOT/android/AndroidManifest.xml" \
  --auto-add-overlay \
  "$OUT/compiled_res/res.zip"

(cd "$STAGE" && zip -q -r "$OUT/unaligned.apk" "lib/$ABI/libopencode_blood.so")
"$BUILD_TOOLS/zipalign" -f 4 "$OUT/unaligned.apk" "$OUT/aligned.apk"

KEYSTORE="${ANDROID_KEYSTORE:-$HOME/.android/debug.keystore}"
if [ -f "$KEYSTORE" ]; then
  "$BUILD_TOOLS/apksigner" sign \
    --ks "$KEYSTORE" \
    --ks-pass "pass:${ANDROID_KEYSTORE_PASS:-android}" \
    --out "$OUT/OpenCodeBlood.apk" \
    "$OUT/aligned.apk"
  echo "==> Signed APK ready: $OUT/OpenCodeBlood.apk"
else
  mv "$OUT/aligned.apk" "$OUT/OpenCodeBlood.apk"
  echo "==> Unsigned APK ready (no debug keystore found): $OUT/OpenCodeBlood.apk"
fi