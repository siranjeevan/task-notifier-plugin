# Implementation Plan — Antigravity Task Notifier

## Architecture Overview (4 Layers)

1. **Shared Contracts & Schemas (`shared/`)**
   - `shared/schemas/event.schema.json`: Formal JSON Schema (Draft 2020-12) defining `task.completed`, `task.failed`, `agent.input_required`, `agent.approval_required`, `agent.input_resolved`, and `session.started` / `bridge.heartbeat`.
   - `shared/event-contracts/ipc-protocol.md`: Framing, Unix domain socket path, `0600` secret token + HMAC-SHA256 authentication, replay protection, and deduplication rules.

2. **Layer 1 & 2 — Antigravity Plugin & Event Bridge (`antigravity-plugin/`)**
   - Official Antigravity plugin layout:
     - `plugin.json` (passes `agy plugin validate`)
     - `hooks.json` (`SessionStart`, `PreToolUse` matching `ask_question|ask_permission`, `PostToolUse` matching `ask_question|ask_permission`, `Stop`)
     - `src/` (TypeScript source) compiled to `scripts/` (self-contained Node.js ESM/CJS `.mjs` entrypoints with zero external runtime dependencies so `node ./scripts/hook-handler.mjs` runs fast `< 50ms` inside Antigravity hooks!)
   - Features:
     - Validates Antigravity `stdin` hook payloads.
     - Assigns deterministic `eventId` (SHA-256 of `conversationId + hookEventName + executionNum/stepIdx + toolCallId`) for idempotent deduplication.
     - Sanitizes metadata (strips raw code/prompts beyond short safe preview).
     - Signs IPC envelope with `HMAC-SHA256` using the local `ipc.token`.
     - Sends over Unix domain socket (`events.sock`) with short connect/write timeout (`800ms`) so hooks never stall the IDE if the desktop app is closed.
     - Always exits `0` with valid Antigravity hook JSON (`{}` for `Stop`/`PostToolUse`/`SessionStart`, `{"decision":"allow"}` for `PreToolUse` so default policy is preserved) and writes structured local logs without leaking secrets.

3. **Layer 3 — Native macOS Engine & IPC Server (`app/macos/Runner/`)**
   - `IPCServer.swift`: Non-blocking BSD/DispatchIO Unix domain socket server listening on `~/Library/Application Support/AntigravityTaskNotifier/run/events.sock` (`0600`), creating `ipc.token` (`0600`) if missing, verifying HMAC-SHA256 + timestamp + nonce replay cache + JSON schema + duplicate `eventId` window.
   - `SQLiteStore.swift`: Native SQLite3 C-API (`libsqlite3`) store in `~/Library/Application Support/AntigravityTaskNotifier/history.db` (`0600`) for notification history, event deduplication persistence across restarts, and stats queries.
   - `NotificationEngine.swift`: `UNUserNotificationCenter` integration (requests real macOS authorization, checks `authorizationStatus` before reporting delivery, never reports `.delivered` when denied or errored, supports custom/system macOS `UNNotificationSound` names for completion vs. action-required, respects user preferences).
   - `MenuBarController.swift`: `NSStatusItem` menu bar icon & dynamic menu (App status, Monitoring enabled/disabled, Antigravity connection status, Recent notification, Open Dashboard, Pause/Resume Monitoring, Quit).
   - `LaunchAtLoginManager.swift`: `SMAppService.mainApp` wrapper (macOS 13+) for genuine Launch at Login toggle & status.
   - `DiagnosticLogger.swift`: Structured JSONL local diagnostic log with rotation (`~/Library/Logs/AntigravityTaskNotifier/notifier.log`).
   - `AppDelegate.swift` & `MainFlutterWindow.swift`: Keeps app running in background when dashboard window is closed (`windowShouldClose` hides window and switches activation policy smoothly or keeps status item active); bridges all state/commands/history/preferences to Flutter over `MethodChannel` and `EventChannel`.

4. **Layer 4 — Flutter Desktop Application (`app/lib/`)**
   - Dark-first Material 3 theme (`#0D0E12` / `#14161D` charcoal surfaces, `#7C3AED` / `#8B5CF6` violet/purple accents, crisp 1px `#262936` borders, clean desktop typography).
   - Screens:
     - **Dashboard**: Monitoring toggle, Antigravity connection status (live heartbeat/last-seen), macOS notification permission banner if denied (with button to open System Settings), KPI counters (Total Completed, Total Action Required, Today's Notifications), Recent Activity list.
     - **History**: Searchable & filterable (`All`, `Completed`, `Action Required`) SQLite-backed list showing event type badge, task/workspace name, title, message, timestamp, and real delivery status (`Delivered`, `Suppressed`, `Permission Denied`, `Failed`).
     - **Settings**:
       - General: Launch at login, Start monitoring automatically, Show menu bar icon, Background monitoring toggle, Plugin installation status & helper.
       - Task Completion: Enable completion notifications, Sound picker (Glass, Ping, Hero, Purr, Subtle, None), Notification preview toggle.
       - Action Required: Enable question notifications, Enable permission-tool notifications, Distinct sound picker, Explicit documentation banner explaining supported vs. unsupported IDE hooks.
       - Privacy: Local-only processing badge, exact stored fields breakdown, Clear History (with confirmation), Export History to local JSON/CSV file.
       - Diagnostics: Live IPC socket path, recent structured diagnostic log tail, Antigravity plugin validation status.

5. **Verification & Packaging**
   - Unit tests: TypeScript/Node plugin contract, sanitization, HMAC, deduplication tests; Dart model/provider/widget tests; Swift/IPC integration harness.
   - Integration tests covering all 7 required scenarios (Task Completion, Input Required + non-false-positive guard, Duplicate Prevention, Background Operation, IDE Restart/Reconnect, Permission Denied handling, Privacy audit).
   - Release `.app` bundle built with `flutter build macos --release` and verified end-to-end.
