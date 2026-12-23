#!/bin/zsh
# Full interactive XCUITest feature tour of OpenCodeBlood against a stateful streaming-SSE mock server.
# Usage: ./scripts/tour.sh [--light] [--record]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIM="${SIM_UDID:-1197761F-7077-4E12-A83D-52933B1DE0CE}"
PORT="${TOUR_PORT:-49995}"
LIGHT=0
RECORD=0
for arg in "$@"; do
  [ "$arg" = "--light" ] && LIGHT=1
  [ "$arg" = "--record" ] && RECORD=1
done
SUFFIX="dark"
[ "$LIGHT" = "1" ] && SUFFIX="light"
OUT="${TOUR_OUT:-/private/var/folders/xp/cz2mnddj40v4b44hrzxyk97h0000gn/T/opencode/blood-ios-tour-$SUFFIX}"
DD="/private/var/folders/xp/cz2mnddj40v4b44hrzxyk97h0000gn/T/opencode/blood-ios-dd"

rm -rf "$OUT" && mkdir -p "$OUT/shots"
cd "$ROOT"

cat > "$OUT/srv.ts" <<'TS'
const enc = new TextEncoder();
const sseClients = new Set<ReadableStreamDefaultController<Uint8Array>>();

function broadcast(type: string, data: Record<string, unknown>) {
  const frame = enc.encode(`data: ${JSON.stringify({ type, data })}\n\n`);
  for (const c of sseClients) {
    try { c.enqueue(frame); } catch { sseClients.delete(c); }
  }
}

type Sess = {
  id: string; projectID: string; title: string; agent: string;
  model: { providerID: string; id: string; variant?: string };
  time: { updated: number; idle?: number; viewed?: number };
  location: { directory: string };
  archived?: boolean;
};

let sessions: Sess[] = [];
let activeMap: Record<string, { type: string }> = {};
let messages: Record<string, any[]> = {};
let permissions: any[] = [];
let forms: any[] = [];
let seq = 100;

function reset() {
  const now = Date.now();
  sessions = [
    { id: "ses_1", projectID: "p_blood", title: "Blood UI", agent: "build", model: { providerID: "console-google", id: "gemini-4-cobalt-m-eap", variant: "medium" }, time: { updated: now }, location: { directory: "/Users/adam/repos/blood2" } },
    { id: "ses_2", projectID: "012780c4-0000-0000-0000-000000000001", title: "OpenCode Manager", agent: "build", model: { providerID: "anthropic", id: "claude-opus-4-5", variant: "high" }, time: { updated: now - 400000, idle: 200, viewed: 100 }, location: { directory: "/Users/adam/repos/opencode" } },
    { id: "ses_3", projectID: "p_ios", title: "Blood iOS", agent: "build", model: { providerID: "openai", id: "gpt-6-3-astra", variant: "medium" }, time: { updated: now - 7200000 }, location: { directory: "/Users/adam/repos/blood-opencode-ios" } },
  ];
  activeMap = { ses_1: { type: "running" } };
  messages = {
    ses_1: [
      {
        id: "m3", type: "assistant",
        model: { id: "gemini-4-cobalt-m-eap", variant: "medium" },
        content: [
          { type: "tool", id: "t1", name: "edit", state: { status: "completed", input: { filePath: "/Users/adam/repos/blood2/compiler/own/sig.blood" }, metadata: { additions: 32, deletions: 2 } } },
          { type: "text", text: "Noted — all CI checks on [`#8085`](https://github.com/anomalyco/blood-private/pull/8085) R2 are **100% green** (`23/23`). Waiting on `v0.0.15` seed PR in _blood2_.\n\n```blood\npub fn sg_linear_handle(ty: Type) -> bool {\n    ty.is_transparent_u64()\n}\n```\n\n| Target | Status | Size |\n|---|---|---|\n| ios-arm64 | Ready | 1.5 MB |\n| android-arm64 | Requested | — |" },
        ],
      },
      { id: "m2", type: "assistant", content: [{ type: "tool", id: "t0", name: "execute", state: { status: "completed", output: "4/4 passed" } }] },
      { id: "m1", type: "user", text: "Check #8085 status and let me know when ready." },
    ],
    ses_2: [{ id: "m21", type: "user", text: "Status update?" }, { id: "m22", type: "assistant", content: [{ type: "text", text: "All queues healthy." }] }],
    ses_3: [{ id: "m31", type: "user", text: "Ship Resonance." }, { id: "m32", type: "assistant", content: [{ type: "text", text: "Resonance needle field is live." }] }],
  };
  permissions = [];
  forms = [];
}
reset();

const server = Bun.serve({
  port: Number(process.env.TOUR_PORT || 49995),
  hostname: "127.0.0.1",
  idleTimeout: 255,
  async fetch(req) {
    const u = new URL(req.url);
    const p = u.pathname;
    if (p === "/__tour/reset") { reset(); return Response.json({ ok: true }); }
    if (p === "/__tour/ask") {
      permissions = [{ id: "perm_1", sessionID: "ses_1", action: "shell", resources: ["blood test opencode_ios"], save: ["shell:blood test"], message: "Run the Blood test suite?" }];
      broadcast("permission.asked", { sessionID: "ses_1", id: "perm_1" });
      return Response.json({ ok: true });
    }
    if (p === "/__tour/question") {
      forms = [{
        id: "form_1", sessionID: "ses_1", title: "Which surface next?",
        fields: [{
          key: "surface", type: "string", title: "Pick one to verify", required: true,
          options: [
            { value: "drawer", label: "Session drawer", description: "Pins, search, and status at a glance." },
            { value: "picker", label: "Model picker", description: "Search models and switch reasoning." },
          ],
        }],
      }];
      broadcast("form.created", { sessionID: "ses_1", id: "form_1" });
      return Response.json({ ok: true });
    }
    if (p === "/auth/connect/v") return Response.json({ token: "1700000000.toktoktoktoktoktoktoktok", device: { name: "Mac Studio" } });
    if (p === "/api/info") return Response.json({ version: "2.1.0", pid: 1 });
    if (p === "/api/location") return Response.json({ directory: "/Users/adam/repos/blood2" });
    if (p === "/api/project") return Response.json([
      { id: "012780c4-0000-0000-0000-000000000001", canonical: "/Users/adam/repos/opencode", name: "opencode" },
      { id: "p_blood", canonical: "/Users/adam/repos/blood2", name: "blood2", icon: { color: "red" } },
      { id: "p_ios", canonical: "/Users/adam/repos/blood-opencode-ios", name: "blood-opencode-ios", icon: { color: "blue" } },
    ]);
    if (p === "/api/session/active") return Response.json({ data: activeMap });
    if (p === "/api/session" && req.method === "GET") {
      const q = (u.searchParams.get("search") || "").toLowerCase();
      const arch = u.searchParams.get("archived") === "true";
      const list = sessions.filter(s => !!s.archived === arch && (!q || s.title.toLowerCase().includes(q)));
      return Response.json({ data: list });
    }
    if (p === "/api/session" && req.method === "POST") {
      const body = await req.json().catch(() => ({}));
      const id = `ses_${++seq}`;
      const s: Sess = {
        id, projectID: "p_blood", title: "New Session", agent: "build",
        model: { providerID: "console-google", id: "gemini-4-cobalt-m-eap", variant: "medium" },
        time: { updated: Date.now() },
        location: { directory: body.directory || "/Users/adam/repos/blood2" },
      };
      sessions.unshift(s);
      messages[id] = [];
      broadcast("session.created", { sessionID: id });
      return Response.json({ data: s });
    }
    const mMsg = p.match(/^\/api\/session\/([^/]+)\/message$/);
    if (mMsg) return Response.json({ data: messages[decodeURIComponent(mMsg[1])] || [] });

    const mPrompt = p.match(/^\/api\/session\/([^/]+)\/prompt$/);
    if (mPrompt && req.method === "POST") {
      const sid = decodeURIComponent(mPrompt[1]);
      const body = await req.json().catch(() => ({}));
      const text = body.parts?.[0]?.text || body.text || "Hello";
      const uid = `u_${++seq}`;
      const aid = `a_${++seq}`;
      messages[sid] = messages[sid] || [];
      messages[sid].unshift({ id: uid, type: "user", text });
      activeMap[sid] = { type: "running" };
      broadcast("session.execution.started", { sessionID: sid });
      setTimeout(() => broadcast("session.text.delta", { sessionID: sid, assistantMessageID: aid, delta: "Streamed live " }), 250);
      setTimeout(() => broadcast("session.text.delta", { sessionID: sid, assistantMessageID: aid, delta: "over SSE in Blood!" }), 550);
      setTimeout(() => {
        const full = "Streamed live over SSE in Blood!";
        messages[sid].unshift({ id: aid, type: "assistant", content: [{ type: "text", text: full }] });
        delete activeMap[sid];
        broadcast("session.text.ended", { sessionID: sid, assistantMessageID: aid, text: full });
        broadcast("session.execution.succeeded", { sessionID: sid });
      }, 900);
      return Response.json({ ok: true });
    }

    const mInt = p.match(/^\/api\/session\/([^/]+)\/interrupt$/);
    if (mInt && req.method === "POST") {
      const sid = decodeURIComponent(mInt[1]);
      delete activeMap[sid];
      broadcast("session.execution.interrupted", { sessionID: sid });
      return Response.json({ ok: true });
    }

    const mMod = p.match(/^\/api\/session\/([^/]+)\/model$/);
    if (mMod && req.method === "POST") {
      const sid = decodeURIComponent(mMod[1]);
      const body = await req.json().catch(() => ({}));
      const s = sessions.find(x => x.id === sid);
      if (s) s.model = { providerID: body.providerID || s.model.providerID, id: body.modelID || body.id || s.model.id, variant: body.variant };
      return Response.json({ ok: true });
    }

    const mAg = p.match(/^\/api\/session\/([^/]+)\/agent$/);
    if (mAg && req.method === "POST") {
      const sid = decodeURIComponent(mAg[1]);
      const body = await req.json().catch(() => ({}));
      const s = sessions.find(x => x.id === sid);
      if (s && body.agent) s.agent = body.agent;
      return Response.json({ ok: true });
    }

    const mPerm = p.match(/^\/api\/session\/([^/]+)\/permission\/([^/]+)\/reply$/);
    if (mPerm && req.method === "POST") {
      const pid = decodeURIComponent(mPerm[2]);
      permissions = permissions.filter(x => x.id !== pid);
      broadcast("permission.replied", { sessionID: decodeURIComponent(mPerm[1]), id: pid });
      return Response.json({ ok: true });
    }

    const mForm = p.match(/^\/api\/session\/([^/]+)\/form\/([^/]+)\/reply$/);
    if (mForm && req.method === "POST") {
      const fid = decodeURIComponent(mForm[2]);
      forms = forms.filter(x => x.id !== fid);
      broadcast("form.replied", { sessionID: decodeURIComponent(mForm[1]), id: fid });
      return Response.json({ ok: true });
    }

    const mSess = p.match(/^\/api\/session\/([^/]+)$/);
    if (mSess && req.method === "DELETE") {
      const sid = decodeURIComponent(mSess[1]);
      sessions = sessions.filter(x => x.id !== sid);
      broadcast("session.deleted", { sessionID: sid });
      return Response.json({ ok: true });
    }
    if (mSess && req.method === "PATCH") {
      const sid = decodeURIComponent(mSess[1]);
      const body = await req.json().catch(() => ({}));
      const s = sessions.find(x => x.id === sid);
      if (s) {
        if (typeof body.title === "string") s.title = body.title;
        if (typeof body.archived === "boolean") s.archived = body.archived;
      }
      return Response.json({ data: s });
    }

    if (p === "/api/model") return Response.json({
      data: [
        { id: "gemini-4-cobalt-m-eap", modelID: "gemini-4-cobalt-m-eap", providerID: "console-google", name: "Google Gemini 4 Cobalt M (EAP)", enabled: true, status: "active", variants: [{ id: "low" }, { id: "medium" }, { id: "high" }, { id: "xhigh" }] },
        { id: "claude-opus-4-5", modelID: "claude-opus-4-5", providerID: "anthropic", name: "Claude Opus 4.5", enabled: true, status: "active", variants: [{ id: "low" }, { id: "medium" }, { id: "high" }] },
        { id: "gpt-6-3-astra", modelID: "gpt-6-3-astra", providerID: "openai", name: "OpenAI GPT-6.3 Astra", enabled: true, status: "active", variants: [{ id: "medium" }, { id: "high" }] },
      ],
    });
    if (p === "/api/agent") return Response.json({
      data: [
        { id: "build", name: "build", description: "Default coding agent.", mode: "primary" },
        { id: "plan", name: "plan", description: "Read-only planning mode.", mode: "primary" },
      ],
    });
    if (p === "/api/permission/request") return Response.json({ data: permissions });
    if (p === "/api/form") return Response.json({ data: forms });
    if (p === "/api/event") {
      let ctrlRef: ReadableStreamDefaultController<Uint8Array> | null = null;
      let timer: ReturnType<typeof setInterval> | undefined;
      const stream = new ReadableStream<Uint8Array>({
        start(ctrl) {
          ctrlRef = ctrl;
          sseClients.add(ctrl);
          ctrl.enqueue(enc.encode('data: {"type":"server.connected","data":{}}\n\n'));
          timer = setInterval(() => { try { ctrl.enqueue(enc.encode(": keepalive\n\n")); } catch {} }, 10000);
        },
        cancel() {
          if (timer) clearInterval(timer);
          if (ctrlRef) sseClients.delete(ctrlRef);
        },
      });
      return new Response(stream, { headers: { "Content-Type": "text/event-stream", "Cache-Control": "no-cache" } });
    }
    if (p.endsWith("/view")) return Response.json({ ok: true });
    return new Response("404", { status: 404 });
  },
});
console.log("TOUR_READY", server.port);
TS

echo "==> Generating Xcode project..."
/Users/adam/.local/bin/xcodegen generate >/dev/null

echo "==> Booting Simulator ($SIM)..."
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null

TOUR_PORT="$PORT" bun run "$OUT/srv.ts" > "$OUT/srv.log" 2>&1 &
SPID=$!
RPID=""
cleanup() {
  [ -n "$RPID" ] && kill -INT "$RPID" 2>/dev/null && wait "$RPID" 2>/dev/null || true
  kill "$SPID" 2>/dev/null || true
  rm -f "$OUT/srv.ts"
}
trap cleanup EXIT
sleep 0.6

if [ "$RECORD" = "1" ]; then
  xcrun simctl io "$SIM" recordVideo --codec=h264 --force "$OUT/tour-$SUFFIX.mp4" >/dev/null 2>&1 &
  RPID=$!
  sleep 0.4
fi

xcrun simctl terminate "$SIM" ai.opencode.mobilecode 2>/dev/null || true
echo "==> Running OpenCodeBloodUITests/TourTests ($SUFFIX)..."
TEST_RUNNER_TOUR=1 \
TEST_RUNNER_TOUR_PORT="$PORT" \
TEST_RUNNER_TOUR_LIGHT="$LIGHT" \
TEST_RUNNER_TOUR_SHOT_DIR="$OUT/shots" \
xcodebuild test \
  -project OpenCodeBlood.xcodeproj \
  -scheme OpenCodeBlood \
  -destination "platform=iOS Simulator,id=$SIM" \
  -derivedDataPath "$DD" \
  -only-testing:OpenCodeBloodUITests/TourTests \
  -resultBundlePath "$OUT/tour-$SUFFIX.xcresult" \
  CODE_SIGNING_ALLOWED=NO > "$OUT/test.log" 2>&1 || {
    echo "==> TOUR FAILED! Tail of log:"
    grep -E "error:|Assertion Failure|Test Case .* (passed|failed)|TEST FAILED" "$OUT/test.log" | tail -n 40
    exit 1
  }

grep -E "Test Case .* (passed|failed)|TEST SUCCEEDED" "$OUT/test.log" | tail -n 10
echo "==> Screenshots: $OUT/shots"
ls -1 "$OUT/shots"