# Privacy Policy & Data Handling — Antigravity Task Notifier

**Effective Date:** 2026-11-29  
**Architecture Model:** Local-First macOS Desktop Companion

Antigravity Task Notifier is engineered around data minimization, purpose limitation, local-only storage, and explicit user control.

---

## 1. Data We Collect and Store Locally

All data remains strictly on your local Mac inside your user Library directories (`~/Library/Application Support/AntigravityTaskNotifier/` and `~/Library/Logs/AntigravityTaskNotifier/`).

For each processed Antigravity lifecycle hook event, the application stores only the minimum metadata required to render notifications and display local history:

| Field | Purpose | Retention / Controls |
|---|---|---|
| `event_id` | Deterministic SHA-256 hash used to prevent duplicate notifications. | Stored in SQLite (`history.db`, `0600`); dedup cache pruned after 7 days; user-clearable anytime. |
| `event_type` & `subtype` | Distinguishes task completion (`task.completed`, `task.failed`) from action-required prompts (`agent.input_required`, `agent.approval_required`). | Stored in local SQLite; user-clearable anytime. |
| `workspace_name` | Basename only (e.g., `notify`, never full filesystem paths) to identify which workspace finished. | Stored in local SQLite; user-clearable anytime. |
| `model_name` | Optional model identifier from Antigravity hook metadata (e.g., `gemini-4-hydrogen`). | Stored in local SQLite; user-clearable anytime. |
| `task_preview` | Optional sanitized single-line preview (max 80 characters) with code blocks, URLs, and token-like strings stripped. Disabled immediately when **Show sanitized task preview** is toggled off in Settings. | Stored only when preview is enabled; user-clearable anytime. |
| `timestamp` & `duration_ms` | Shows when the task finished and how long the session ran. | Stored in local SQLite; user-clearable anytime. |
| `delivery_status` & `delivery_error` | Records whether macOS `UNUserNotificationCenter` accepted the banner (`delivered`, `permission_denied`, `suppressed`, `monitoring_paused`, `failed`). | Stored in local SQLite; user-clearable anytime. |

---

## 2. Data Explicitly Never Collected or Transmitted

Antigravity Task Notifier **never** reads, collects, transmits, or persists:

- Source code files or repository contents
- Full agent prompts or `transcript.jsonl` conversation histories
- Full file arguments or tool outputs
- User credentials, API keys, or Google account tokens
- Telemetry, crash analytics, usage metrics, or advertising identifiers

---

## 3. Network & IPC Security

- **Zero External Network Requests:** The application makes **no** outbound HTTP/HTTPS requests, opens **no** TCP/UDP network ports, and includes **no** analytics, telemetry, or cloud sync SDKs.
- **Local-Only IPC:** The Antigravity plugin communicates with the desktop application exclusively over a user-scoped UNIX domain stream socket (`~/.agynotify/events.sock`, permissions `0600`) inside a `0700` directory.
- **Message Authentication:** Every IPC frame is authenticated with `HMAC-SHA256` using a locally generated 256-bit random secret (`~/.agynotify/ipc.token`, mode `0600`), a `±60s` timestamp skew limit, and a `120s` nonce replay cache to prevent forged local messages.

---

## 4. User Controls (Access, Export, and Deletion)

- **Inspect & Search:** View all stored records in the **History** tab.
- **Export:** Export your local SQLite notification history to a JSON file on disk via **Settings > Privacy > Export Local History** or **History > Export JSON**.
- **Delete:** Permanently delete all stored notification history immediately via **Settings > Privacy > Clear Notification History**.
- **Disable Previews:** Turn off **Show sanitized task preview** in **Settings > Task Completion** to omit task preview text entirely.
- **Uninstall Cleanup:** Removing the application, `~/.gemini/config/plugins/task-notifier`, `~/Library/Application Support/AntigravityTaskNotifier`, and `~/Library/Logs/AntigravityTaskNotifier` erases all application data from your Mac.
