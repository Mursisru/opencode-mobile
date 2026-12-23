#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$(cd "$ROOT/../.." && pwd)"
LOCK="${BLOOD_LOCK:-$HOME/.local/share/opencode/files/scripts/mac-blood-lock.sh}"
if [ -z "${BLOOD:-}" ]; then
  if [ -n "${BLOOD_BIN:-}" ]; then
    BLOOD="$BLOOD_BIN"
  elif [ -x "$REPO_ROOT/.blood/blood" ]; then
    BLOOD="$REPO_ROOT/.blood/blood"
  else
    BLOOD="$(command -v blood || echo "$HOME/.local/bin/blood")"
  fi
fi
run_blood() {
  if [ -x "$LOCK" ]; then
    "$LOCK" "$BLOOD" "$@"
  else
    "$BLOOD" "$@"
  fi
}

TARGET="${1:-ios-sim-arm64}"
PLAT="iphonesimulator"
[ "$TARGET" = "ios-arm64" ] && PLAT="iphoneos"
DB="${BLOOD_DB:-${TMPDIR:-/tmp}/blood-mobile-${TARGET}-$$.db}"
OUT="$ROOT/target/$PLAT"
mkdir -p "$OUT"

STAGE=""
cleanup() {
  [ -n "$STAGE" ] && rm -rf "$STAGE" 2>/dev/null || true
}
trap cleanup EXIT

# Use a minimal copied workspace when server pkg/* deps aren't synced (e.g. Xcode Cloud, mobile CI).
if [ -d "$REPO_ROOT/pkg/ansi" ] && [ "${MOBILE_MINIMAL_WORKSPACE:-0}" != "1" ]; then
  WS_DIR="$REPO_ROOT"
else
  STAGE="$(mktemp -d "${TMPDIR:-/tmp}/oc-mobile-ws.XXXXXX")"
  mkdir -p "$STAGE/libs" "$STAGE/apps/mobile"
  cp -R "$REPO_ROOT/libs/oc_client" "$STAGE/libs/oc_client"
  cp -R "$REPO_ROOT/apps/mobile/app" "$STAGE/apps/mobile/app"
  [ -f "$REPO_ROOT/blood-lint.json" ] && cp "$REPO_ROOT/blood-lint.json" "$STAGE/blood-lint.json"
  cat > "$STAGE/workspace.blood" <<'WS'
Workspace {
    members: ["libs/oc_client", "apps/mobile/app"]
}
WS
  WS_DIR="$STAGE"
fi

cd "$WS_DIR"

if [ ! -d "$DB" ]; then
  echo "==> blood load ($DB)"
  run_blood --db "$DB" --no-color load .
fi

if [ "${SKIP_MOBILE_TESTS:-0}" != "1" ]; then
  echo "==> blood test (oc_client + apps/mobile/app)"
  run_blood --db "$DB" --no-color test libs/oc_client/src/client_tests.blood apps/mobile/app/core_tests.blood
fi

echo "==> blood build --staticlib --target $TARGET"
run_blood --db "$DB" --no-color build opencode_ios.open --staticlib --target "$TARGET" \
  --emit-header "$OUT/BloodApp.h" -o "$OUT/libBloodApp.a"

echo "==> Built $OUT/libBloodApp.a ($(du -h "$OUT/libBloodApp.a" | awk '{print $1}'))"