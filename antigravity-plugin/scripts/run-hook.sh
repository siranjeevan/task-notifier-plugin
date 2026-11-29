#!/bin/sh
set -eu

find_node() {
  if command -v node >/dev/null 2>&1; then
    command -v node
    return 0
  fi
  for candidate in \
    /opt/homebrew/bin/node \
    /usr/local/bin/node \
    "$HOME/.local/bin/node" \
    "$HOME/.volta/bin/node" \
    "$HOME/.asdf/shims/node"
  do
    if [ -x "$candidate" ]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

NODE_BIN="$(find_node || true)"
if [ -z "$NODE_BIN" ]; then
  # Fail open cleanly without breaking Antigravity hook contract.
  case "$*" in
    *PreToolUse*) printf '{"decision":"allow"}\n' ;;
    *) printf '{}\n' ;;
  esac
  exit 0
fi

exec "$NODE_BIN" ./scripts/hook-handler.js "$@"
