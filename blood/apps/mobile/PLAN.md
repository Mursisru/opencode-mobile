# OpenCode iOS (Blood) — Feature-Parity Roadmap

> **Repo:** `/Users/adam/repos/blood-opencode-ios` (local-only until Adam asks to push)  
> **Parity target:** `/Users/adam/repos/opencode-ios` (read-only reference)  
> **Blood baseline:** `blood 0.0.14` (`origin/main` `65584ffba5`, app target `iOS 26.0` matching `opencode-ios`, Blood staticlib `ios-sim-arm64` / `ios-arm64`)  
> **Architecture (pivoted after M0 review):** **Native Objective-C UIKit + iOS 26 Liquid Glass driven by a pure-Blood core.**  
> - **Pure Blood core (`app/` → `libBloodApp.a`, ~760 KB):** Owns all state, reducers, JSON/`std.Json` persistence, and (M1+) OpenCode V2 REST/SSE protocol decoding, networking, and domain logic. Zero `pkg/ui` Metal dependency (dropped staticlib from 2.4 MB → 760 KB).  
> - **Native Objective-C23 / UIKit host (`ios/`, zero SwiftUI):** Renders authentic iOS 26 UIKit chrome using `UIGlassEffect`, `UIGlassContainerEffect`, `UICornerConfiguration`, `UIScrollEdgeElementContainerInteraction`, `UICollectionView`, `UITableView`, `UITextView`, `UIMenu`, `UISheetPresentationController`, and spring pan gestures.  
> - **Upstream migration path:** As the Blood compiler resolves `COMPILER-OBJC-01` (moving linear `Retained<T>` into `@objc` `init*` ops), `COMPILER-OBJC-02` (Obj-C block front-end `CParam.Block`), and `COMPILER-OBJC-03` (`pkg/objc` iOS link/targets + `dispatch_async` + `blood-bindgen` UIKit), UIKit view wiring can migrate directly into Blood `@objc` bindings. Custom Metal `CAMetalLayer` stays reserved for custom visuals (e.g. M5 Voice Living Orb).

## 1. Parity Target Inventory (`/Users/adam/repos/opencode-ios`)

- **Total non-vendor `.swift` files:** **1,378** (44 vendor `.swift` excluded; generator is **Keel**, not Tuist; iOS 26.0, Swift 6).
- **Main app (`OpenCode`):** **885** `.swift` files (**~687** core files excluding 198 generated `WhatsNew/Entries` files):
  - `Settings` 250 (28 root, 202 WhatsNew [198 entries], 14 Onboarding, 4 Feedback, 2 Experimental)
  - `Voice` 93 · `Composer` 86 · `Transcript` 82 · `Drawer` 79 · `Session` 65
  - `Server` 41 · `Media` 39 · `Core` 39 · `System` 33 · `Diagnostics` 29 · `Tuning` 26 · `App` 17 · `Browser` 6
- **Extensions:** **11** `.swift` files (`OpenCodeWidgets` 5, `OpenCodeShare` 5, `OpenCodeNotifications` 1).
- **Tests:** **477** `.swift` files (`OpenCodeTests` 331, `OpenCodeUITests` 146).
- **Other:** 5 (`Archive` 2, `scripts` 1, `perf` 1, `Project.swift` 1).
- **Key SwiftPM deps:** `ComposableArchitecture` 1.26.2, `WebRTC` 154.0.0, `SwiftMath` 1.7.3 (plus `JavaScriptCore` + `libsqlite3` for built-in OnDevice server).
- **Notable non-features in `opencode-ios`:** No dedicated diff viewer (only revert-to-here staging/clear), no interactive terminal/PTY (read-only shell output + background shell list), no dedicated git/worktree UI, no Console account login (per-server Basic auth/headers + pairing links + provider OAuth).
- *(Reference note: `/Users/adam/repos/opencode-mobile` is a 5,133-file monorepo containing Android [3,022] + the same iOS app [2,020, 1,425 non-vendor `.swift`].)*

## 2. Architecture & Reuse

- **UI & state:** Pure Blood (`app/*.blood`) over `pkg/ui` + `pkg/ui/ios` (`ui.ios.Surface<Msg>`). All business logic, navigation, protocol decoding, and reducer transitions stay testable via `blood test` without Xcode/Simulator.
- **OpenCode protocol reuse:** Reuse/adapt `apps/opencode-tui/protocol/*.blood` (already UI-independent V2 REST/SSE DTOs, path builders, JSON decoders, and zero-DOM SSE delta fast path) once Milestone 1 begins.
- **Vendored Blood packages:** `.vendor/blood/` is populated read-only via `git -C /Users/adam/repos/blood2 archive origin/main` (`.gitignore`d, stamped with `.rev`). `/Users/adam/repos/blood2` is never mutated.
- **Upstream-first rule:** Every missing `pkg/ui/ios` seam, `pkg/objc` capability, or host service is tracked as `// UPSTREAM-BLOCKER: IOS-XX` and dispatched to the Manager session (`ses_dd19b9750fferXYgbeWbNJ7ldm`). Thin local `.m`/`.swift` shims are temporary and deleted once upstream lands.

## 3. Vertical Milestones

### Milestone 0 — Real-UI Walking Skeleton *(completed)*
- [x] Repo scaffold, `PLAN.md`, `scripts/sync-blood.sh`, `scripts/build-sim.sh`, `scripts/run-sim.sh`, XcodeGen `project.yml` (iOS 26.0, ARC Objective-C23, zero SwiftUI).
- [x] Pure Blood core (`libBloodApp.a`, 760 KB, `ios-sim-arm64`) exporting `blood_app_*` C ABI (`open`, `close`, `action`, `state_json`, `snapshot`) with `@derive(std.Json)` persistence.
- [x] Native UIKit + iOS 26 Liquid Glass clone of the real `opencode-ios` shell:
  - Default **Session/Chat** screen: floating Liquid Glass header (drawer circle w/ badge, interactive title/repo capsule, ellipsis `UIMenu` circle), edge-to-edge transcript (right-aligned 78% 18 pt user bubbles, plain-text assistant prose with bold/inline-code/bullets/code-blocks, no cards), centered empty state, and floating 56 pt Liquid Glass composer capsule (`+` menu, auto-growing `UITextView`, mic, 34 pt circular Send).
  - **Slide-over Drawer**: 78% width (400 pt cap), display corner-radius rounding on the slid session card, depth scale `0.96 → 1.0`, scrim, pan gesture + critically damped spring + haptics, bold 28 pt server title, morphing glass search pill, flat borderless 44 pt rows with trailing fade mask, project tiles, animated activity spinner, attention/unread dots, context menu (Pin/Delete), floating glass `New Session` capsule + settings circle.
  - Native `UITableViewStyleInsetGrouped` Settings sheet (Server Name, URL, System/Dark/Light appearance).
- [x] Pure Blood unit tests passing (2/2 via `blood test`), built via `xcodebuild`, verified on iPhone 17 (iOS 27.2) across 4 screenshots (chat dark, drawer dark, empty dark, chat light).
- [x] Upstream requests sent to Manager session (Batch 1 `IOS-01`–`IOS-10` + Batch 2 `COMPILER-OBJC-01/02/03`).

### Milestone 1 — Server Connection & Session List
- Adapt `apps/opencode-tui/protocol/*.blood` for V2 REST + SSE DTOs.
- Server profile CRUD (add/edit/delete/switch, Basic auth / headers, pairing-link redemption with parallel loopback/LAN/tailnet probing, connection health/doctor).
- Live HTTP transport (`pkg/http` + system TLS trust or thin `URLSession` shim) + background-to-main `wake()` callback into `BloodSurface`.
- Secure credential storage in iOS Keychain (`SecItem*` / `CredentialHost`).
- Live session drawer/list: pinned/recent sections, unread/working/attention indicators, pull-to-refresh, search, archive/unarchive, delete, rename, fork, drag-to-pin, catch-up banner, persisted snapshot cache for instant first frame.
- **Key upstream blockers:** `IOS-01` (async wake / `pkg/ui_inbox`), `IOS-02` (safe area + status bar + appearance), `IOS-03` (text input config: URL/secure/prefill), `IOS-04` (momentum scroll + horizontal drawer pan), `IOS-07` (Keychain `CredentialHost`), `IOS-08` (HTTPS/TLS + `NWPathMonitor`).

### Milestone 2 — Live Transcript & Streaming
- Live SSE `/api/event` subscription with reconnect/backoff, coalesced pending requests, and `EventStreamFocus` across foreground/background.
- Transcript list: streaming markdown (incremental healing, code blocks with syntax highlighting via `pkg/syntax`, quotes, tables, bands, streaming caret), LaTeX math rendering, user-message grouping, timestamps/day stamps, new-messages divider, scroll-to-bottom / follow behavior, history paging, text selection & reply quote, session-link chips, run error rows, compaction rows.
- Inline images, file previews, image gallery, and link previews (requires `IOS-05` Metal image uploads).
- Agent activity rows, subagent rows, and expandable tool-call cards.

### Milestone 3 — Composer, Attachments & Pending Requests
- Multiline composer (requires `IOS-03`/`IOS-06` `UITextView` via `NativeSlot` or `pkg/ui/ios` multiline input) with draft persistence, outbox/queued prompts, undo, keyboard morph, and send animations.
- Autocomplete for `@mentions` (files, agents, sessions), `/commands`, and skills.
- Agent picker & model picker (sections, reasoning effort/level scale, visibility).
- Attachments: photo library (`PHPicker`), camera capture + lenses, document import (`UIDocumentPicker`), pasted text cards, image drawing editor.
- Permissions & question forms: pull-to-answer `RequestDock`, allow/deny permission replies, multi-question forms, request review/collapse, cancellation.
- Live dictation.

### Milestone 4 — Files, Shells, Revert & Settings
- Revert-to-here staging & clear (undo transcript actions).
- Folder browser (working directory picker) & session/file search.
- Read-only shell output viewer & background work panel (list/stop running shells).
- Settings: servers/details/trays, connection diagnostics, QR pairing scanner (`AVCaptureSession`), appearance/themes (full generated palette), sessions, notifications, sound effects, haptics, model visibility, experimental flags, onboarding/welcome, feedback, What's New.
- Provider accounts (OAuth via `ASWebAuthenticationSession` / `SFSafariViewController` / API keys) & MCP auth.
- In-app browser (`SFSafariViewController`) + deep links (`opencode://`, universal links).
- Optional built-in OnDevice server ("This iPhone": `@opencode/core` in `JavaScriptCore` + `libsqlite3`).

### Milestone 5 — Voice & Live Call
- Hands-free voice call coordinator (Gemini Live / GPT Realtime via WebRTC + server voice).
- Voice delegation (create/steer sessions, workspace actions), realtime captions/transcript, turn-taking, reply watch.
- Floating call tray + Living Orb / Wisp Orb / DotScope Metal visuals.
- Audio routing, capture/playout (`AVFoundation`), raise-to-ear, call sounds/haptics, call logs.

### Milestone 6 — Extensions, Push & System Integration
- `OpenCodeNotifications`: E2E-encrypted push decryption (`NotificationCrypto` v2, per-server Keychain keys, badge ledger, communication notifications, deep-link routing).
- `OpenCodeShare`: App Group shared state, recent sessions/projects, direct send or handoff staging ("Continue in OpenCode").
- `OpenCodeWidgets`: Control Center controls, Live Activities (session runs, voice calls, dictation), App Intents / Shortcuts / Spotlight.
- Multi-scene iPad window support (`WindowRoster`, multipane shared events).
- Full parity test suite (unit + UI + visual regression snapshots).