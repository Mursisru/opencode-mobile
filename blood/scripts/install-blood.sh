#!/usr/bin/env bash
# Installs the Blood release pinned in scripts/blood-rev for CI and puts it on the PATH.
# Usage: scripts/install-blood.sh <platform>, for example linux-x86_64 or macos-arm64
set -euo pipefail

platform="$1"
tag=$(head -n1 "$(dirname "$0")/blood-rev")
asset="blood-${tag#v}-${platform}.tar.gz"
dir="$RUNNER_TEMP/blood"

mkdir -p "$dir"
cd "$dir"
gh release download "$tag" -R anomalyco/blood -p "$asset" -p SHA256SUMS.txt
grep " \**$asset\$" SHA256SUMS.txt | shasum -a 256 -c -
tar -xzf "$asset"

bin=$(find "$dir" -maxdepth 3 -type f -name blood | head -n1)
dirname "$bin" >> "$GITHUB_PATH"
"$bin" --version
