#!/bin/bash
set -euo pipefail

if [[ "$(uname -s)" != Darwin ]]; then
  echo "This setup script currently supports macOS only." >&2
  exit 1
fi

CODEX_BIN="${CODEX_BIN:-/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex}"
if [[ ! -x "$CODEX_BIN" ]]; then
  echo "Set CODEX_BIN to the Codex Desktop bundled executable." >&2
  exit 1
fi

# Fail before changing the desktop environment on unsupported Codex builds.
"$CODEX_BIN" app-server daemon start --help >/dev/null
"$CODEX_BIN" app-server daemon start
/bin/launchctl setenv CODEX_APP_SERVER_USE_LOCAL_DAEMON 1

echo "Shared daemon started and requested for future Codex Desktop launches."
echo "Codex Desktop can still choose a private app-server; the flag does not verify its connection."
echo "Finish current tasks before restarting either app. This script neither restarts apps nor migrates threads."
echo "To disable: launchctl unsetenv CODEX_APP_SERVER_USE_LOCAL_DAEMON"
