# antigravity-task-notifier

One-command macOS installer for **Antigravity Task Notifier** (native menu bar companion app) and its **Antigravity IDE/CLI plugin** (`task-notifier`).

## Install

```bash
npx antigravity-task-notifier
```

Or install globally:

```bash
npm install -g antigravity-task-notifier
antigravity-task-notifier
```

## What It Does

1. Downloads `Antigravity-Task-Notifier-v1.0.3-macOS.zip` (`Universal: Apple Silicon + Intel`) and verifies its SHA-256 checksum.
2. Extracts `Antigravity Task Notifier.app` into `/Applications` and clears macOS Gatekeeper quarantine.
3. Installs the `task-notifier` hook plugin into `~/.gemini/config/plugins/task-notifier` via `agy plugin install` (or from the bundled plugin inside the app).
4. Launches **Antigravity Task Notifier**.

## Options

```text
--app-only       Install only Antigravity Task Notifier.app
--plugin-only    Install only the Antigravity plugin
--no-open        Do not launch the app after installing
--dir <path>     Custom destination directory for the .app (default: /Applications)
-v, --version    Show installer version
-h, --help       Show help
```

## Requirements

- macOS 13 or later (Apple Silicon or Intel)
- Node.js 18+
- Google Antigravity IDE / `agy` CLI
