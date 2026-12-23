#!/bin/sh
# Prints the commit-derived display version for Settings (mirrors opencode-ios/scripts/version.sh).
# Never put this into CFBundleShortVersionString (TestFlight stays pinned at 9.0.0 to avoid Beta Review resets).
set -eu
cd "$(dirname "$0")/.."
count="$(git rev-list --count HEAD 2>/dev/null || echo 0)"
short="$(git rev-parse --short HEAD 2>/dev/null || echo dev)"
dirty=""
git diff --quiet 2>/dev/null || dirty="+"
printf '0.3.%s (%s%s)\n' "$count" "$short" "$dirty"
