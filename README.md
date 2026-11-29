# Antigravity Task Notifier

A standalone macOS menu bar and desktop companion app (Flutter + native Swift + official Antigravity TypeScript/Node plugin) that sends native macOS notifications when Google Antigravity IDE agents finish tasks or pause on supported input/permission prompts.

---

## Architecture

```text
Antigravity IDE / App / CLI
   │  (Official hooks.json: SessionStart, PreToolUse[ask_question|ask_permission], PostToolUse, Stop)
   ▼
antigravity-plugin/ (TypeScript -> Node.js ESM)
   │  • Validates payload, strips sensitive content, assigns SHA-256 eventId
   │  • Signs canonical envelope with HMAC-SHA256 (ipc.token, 0600)
   ▼
~/.agynotify/events.sock (AF_UNIX, 0600)
   │
   ▼
app/macos/Runner/ (Swift Native Engine)
   ├─ IPCServer.swift          — UNIX socket, HMAC + nonce + skew verification
   ├─ NotificationEngine.swift — UNUserNotificationCenter, sounds, permission checks
   ├─ SQLiteStore.swift        — Local history & dedup store (history.db, 0600)
   ├─ MenuBarController.swift  — NSStatusItem menu bar icon & controls
   ├─ LaunchAtLoginManager.swift — SMAppService.mainApp (macOS 13+)
   └─ DiagnosticLogger.swift   — Structured JSONL local logs
   │
   ▼ (MethodChannel + EventChannel)
app/lib/ (Flutter Material 3 Dark UI)
   ├─ Dashboard   — Live status, KPIs, permission/plugin banners, recent activity
   ├─ History     — Searchable & filterable local SQLite log
   ├─ Settings    — General, Task Completion, Action Required, Privacy controls
   └─ Diagnostics — Socket health, permission status, structured log viewer
```

---

## Compatibility & Supported Events

Verified against **Antigravity IDE 2.9.0** and **`agy` CLI 1.3.4**:

| Lifecycle Event | Source Hook | Emitted Notification |
|---|---|---|
| Task Completed | `Stop` (`NO_TOOL_CALL`, etc., `USER_CANCELED` ignored) | `Antigravity — Task Completed` |
| Task Stopped / Error | `Stop` (`ERROR`, `MAX_INVOCATIONS`, etc.) | `Antigravity — Task Stopped` |
| Agent Needs Input | `PreToolUse` (`ask_question`) | `Antigravity — Action Required` |
| Agent Requests Permission | `PreToolUse` (`ask_permission`) | `Antigravity — Approval Required` |

> **Important Platform Boundary:** Antigravity IDE 2.9.0 does not expose a dedicated `Notification` or `PermissionRequest` hook event, and general `PreToolUse` payloads (e.g., `run_command`, `write_to_file`) do not indicate whether the permission engine resolved to `Ask` or `Allow`. Therefore, general tool calls are intentionally **not** classified as approval requests to guarantee zero false positives. See [docs/FEASIBILITY_REPORT.md](docs/FEASIBILITY_REPORT.md) for full details.

---

## Setup & Installation

### 1. Build the Antigravity Plugin

```bash
cd antigravity-plugin
npm install
npm run build
agy plugin validate ./
```

### 2. Build the macOS Desktop Application

```bash
cd app
flutter pub get
flutter build macos --release
```

The release `.app` bundle is created at:
`app/build/macos/Build/Products/Release/antigravity_task_notifier.app` (display name: **Antigravity Task Notifier**).

You can copy it to `/Applications/Antigravity Task Notifier.app` and launch it.

### 3. Install the Antigravity Plugin

Either:
- Open **Antigravity Task Notifier** → **Settings** → **General** → click **Install Plugin** (installs the bundled plugin cleanly to `~/.gemini/config/plugins/task-notifier`), **or**
- Install via Antigravity CLI:

```bash
agy plugin install ./antigravity-plugin
agy plugin list
```

---

## Running Tests

### Plugin Unit & IPC Bridge Integration Tests

```bash
cd antigravity-plugin && npm run build
node --test tests/unit/plugin-detector.test.mjs
node --test tests/integration/ipc-bridge.integration.test.mjs
```

### Flutter Analyzer & Widget Tests

```bash
cd app
flutter analyze
flutter test
```

### Live macOS `.app` End-to-End Test

```bash
node tests/integration/live-app-e2e.mjs
```

---

## Privacy

See [PRIVACY.md](PRIVACY.md) for full details on local-only storage, zero external network usage, minimal metadata retention, and deletion controls.
