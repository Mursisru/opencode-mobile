#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIM="${SIM_UDID:-1197761F-7077-4E12-A83D-52933B1DE0CE}"
GPORT=4131
PPORT=4132
OUT="${PARITY_OUT:-/private/var/folders/xp/cz2mnddj40v4b44hrzxyk97h0000gn/T/opencode/parity-tour}"
DD="/private/var/folders/xp/cz2mnddj40v4b44hrzxyk97h0000gn/T/opencode/blood-ios-dd"
REAL_APP="/Users/adam/repos/opencode-ios/.lab-build/Build/Products/Debug-iphonesimulator/OpenCode.app"

rm -rf "$OUT" && mkdir -p "$OUT/real" "$OUT/blood" "$OUT/diff"
cd "$ROOT"

echo "==> Starting gauntlet-fixture (--no-gzip) on :$GPORT + proxy on :$PPORT..."
python3 /Users/adam/repos/opencode-ios/scripts/gauntlet-fixture.py --no-gzip --port "$GPORT" serve > "$OUT/gauntlet.log" 2>&1 &
GPID=$!
bun -e "
Bun.serve({
  port: $PPORT, hostname: '127.0.0.1', idleTimeout: 255,
  async fetch(req) {
    const u = new URL(req.url);
    if (u.pathname === '/auth/connect/v') return Response.json({ token: '1700000000.tok', device: { name: 'Mac Studio' } });
    const h = new Headers(req.headers);
    h.delete('host'); h.delete('authorization'); h.set('accept-encoding', 'identity');
    const resp = await fetch('http://127.0.0.1:$GPORT' + u.pathname + u.search, {
      method: req.method, headers: h, body: (req.method === 'GET' || req.method === 'HEAD') ? undefined : req.body,
    });
    const rh = new Headers(resp.headers);
    rh.delete('content-encoding'); rh.delete('content-length');
    return new Response(resp.body, { status: resp.status, headers: rh });
  }
});
" > "$OUT/proxy.log" 2>&1 &
PPID_B=$!
trap 'kill $GPID $PPID_B 2>/dev/null || true; xcrun simctl status_bar "$SIM" clear 2>/dev/null || true; xcrun simctl shutdown "$SIM" 2>/dev/null || true' EXIT
sleep 1.2

echo "==> Booting Simulator & pinning status bar (9:41)..."
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl ui "$SIM" appearance dark
xcrun simctl status_bar "$SIM" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
xcrun simctl install "$SIM" "$REAL_APP"

echo "==> Generating Xcode project & running ParityTourTests..."
/Users/adam/.local/bin/xcodegen generate >/dev/null
TEST_RUNNER_PARITY_TOUR=1 \
TEST_RUNNER_GAUNTLET_PORT="$GPORT" \
TEST_RUNNER_PROXY_PORT="$PPORT" \
TEST_RUNNER_PARITY_OUT="$OUT" \
xcodebuild test \
  -project OpenCodeBlood.xcodeproj \
  -scheme OpenCodeBlood \
  -destination "platform=iOS Simulator,id=$SIM" \
  -derivedDataPath "$DD" \
  -only-testing:OpenCodeBloodUITests/ParityTourTests \
  PRODUCT_BUNDLE_IDENTIFIER=ai.opencode.blood \
  CODE_SIGNING_ALLOWED=NO > "$OUT/test.log" 2>&1 || {
    grep -E "error:|Assertion|Test Case .* (passed|failed)" "$OUT/test.log" | tail -n 25
  }

echo "==> Capturing 08-reconnecting on both apps..."
xcrun simctl terminate "$SIM" ai.opencode.mobilecode 2>/dev/null || true
SIMCTL_CHILD_OPENCODE_PASSWORD="" SIMCTL_CHILD_OPENCODE_LAB_SERVER_URL="http://127.0.0.1:4199" SIMCTL_CHILD_OPENCODE_LAB_SERVER_NAME="Mac Studio" \
  xcrun simctl launch "$SIM" ai.opencode.mobilecode -lab-interface-style dark >/dev/null
sleep 4.5
xcrun simctl io "$SIM" screenshot --type=png "$OUT/real/08-reconnecting.png" >/dev/null 2>&1

bun -e "
const s = Bun.serve({ port: 4198, hostname: '127.0.0.1', fetch(req) {
  const p = new URL(req.url).pathname;
  if (p === '/auth/connect/v') return Response.json({ token: '1700000000.tok', device: { name: 'Mac Studio' } });
  if (p === '/api/info') return Response.json({ version: '2.1.0', pid: 1 });
  if (p === '/api/location') return Response.json({ directory: '' });
  if (p === '/api/event') return new Response('', { status: 503 });
  return Response.json({ data: [] });
}}); setTimeout(() => s.stop(), 10000);
" >/dev/null 2>&1 &
sleep 0.4
xcrun simctl terminate "$SIM" ai.opencode.blood 2>/dev/null || true
xcrun simctl launch "$SIM" ai.opencode.blood -resetState -dark -pairLink "opencode-ios://pair?code=v&url=http://127.0.0.1:4198&name=Mac%20Studio" >/dev/null
sleep 4.5
xcrun simctl io "$SIM" screenshot --type=png "$OUT/blood/08-reconnecting.png" >/dev/null 2>&1

echo "==> Running quantitative pixel-diff..."
swift "$ROOT/scripts/pixel-diff.swift" "$OUT/real" "$OUT/blood" "$OUT/diff" | tee "$OUT/metrics.txt"
echo "==> Diff strips: $OUT/diff"
ls -1 "$OUT/diff"