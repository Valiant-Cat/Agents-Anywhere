"""Socket path and ownership rules for the Codex IPC router socket."""

from __future__ import annotations

import os
import stat
import sys
import tempfile
from pathlib import Path

IPC_DIRECTORY_NAME = "ipc"
IPC_SOCKET_NAME = "ipc.sock"
LEGACY_IPC_DIRECTORY_NAME = "codex-ipc"
WINDOWS_PIPE_PATH = r"\\.\pipe\codex-ipc"


class IpcPathError(OSError):
    """Raised when the IPC directory or socket fails the ownership checks."""


def ipc_socket_path(codex_home: str | os.PathLike[str]) -> Path:
    if sys.platform == "win32":
        return Path(WINDOWS_PIPE_PATH)
    return Path(codex_home) / IPC_DIRECTORY_NAME / IPC_SOCKET_NAME


def legacy_ipc_socket_path(
    temp_directory: str | os.PathLike[str] | None = None,
) -> Path | None:
    """Return the legacy Codex IPC endpoint under the OS temp directory.

    Older VS Code extensions bind ``$TMPDIR/codex-ipc/ipc-<uid>.sock``, while
    current Codex Desktop checks that live socket before binding the primary
    endpoint. Windows only has the shared named pipe.
    """

    if sys.platform == "win32":
        return None
    temp_root = (
        Path(temp_directory)
        if temp_directory is not None
        else Path(tempfile.gettempdir())
    )
    uid = _current_uid()
    # Match Node's ``uid ? ipc-${uid}.sock : ipc.sock`` fallback.
    name = f"ipc-{uid}.sock" if uid else IPC_SOCKET_NAME
    return temp_root / LEGACY_IPC_DIRECTORY_NAME / name


def ensure_ipc_directory(codex_home: str | os.PathLike[str]) -> Path:
    """Create ``$CODEX_HOME/ipc`` with mode 0700 and verify we own it.

    Mirrors the extension: a directory that is not owned by the current user is
    refused so that another user cannot plant a socket there.
    """

    directory = Path(codex_home) / IPC_DIRECTORY_NAME
    if sys.platform == "win32":
        # Windows uses the named pipe \.\pipe\codex-ipc; there is no socket
        # directory and no uid to check.
        return directory
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    info = directory.lstat()
    uid = _current_uid()
    if uid is None or not stat.S_ISDIR(info.st_mode) or info.st_uid != uid:
        raise IpcPathError("Codex IPC directory is not owned by the current user")
    directory.chmod(0o700)
    return directory


def socket_owned_by_current_user(path: Path) -> bool:
    return owned_socket_identity(path) is not None


def owned_socket_identity(path: Path) -> tuple[int, int] | None:
    """Return ``(st_dev, st_ino)`` for a socket owned by the current user."""

    uid = _current_uid()
    if uid is None:
        return None
    try:
        info = path.lstat()
    except OSError:
        return None
    if not stat.S_ISSOCK(info.st_mode) or info.st_uid != uid:
        return None
    return info.st_dev, info.st_ino


def legacy_ipc_socket_usable(path: Path) -> bool:
    """Match Codex Desktop's ownership and permission check for the fallback."""

    if sys.platform == "win32":
        return False
    uid = _current_uid()
    if uid is None:
        return False
    try:
        socket_info = path.lstat()
        directory_info = path.parent.lstat()
    except OSError:
        return False
    return (
        stat.S_ISSOCK(socket_info.st_mode)
        and socket_info.st_uid == uid
        and stat.S_ISDIR(directory_info.st_mode)
        and directory_info.st_uid == uid
        and not (directory_info.st_mode & 0o022)
    )


def remove_stale_socket(path: Path) -> None:
    """Unlink a leftover socket file, but only one that belongs to us."""

    if socket_owned_by_current_user(path):
        try:
            path.unlink()
        except FileNotFoundError:
            pass


def secure_listening_socket(path: Path) -> None:
    """Restrict a freshly bound socket to the current user (mode 0600)."""

    if not socket_owned_by_current_user(path):
        raise IpcPathError("Codex IPC socket is not owned by the current user")
    path.chmod(0o600)


def _current_uid() -> int | None:
    getuid = getattr(os, "getuid", None)
    return getuid() if getuid is not None else None
