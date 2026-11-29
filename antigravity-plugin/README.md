# Task Notifier

Native macOS notification companion plugin for **Google Antigravity** (App, IDE, and CLI).

## What It Does

When paired with the **Antigravity Task Notifier** macOS desktop app, this plugin forwards authenticated, privacy-minimized lifecycle events over a local UNIX domain socket (`~/.agynotify/events.sock`):

- **Task Completed / Stopped (`Stop`)** — Notifies you when an agent finishes its turn (ignoring manual `USER_CANCELED` stops).
- **Action Required (`PreToolUse` on `ask_question` & `ask_permission`)** — Notifies you when an agent pauses on supported user-input or scoped-permission prompts.
- **Session Lifecycle (`SessionStart`, `PostToolUse`)** — Tracks IDE connection status and clears active input indicators automatically.

## Prerequisites

1. **macOS** with **Node.js** installed.
2. **Antigravity Task Notifier.app** running (download from [GitHub Releases](https://github.com/siranjeevan/notify/releases)).
3. Allow macOS notifications when prompted.

## Privacy

- All events stay strictly on your local Mac (`~/.agynotify/events.sock`, `0600`).
- Messages are signed with `HMAC-SHA256` using a local random secret (`~/.agynotify/ipc.token`, `0600`).
- Zero telemetry, zero external network requests, and no source code or conversation transcripts are stored.
