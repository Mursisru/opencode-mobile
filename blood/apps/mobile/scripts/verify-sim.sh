#!/bin/zsh
# Mandatory visual verification script: builds Debug for iPhone 18 Pro Simulator,
# launches against a realistic local V2 mock server, and captures 6 screenshots.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIM="${SIM_UDID:-1197761F-7077-4E12-A83D-52933B1DE0CE}"
OUT="${SHOT_DIR:-/private/var/folders/xp/cz2mnddj40v4b44hrzxyk97h0000gn/T/opencode/blood-ios-verify}"
DD="/private/var/folders/xp/cz2mnddj40v4b44hrzxyk97h0000gn/T/opencode/blood-ios-dd"
PORT=49994

rm -rf "$OUT" && mkdir -p "$OUT"

cd "$ROOT"
echo "==> Building OpenCodeBlood for Simulator ($SIM)..."
/Users/adam/.local/bin/xcodegen generate >/dev/null
xcodebuild -project OpenCodeBlood.xcodeproj -scheme OpenCodeBlood \
  -destination "platform=iOS Simulator,id=$SIM" \
  -configuration Debug -derivedDataPath "$DD" \
  CODE_SIGNING_ALLOWED=NO build > "$OUT/sim-build.log" 2>&1 || {
    grep -E "error:|BUILD " "$OUT/sim-build.log" | tail -n 30
    exit 1
  }
grep -q "BUILD SUCCEEDED" "$OUT/sim-build.log"

cat > "$OUT/srv.ts" <<'TS'
const server = Bun.serve({
  port: 49994,
  hostname: "127.0.0.1",
  fetch(req) {
    const u = new URL(req.url);
    if (u.pathname === "/auth/connect/v") return Response.json({ token: "1700000000.toktoktoktoktoktoktoktok", device: { name: "Mac Studio" } });
    if (u.pathname === "/api/info") return Response.json({ version: "2.1.0", pid: 1 });
    if (u.pathname === "/api/location") return Response.json({ directory: "/Users/adam/repos/blood2" });
    if (u.pathname === "/api/project") return Response.json([
      { id: "012780c4-0000-0000-0000-000000000001", canonical: "/Users/adam/repos/opencode", name: "opencode" },
      { id: "p_blood", canonical: "/Users/adam/repos/blood2", name: "blood2", icon: { color: "red" } },
      { id: "p_ios", canonical: "/Users/adam/repos/blood-opencode-ios", name: "blood-opencode-ios", icon: { color: "blue" } },
    ]);
    if (u.pathname === "/api/session/active") return Response.json({ data: { ses_1: { type: "running" } } });
    if (u.pathname === "/api/session" && req.method === "POST") {
      return Response.json({ data: { id: "ses_new", projectID: "p_blood", title: "New Session", agent: "build", model: { providerID: "console-google", id: "gemini-4-cobalt-m-eap", variant: "medium" }, time: { updated: Date.now() }, location: { directory: "/Users/adam/repos/blood2" } } });
    }
    if (u.pathname === "/api/session") return Response.json({
      data: [
        { id: "ses_1", projectID: "p_blood", title: "Blood UI", agent: "build", model: { providerID: "console-google", id: "gemini-4-cobalt-m-eap", variant: "medium" }, time: { updated: Date.now() }, location: { directory: "/Users/adam/repos/blood2" } },
        { id: "ses_2", projectID: "012780c4-0000-0000-0000-000000000001", title: "OpenCode Manager", time: { updated: Date.now() - 400000, idle: 200, viewed: 100 }, location: { directory: "/Users/adam/repos/opencode" } },
        { id: "ses_3", projectID: "p_ios", title: "Blood iOS", time: { updated: Date.now() - 7200000 }, location: { directory: "/Users/adam/repos/blood-opencode-ios" } },
      ],
    });
    if (u.pathname === "/api/session/ses_new/message") return Response.json({ data: [] });
    if (u.pathname === "/api/session/ses_1/message") return Response.json({
      data: [
        {
          id: "m3", type: "assistant",
          model: { id: "gemini-4-cobalt-m-eap", variant: "medium" },
          content: [
            { type: "tool", id: "t1", name: "edit", state: { status: "completed", input: { filePath: "/Users/adam/repos/blood2/compiler/own/sig.blood" }, metadata: { additions: 32, deletions: 2 } } },
            { type: "text", text: "Noted — all CI checks on [`#8085`](https://github.com/anomalyco/blood-private/pull/8085) R2 are **100% green** (`23/23`). Waiting on `v0.0.15` seed PR in _blood2_.\n\n```blood\npub fn sg_linear_handle(ty: Type) -> bool {\n    ty.is_transparent_u64()\n}\n```\n\n| Target | Status | Size |\n|---|---|---|\n| ios-arm64 | Ready | 1.5 MB |\n| android-arm64 | Requested | — |" },
          ],
        },
        { id: "m2", type: "assistant", content: [{ type: "tool", id: "t0", name: "execute", state: { status: "completed" } }] },
        { id: "m1", type: "user", text: "Check #8085 status and let me know when ready." },
      ],
    });
    if (u.pathname === "/api/model") return Response.json({
      data: [
        { id: "gemini-4-cobalt-m-eap", modelID: "gemini-4-cobalt-m-eap", providerID: "console-google", name: "Google Gemini 4 Cobalt M (EAP)", enabled: true, status: "active", variants: [{ id: "low" }, { id: "medium" }, { id: "high" }, { id: "xhigh" }] },
        { id: "claude-opus-4-5", modelID: "claude-opus-4-5", providerID: "anthropic", name: "Claude Opus 4.5", enabled: true, status: "active", variants: [{ id: "low" }, { id: "medium" }, { id: "high" }] },
        { id: "gpt-6-3-astra", modelID: "gpt-6-3-astra", providerID: "openai", name: "OpenAI GPT-6.3 Astra", enabled: true, status: "active", variants: [{ id: "medium" }, { id: "high" }] },
      ],
    });
    if (u.pathname === "/api/agent") return Response.json({
      data: [
        { id: "build", name: "build", description: "Default coding agent.", mode: "primary" },
        { id: "plan", name: "plan", description: "Read-only planning mode.", mode: "primary" },
      ],
    });
    if (u.pathname === "/api/permission/request") return Response.json({ data: [] });
    if (u.pathname === "/api/form") return Response.json({ data: [] });
    if (u.pathname === "/api/event") {
      let timer: ReturnType<typeof setInterval> | undefined;
      const stream = new ReadableStream({
        start(ctrl) {
          const enc = new TextEncoder();
          ctrl.enqueue(enc.encode('data: {"type":"server.connected","data":{}}\n\n'));
          timer = setInterval(() => { try { ctrl.enqueue(enc.encode(': keepalive\n\n')); } catch {} }, 10000);
        },
        cancel() { if (timer) clearInterval(timer); },
      });
      return new Response(stream, { headers: { "Content-Type": "text/event-stream", "Cache-Control": "no-cache" } });
    }
    return new Response("404", { status: 404 });
  },
});
console.log("READY", server.port);
TS

echo "==> Booting Simulator..."
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b
xcrun simctl install "$SIM" "$DD/Build/Products/Debug-iphonesimulator/OpenCodeBlood.app"

bun run "$OUT/srv.ts" > "$OUT/srv.log" 2>&1 &
SPID=$!
trap 'kill $SPID 2>/dev/null || true; rm -f "$OUT/srv.ts"; xcrun simctl shutdown "$SIM" 2>/dev/null || true' EXIT
sleep 0.5

URL="opencode-ios://pair?code=v&url=http://127.0.0.1:$PORT&name=Mac%20Studio"
cap() {
  local name="$1"; shift
  xcrun simctl terminate "$SIM" ai.opencode.mobilecode 2>/dev/null || true
  xcrun simctl launch "$SIM" ai.opencode.mobilecode -resetState -dark -pairLink "$URL" "$@" >/dev/null
  sleep 4.0
  xcrun simctl io "$SIM" screenshot --type=png "$OUT/${name}.png" >/dev/null 2>&1
  echo "  captured $OUT/${name}.png"
}

xcrun simctl terminate "$SIM" ai.opencode.mobilecode 2>/dev/null || true
xcrun simctl launch "$SIM" ai.opencode.mobilecode -resetState -dark >/dev/null
sleep 3.0
xcrun simctl io "$SIM" screenshot --type=png "$OUT/0-onboarding.png" >/dev/null 2>&1
echo "  captured $OUT/0-onboarding.png"
cap 1-chat-collapsed
cap 2-chat-expanded -focusComposer
cap 3-empty-draft -emptySession
cap 4-drawer -openDrawer
cap 5-picker -openPicker
cap 6-settings -openSettings
echo "==> Done! Inspect all 6 PNGs in $OUT before deploying."