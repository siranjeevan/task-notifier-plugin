# Privacy Policy & Data Handling — Antigravity Task Notifier

**Effective Date:** 2026-11-29  
**Architecture Model:** Ephemeral, Local-First macOS Desktop Companion

Antigravity Task Notifier processes Antigravity lifecycle events strictly in memory to display native macOS notifications and **does not store notification history on disk**.

---

## 1. Ephemeral Processing & Zero History Storage

- **No Notification Database:** Notification titles, task previews, and event records are processed transiently in memory to fire `UNUserNotificationCenter` banners and are **never persisted** to SQLite or any history file.
- **In-Memory Deduplication:** Duplicate event suppression uses an ephemeral in-memory map (plus a short-lived local plugin `eventId` hash cache) and expires automatically.
- **Local Preferences Only:** Only your notification toggles and chosen sound names are saved locally via standard macOS `UserDefaults`. Custom sound files you explicitly import are copied to `~/Library/Sounds/`.

---

## 2. Data Explicitly Never Collected or Transmitted

Antigravity Task Notifier **never** reads, collects, transmits, or persists:

- Notification history databases
- Source code files or repository contents
- Full agent prompts or `transcript.jsonl` conversation histories
- User credentials, API keys, or Google account tokens
- Telemetry, crash analytics, usage metrics, or advertising identifiers

---

## 3. Network & IPC Security

- **Zero External Network Requests:** The application makes **no** outbound HTTP/HTTPS requests, opens **no** TCP/UDP network ports, and includes **no** analytics or cloud sync SDKs.
- **Local-Only IPC:** The Antigravity plugin communicates with the desktop app exclusively over a user-scoped UNIX domain stream socket (`~/.agynotify/events.sock`, mode `0600`) inside a `0700` directory.
- **Message Authentication:** Every IPC frame is signed with `HMAC-SHA256` using a locally generated 256-bit random secret (`~/.agynotify/ipc.token`, mode `0600`), a `±60s` timestamp skew check, and a `120s` nonce replay cache.
