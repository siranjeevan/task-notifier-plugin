# Antigravity Task Notifier

A minimal, local-first macOS menu bar & desktop companion app (Flutter + native Swift + Antigravity plugin) that sends native macOS notifications with configurable sounds when Google Antigravity IDE agents complete tasks or wait on supported input/permission prompts—with **zero notification history stored on disk**.

---

## Architecture

```text
Antigravity IDE / App / CLI
   │  (hooks.json: SessionStart, PreToolUse[ask_question|ask_permission], PostToolUse, Stop)
   ▼
antigravity-plugin/ (TypeScript -> Node.js ESM)
   │  • Validates payload, strips sensitive content, assigns deterministic SHA-256 eventId
   │  • Signs canonical envelope with HMAC-SHA256 (~/.agynotify/ipc.token, 0600)
   ▼
~/.agynotify/events.sock (AF_UNIX, 0600)
   │
   ▼
app/macos/Runner/ (Swift Native Engine)
   ├─ IPCServer.swift          — UNIX socket, HMAC + nonce + skew verification
   ├─ NotificationEngine.swift — UNUserNotificationCenter, 14 macOS + custom sounds, in-memory dedup
   ├─ MenuBarController.swift  — NSStatusItem menu bar controls
   ├─ LaunchAtLoginManager.swift — SMAppService.mainApp (macOS 13+)
   └─ PreferencesStore.swift   — UserDefaults toggles & sound preferences
   │
   ▼ (MethodChannel + EventChannel)
app/lib/ (Flutter Material 3 Dark UI)
   └─ HomeScreen — Notification toggles, live status, interactive sound chips + custom file picker
```

---

## Compatibility & Supported Events

Verified against **Antigravity IDE 2.9.0** and **`agy` CLI 1.3.4**:

| Lifecycle Event | Source Hook | Emitted Notification |
|---|---|---|
| Task Completed | `Stop` (`NO_TOOL_CALL`, etc., `USER_CANCELED` ignored) | `Task Completed` |
| Task Stopped / Error | `Stop` (`ERROR`, `MAX_INVOCATIONS`, etc.) | `Task Stopped` |
| Agent Needs Input | `PreToolUse` (`ask_question`) | `Action Required` |
| Agent Requests Permission | `PreToolUse` (`ask_permission`) | `Approval Required` |

See [docs/FEASIBILITY_REPORT.md](docs/FEASIBILITY_REPORT.md) for the full compatibility analysis.

---

## Setup & Tests

```bash
# Build & validate plugin
cd antigravity-plugin && npm install && npm run build && agy plugin validate .

# Run plugin unit & IPC integration tests
cd .. && node --test tests/unit/plugin-detector.test.mjs tests/integration/ipc-bridge.integration.test.mjs

# Analyze, test, and build macOS app
cd app && flutter analyze && flutter test && flutter build macos --release

# Run live .app end-to-end test
cd .. && node tests/integration/live-app-e2e.mjs
```
