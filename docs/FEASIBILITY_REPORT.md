# Technical Feasibility Report — Antigravity Task Notifier

**Date:** 2026-11-29  
**Target Environment:** macOS 27.2.1 (arm64 / Apple Silicon)  
**Installed Antigravity IDE:** `Antigravity IDE.app` v2.9.0 (`/Applications/Antigravity IDE.app/Contents/Info.plist`)  
**Installed Antigravity CLI:** `agy` v1.3.4 (`/Users/Jeevith/.local/bin/agy`)  
**Primary Sources:** Official Antigravity documentation (`https://antigravity.google/docs/plugins.md`, `https://antigravity.google/docs/build-plugins.md`, `https://antigravity.google/docs/hooks.md`, `https://antigravity.google/docs/permissions.md`) and built-in `agy-customizations` docs.

---

## 1. Compatibility Matrix (Section 4 Verification)

| # | Verification Item | Status | Verified Findings |
|---|---|---|---|
| 1 | Official plugin development documentation | **Verified** | Documented at `https://antigravity.google/docs/plugins.md` and `https://antigravity.google/docs/build-plugins.md`, plus local `agy-customizations/docs/plugins.md` and `hooks.md`. |
| 2 | Official plugin installation process | **Verified** | Install globally to `~/.gemini/config/plugins/<name>/` (or via `agy plugin install <path>`), or per-workspace to `.agents/plugins/<name>/`. Managed via `agy plugin list\|enable\|disable\|uninstall`. |
| 3 | Plugin manifest structure | **Verified** | `plugin.json` (or `.antigravity-plugin/plugin.json`) following `https://antigravity.google/schemas/v1/plugin.json` (`additionalProperties: false`, required lowercase kebab-case `name`, optional `displayName`, `version`, `description`, `logo`, `suggestedPrompts`, `author`, `homepage`, `repository`, `license`, `keywords`, `disabled`). |
| 4 | Supported lifecycle hook events | **Verified (6 events)** | `hooks.json` at plugin root supports strictly 6 events: `SessionStart`, `PreToolUse`, `PostToolUse`, `PreInvocation`, `PostInvocation`, and `Stop`. |
| 5 | `Stop` event behavior & payload | **Verified** | Fires when the agent execution loop terminates. Payload (camelCase JSON on `stdin`) includes `conversationId`, `workspacePaths`, `transcriptPath`, `artifactDirectoryPath`, `modelName`, `lastUserInput`, `hookEventName`, `cwd`, `executionNum`, `terminationReason`, `error` (optional), `fullyIdle` (boolean), and `continuationActive` (optional boolean). Must exit `0` and output `{}` (or `{"decision":"continue","reason":"..."}` to block stopping). |
| 6 | Official user input / approval request event | **Partially Supported (Explicit Limitation)** | **No dedicated `Notification`, `PermissionRequest`, or `ApprovalRequired` hook exists.** However, `PreToolUse` with matcher `ask_question\|ask_permission` deterministically fires when the agent calls `ask_question` (interactive user prompt) or `ask_permission` (explicit scoped permission prompt), and `PostToolUse` fires after completion. Implicit tool-approval prompts (`run_command`, `write_to_file`, etc. in `Ask`/`Default` mode) are **not** distinguishable in `PreToolUse` (see Section 2). |
| 7 | Plugin validation commands | **Verified** | `agy plugin validate <path>` validates `plugin.json` and `hooks.json` in CLI 1.3.4 (`--strict` and `--json` documented in live docs; note CLI 1.3.4 accepts `agy plugin validate <path>`). |
| 8 | Plugin installation & debugging process | **Verified** | `agy plugin install <local-path>`, `agy plugin list [--json]`, `agy plugin enable/disable <name>`, and runtime hook logs in `~/.gemini/antigravity/log/cli-*.log` (`command_hook_executor.go`). |
| 9 | Can plugins execute local commands? | **Verified** | Yes. Hook handlers of `"type": "command"` execute via `sh -c` on macOS with `cwd` set to `<plugin-root>`, receiving `PLUGIN_ROOT` and `PLUGIN_DATA` env vars and JSON on `stdin`. Note: on this Apple Silicon Mac, `/usr/local/bin/python3` fails with `Bad CPU type in executable`, whereas `/opt/homebrew/bin/node` (v26.12.1) runs natively on `arm64`. Using Node.js (`node ./scripts/...`) avoids Python CPU/path mismatches and aligns with official recommendations. |
| 10 | Installed IDE v2.9.0 support | **Verified** | Antigravity IDE 2.9.0 spawns `/Users/Jeevith/.gemini/bin/agy --hub --hub-port=... --app_data_dir=antigravity` and loads plugins from `~/.gemini/config/plugins/` and `.agents/plugins/` as well as hooks in `hooks.json`. |

---

## 2. Explicit Limitation: Input-Required & Approval Events

### What Works Deterministically (Zero False Positives)
1. **Task Completion (`Stop` hook):**
   - Fires on turn termination.
   - We inspect `terminationReason`, `error`, and `fullyIdle`:
     - Normal completion (`NO_TOOL_CALL`, `model_stop`, `TERMINAL_STEP_TYPE`, `INJECTED_RESPONSE`, or when `fullyIdle == true` without `USER_CANCELED`): emits `task.completed`.
     - Error termination (`terminationReason == "ERROR"`, `MAX_INVOCATIONS`, `MAX_FORCED_INVOCATIONS`, `MAX_TOKEN_BUDGET_EXCEEDED`, or non-empty `error`): emits `task.failed` (or `task.completed` with error status clearly indicated).
     - User cancellation (`USER_CANCELED`): suppressed by default (not classified as an unexpected completion or action-required), or recorded cleanly without false alert.
2. **Explicit Input-Required (`PreToolUse` on `ask_question`):**
   - Antigravity's official `ask_question` tool always pauses execution to wait for user answers.
   - `PreToolUse` receives `toolCall.name == "ask_question"` and `toolCall.args.questions` (from which we extract only the sanitized prompt count/short prompt title if preview is enabled, never full conversation transcripts).
   - Emits `agent.input_required` (`subtype: "question"`).
3. **Explicit Permission Request (`PreToolUse` on `ask_permission`):**
   - Antigravity's official `ask_permission` tool pauses execution to request scoped permission (`Action`, `Target`, `Reason`).
   - Emits `agent.approval_required` (`subtype: "permission_tool"`).
4. **Resolution Tracking (`PostToolUse` on `ask_question|ask_permission`):**
   - Fires immediately after the user responds to `ask_question` or `ask_permission`, updating connection/activity state cleanly.
5. **Session Lifecycle (`SessionStart`):**
   - Fires once when a conversation session starts, allowing the plugin to register/refresh IDE connection liveness with the desktop companion without polling.

### What Is Unsupported in Antigravity IDE 2.9.0 / `agy` 1.3.4
- **Implicit Tool-Execution Approval Prompts (e.g., `run_command`, `write_to_file`, `mcp_*` when permission preset is `Default` or `Request Review`):**
  - Antigravity `hooks.json` does **not** have a `Notification`, `PermissionRequest`, or `ApprovalRequired` hook event.
  - While `PreToolUse` fires before every tool call, its `stdin` payload (`toolCall.name`, `toolCall.args`, `stepIdx`, and common metadata) does **not** include the permission engine's decision (`Allow` vs `Ask` vs `Deny`).
  - Therefore, a plugin hook on `run_command` or `write_to_file` **cannot** distinguish between a command that runs immediately inside the sandbox/allowlist vs. one that pauses and prompts the user for approval.
  - **Architectural Decision:** In strict compliance with Requirements 2B, 4, and 13 ("Do not classify every paused agent as waiting for user input" / "Do not fabricate support or silently replace the event with unreliable polling"), this application **does NOT trigger false-positive approval alerts on general `PreToolUse` events**. It only emits `action_required` notifications for verified `ask_question` and `ask_permission` lifecycle events, and clearly surfaces this Antigravity platform boundary in the UI and documentation.

---

## 3. Privacy & Security Design Alignment

- **Local-only IPC:** Unix domain socket at `~/.agynotify/events.sock` with `0700` directory permissions and `0600` socket permissions (short path guarantees compliance with macOS's 104-byte `sun_path` limit).
- **Message Authentication:** Per-installation 256-bit shared secret stored in `~/.agynotify/ipc.token` (`0600`). Every IPC frame carries an `HMAC-SHA256` signature (`X-Notifier-Signature`) computed over `<timestamp>.<nonce>.<canonicalPayload>`, with timestamp skew checks (`<= 60s`) and nonce replay protection.
- **Minimal Metadata Only:** Never stores or transmits source code, full file contents, full tool arguments, or `transcript.jsonl` conversation histories. Only stores safe metadata: `eventId`, `eventType`, `subtype`, `conversationId` (hashed or truncated/UUID reference), `workspaceName` (basename only by default, optional full path disabled from notifications), `modelName`, `taskTitle` (sanitized short excerpt <= 80 chars when preview is enabled), `timestamp`, `durationMs`, and `deliveryStatus`.
- **Zero Network Calls:** No telemetry, no analytics, no HTTP/HTTPS calls, no cloud sync.
