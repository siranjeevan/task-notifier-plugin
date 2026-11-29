# Local IPC Event Contract (v1.0)

## 1. Transport & Permissions

- **Transport**: Local-only UNIX domain stream socket (`AF_UNIX`, `SOCK_STREAM`). Never bound to TCP/UDP or any network interface.
- **Runtime Directory**: `~/.agynotify` (mode `0700`; overridable via `ANTIGRAVITY_NOTIFIER_RUN_DIR` in tests).
- **Socket Path**: `~/.agynotify/events.sock` (mode `0600`).
- **Shared Secret Path**: `~/.agynotify/ipc.token` (mode `0600`, 64-char hex string representing 32 random bytes).
- **Framing**: Single-line UTF-8 JSON terminated by `\n` (NDJSON). Maximum frame size: `16384` bytes (`16 KiB`).

## 2. Authentication & Replay Protection

Every event MUST carry:
- `timestamp`: ISO-8601 UTC timestamp (`YYYY-MM-DDTHH:mm:ss.sssZ`). Rejected if clock skew exceeds `±60` seconds.
- `nonce`: 16 random bytes formatted as 32 lowercase hex characters. Server maintains a sliding replay cache of seen nonces within the `120s` validity window.
- `signature`: Lowercase 64-character hex `HMAC-SHA256` using the UTF-8 bytes of `ipc.token` as key and the following newline-joined canonical string as message:

```text
${schemaVersion}
${eventId}
${eventType}
${subtype}
${sourceHook}
${timestamp}
${nonce}
${metadata.conversationId}
${metadata.workspaceName}
${metadata.modelName ?? ""}
${metadata.taskPreview ?? ""}
${metadata.toolName ?? ""}
${metadata.terminationReason ?? ""}
${metadata.fullyIdle === undefined ? "" : String(metadata.fullyIdle)}
${metadata.durationMs === undefined ? "" : String(metadata.durationMs)}
${metadata.ideSurface}
```

Verification in Swift MUST use constant-time comparison on the decoded digest bytes.

## 3. Deterministic Event IDs & Deduplication

- `eventId` is the SHA-256 hex digest of a deterministic key:
  - `Stop`: `stop:${conversationId}:${executionNum}:${terminationReason}:${inputHash16}:${transcriptByteSize}` (ensures multi-turn tasks in the same conversation generate distinct IDs while identical retries remain idempotent)
  - `PreToolUse`: `pre_tool:${conversationId}:${stepIdx}:${toolCall.id ?? toolCall.name}`
  - `PostToolUse`: `post_tool:${conversationId}:${stepIdx}:${toolCall.id ?? toolCall.name}`
  - `SessionStart`: `session_start:${conversationId}`
- Both Layer 2 (in-plugin short-lived dedup cache) and Layer 3 (SQLite `events` unique index + in-memory LRU) enforce idempotency so duplicate deliveries never emit duplicate notifications.

## 4. Server ACK Response

The desktop server responds on the same UNIX socket before closing the connection:

```json
{"ok":true,"eventId":"<64-hex>","status":"accepted"}
```

Possible `status` values: `"accepted"`, `"duplicate"`, `"suppressed"`.  
On validation/auth failure:

```json
{"ok":false,"error":"<reason>"}
```
