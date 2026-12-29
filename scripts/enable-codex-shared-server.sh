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

echo "Shared daemon started; future Codex launches will use it."
echo "Finish current tasks, then restart Codex Desktop and Agents Anywhere once."
echo "This script does not close either app or move active threads."
echo "After migration, both apps can remain open while sending messages."
echo "To disable: launchctl unsetenv CODEX_APP_SERVER_USE_LOCAL_DAEMON"
