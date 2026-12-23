#!/bin/sh
# Xcode Cloud post-clone hook (must live at apps/mobile/ci_scripts/ next to OpenCodeBlood.xcodeproj).
set -eu

MOBILE_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
REPO_ROOT="${CI_PRIMARY_REPOSITORY_PATH:-$(CDPATH= cd -- "$MOBILE_ROOT/../.." && pwd)}"
# In opencode-mobile the app lives under blood/.
if [ -d "$REPO_ROOT/blood/apps/mobile" ]; then
  REPO_ROOT="$REPO_ROOT/blood"
fi
if [ -d "$REPO_ROOT/apps/mobile" ]; then
  MOBILE_ROOT="$REPO_ROOT/apps/mobile"
fi
cd "$REPO_ROOT"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "==> Installing xcodegen..."
  HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen
fi

# Install pinned Blood toolchain from scripts/blood-rev (v0.0.19+) if not already on PATH.
if ! command -v blood >/dev/null 2>&1; then
  BLOOD_TAG="$(head -n1 "$REPO_ROOT/scripts/blood-rev" | tr -d '\r\n ')"
  BLOOD_VER="${BLOOD_TAG#v}"
  ASSET="blood-${BLOOD_VER}-macos-arm64.tar.gz"
  INSTALL_DIR="$HOME/.local/blood-$BLOOD_VER"
  rm -rf "$INSTALL_DIR"
  mkdir -p "$INSTALL_DIR"

  if [ -n "${BLOOD_URL:-}" ]; then
    echo "==> Downloading Blood from BLOOD_URL..."
    curl -fsSL "$BLOOD_URL" | tar -xzf - -C "$INSTALL_DIR"
  else
    echo "==> Downloading pinned Blood $BLOOD_TAG ($ASSET) from anomalyco/blood..."
    TOKEN="${ANOMALY_REPO_TOKEN:-${GH_TOKEN:-}}"
    DL="$(mktemp -d "${TMPDIR:-/tmp}/blood-dl.XXXXXX")"
    if command -v gh >/dev/null 2>&1 && [ -n "$TOKEN" ]; then
      GH_TOKEN="$TOKEN" gh release download "$BLOOD_TAG" -R anomalyco/blood \
        -p "$ASSET" -p "SHA256SUMS.txt" -D "$DL"
    else
      BASE_URL="https://github.com/anomalyco/blood/releases/download/$BLOOD_TAG"
      if [ -n "$TOKEN" ]; then
        curl -fsSL -H "Authorization: Bearer $TOKEN" "$BASE_URL/$ASSET" -o "$DL/$ASSET"
        curl -fsSL -H "Authorization: Bearer $TOKEN" "$BASE_URL/SHA256SUMS.txt" -o "$DL/SHA256SUMS.txt"
      else
        curl -fsSL "$BASE_URL/$ASSET" -o "$DL/$ASSET"
        curl -fsSL "$BASE_URL/SHA256SUMS.txt" -o "$DL/SHA256SUMS.txt"
      fi
    fi
    (cd "$DL" && grep "$ASSET" SHA256SUMS.txt | shasum -a 256 -c -)
    tar -xzf "$DL/$ASSET" -C "$INSTALL_DIR"
    rm -rf "$DL"
  fi

  BLOOD_BIN="$(find "$INSTALL_DIR" -maxdepth 3 -type f -name blood | head -n1)"
  test -n "$BLOOD_BIN"
  chmod +x "$BLOOD_BIN"
  export PATH="$(dirname -- "$BLOOD_BIN"):$PATH"
  export BLOOD="$BLOOD_BIN"
fi

echo "==> Blood version: $(blood --version)"
SKIP_MOBILE_TESTS=1 MOBILE_MINIMAL_WORKSPACE=1 "$MOBILE_ROOT/scripts/build-sim.sh" ios-arm64

echo "==> Generating OpenCodeBlood.xcodeproj..."
cd "$MOBILE_ROOT"
xcodegen generate