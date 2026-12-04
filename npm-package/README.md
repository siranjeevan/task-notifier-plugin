# antigravity-task-notifier

One-command **macOS & Windows** installer for **Antigravity Task Notifier** (native desktop/background companion app) and its **Antigravity IDE/CLI plugin** (`task-notifier`).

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

1. Downloads the native release for your OS (`Antigravity-Task-Notifier-v1.0.4-macOS.zip` on macOS, or `Antigravity-Task-Notifier-v1.1.0-Windows.zip` on Windows).
2. Installs the app (`/Applications/Antigravity Task Notifier.app` on macOS, or `%LOCALAPPDATA%\Programs\AntigravityTaskNotifier` + Start Menu shortcut on Windows).
3. Installs the `task-notifier` hook plugin into `~/.gemini/config/plugins/task-notifier`.
4. Launches **Antigravity Task Notifier** silently in the background.

## Options

```text
--app-only       Install only the desktop app
--plugin-only    Install only the Antigravity plugin
--no-open        Do not launch the app after installing
--dir <path>     Custom destination directory for the app
-v, --version    Show installer version
-h, --help       Show help
```

## Requirements

- macOS 13+ (Apple Silicon or Intel) or Windows 10/11 (x64)
- Node.js 18+
- Google Antigravity IDE / `agy` CLI
