"""Bridge the SDK's JSONL pipes to an existing Codex shared control socket.

Only the bridge belongs to the Connector. Closing it must never stop the
shared app-server, which may still be serving Codex Desktop.
"""

from __future__ import annotations

import sys
import threading
from pathlib import Path


def shared_control_socket(
    codex_home: str,
    *,
    ipc_enabled: bool,
    private_runtime: bool,
) -> Path | None:
    if not ipc_enabled or private_runtime or sys.platform == "win32":
        return None
    path = Path(codex_home) / "app-server-control" / "app-server-control.sock"
    try:
        return path if path.is_socket() else None
    except OSError:
        return None


def main() -> None:
    from websockets.exceptions import ConnectionClosedOK
    from websockets.sync.client import unix_connect

    if len(sys.argv) != 2:
        raise SystemExit("Expected a Codex shared control socket path")
    with unix_connect(
        sys.argv[1],
        uri="ws://localhost/rpc",
        open_timeout=5,
        close_timeout=2,
        # Like the SDK's stdio transport, this trusted local socket can carry
        # arbitrarily large history responses. A size cap kills all pending RPCs.
        max_size=None,
        max_queue=1,
    ) as connection:
        def forward_input() -> None:
            try:
                for line in sys.stdin:
                    if line.strip():
                        connection.send(line.rstrip("\n"))
            finally:
                connection.close()

        threading.Thread(target=forward_input, daemon=True).start()
        try:
            for message in connection:
                if isinstance(message, bytes):
                    message = message.decode("utf-8")
                sys.stdout.write(message + "\n")
                sys.stdout.flush()
        except ConnectionClosedOK:
            pass


if __name__ == "__main__":
    main()
