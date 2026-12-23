#!/bin/zsh
# In the opencode-blood monorepo, Blood's std-store is bundled with the pinned toolchain
# (scripts/blood-rev) and server pkg/* deps are managed by root scripts/sync-pkg.sh.
# Pass BLOOD_FORCE_STD=1 to extract std/ from a local blood-private checkout.
set -euo pipefail
if [ "${BLOOD_FORCE_STD:-0}" != "1" ]; then
  exit 0
fi
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$(cd "$ROOT/../.." && pwd)"
BLOOD_REPO="${BLOOD_REPO:-$HOME/repos/blood2}"
REV="${BLOOD_REV:-$(sed -n '2p' "$REPO_ROOT/scripts/blood-rev" | tr -d '\r\n ')}"
rm -rf "$ROOT/std" && mkdir -p "$ROOT/std"
git -C "$BLOOD_REPO" archive "$REV" -- std | tar -xf - -C "$ROOT"
echo "$REV" > "$ROOT/std/.rev"
echo "Done: $ROOT/std ($REV)"